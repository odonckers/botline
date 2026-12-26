// Standalone AppKit review only. No socket, pin store, cursor warping or screen capture.
#define OXI_QA_CAPTURE 1
#define OXI_SIDEBAR_QA 1
#import "host.m"
#import <objc/runtime.h>

static BOOL present(id frame) {
    if (![frame isKindOfClass:NSDictionary.class]) return NO;
    NSString *server=field(frame[@"display"],@"server");
    if (server.length && ![server isEqual:@"Oxi QA demo"]) return NO;
    NSData *data=[NSJSONSerialization dataWithJSONObject:frame options:0 error:NULL];
    return oxi_mac_receive([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String)==1;
}

static NSData *crop(OxiRail *rail,NSString *folder,NSString *name) {
    NSView *frame=rail.window.contentView.superview ?: rail.window.contentView;
    [frame layoutSubtreeIfNeeded];
    [rail.window displayIfNeeded];
    NSRect rect=NSIntersectionRect(frame.bounds,[frame convertRect:rail.bounds fromView:rail]);
    if (NSIsEmptyRect(rect)) return nil;
    NSBitmapImageRep *rep=[frame bitmapImageRepForCachingDisplayInRect:rect];
    if (!rep) return nil;
    [frame cacheDisplayInRect:rect toBitmapImageRep:rep];
    NSData *png=[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSString *path=[folder stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"png"]];
    if (!png.length || ![png writeToFile:path options:NSDataWritingWithoutOverwriting error:NULL]) return nil;
    return png;
}

// Log class and geometry only, never the model or the contents of a field.
static int failures;
#define CHECK(condition, ...) do { if (!(condition)) { ++failures; \
    fprintf(stderr,"FAIL %d %s: ",__LINE__,#condition); fprintf(stderr,__VA_ARGS__); fputc('\n',stderr); } } while(0)

static const char *kind(id obj) {
    return obj ? NSStringFromClass([obj class]).UTF8String : "nil";
}

static void flatControls(NSView *view) {
    if ([view isKindOfClass:OxiContact.class]) {
        OxiContact *b=(OxiContact *)view;
        const char *role=b.machine?"host":b.chosen?"selected":b.compact?"pin":"recent";
        CHECK(!b.shadow,"%s %p NSShadow=%p blur=%.2f",role,b,b.shadow,b.shadow.shadowBlurRadius);
        CHECK(b.layer.shadowOpacity==0,"%s %p layer=%s opacity=%.4f",role,b,kind(b.layer),b.layer.shadowOpacity);
        CHECK(b.focusRingType!=NSFocusRingTypeNone,"%s %p ring=%ld cellRing=%ld",role,b,
              (long)b.focusRingType,(long)[(NSCell *)b.cell focusRingType]);
        CHECK(b.acceptsFirstResponder,"%s %p enabled=%d",role,b,b.enabled);
    }
    for (NSView *child in view.subviews) flatControls(child);
}

// AppKit hitTest: expects a point in the receiver's superview. Compare the
// whole content hierarchy and rail independently at the same window point.
static NSView *hitFrom(NSView *root,NSPoint windowPoint) {
    NSView *parent=root.superview;
    return [root hitTest:parent ? [parent convertPoint:windowPoint fromView:nil] : windowPoint];
}
static NSControl *controlFor(NSView *hit) {
    for (NSView *v=hit;v;v=v.superview) if ([v isKindOfClass:NSControl.class]) return (NSControl *)v;
    return nil;
}
static void contactHit(OxiRail *rail,OxiContact *b,const char *phase) {
    CHECK(b!=nil,"%s missing contact",phase);
    if (!b) return;
    NSWindow *w=rail.window;
    NSRect visible=NSIntersectionRect(b.bounds,b.visibleRect);
    if (b.enclosingScrollView) {
        NSClipView *clip=b.enclosingScrollView.contentView;
        visible=NSIntersectionRect(visible,[b convertRect:clip.bounds fromView:clip]);
    }
    NSPoint pt=[b convertPoint:NSMakePoint(NSMidX(visible),NSMidY(visible)) toView:nil];
    NSView *direct=hitFrom(b,pt), *local=hitFrom(rail,pt), *root=hitFrom(w.contentView,pt);
    fprintf(stderr,"%s %s=%p windowPoint=(%.1f,%.1f) frame=%s visible=%s enabled=%d hidden=%d "
        "direct=%s:%p rail=%s:%p content=%s:%p owner=%s:%p first=%s:%p\n",phase,kind(b),b,pt.x,pt.y,
        NSStringFromRect(b.frame).UTF8String,NSStringFromRect(visible).UTF8String,b.enabled,b.hiddenOrHasHiddenAncestor,
        kind(direct),direct,kind(local),local,kind(root),root,kind(controlFor(root)),controlFor(root),
        kind(w.firstResponder),w.firstResponder);
    NSPoint localPoint=[b convertPoint:pt fromView:nil];
    CHECK(NSPointInRect(localPoint,b.bounds),"%s local=%s bounds=%s",phase,
        NSStringFromPoint(localPoint).UTF8String,NSStringFromRect(b.bounds).UTF8String);
    CHECK(b.window==w && w,"%s window=%p expected=%p",phase,b.window,w);
    CHECK(!NSIsEmptyRect(visible),"%s visible=%s",phase,NSStringFromRect(visible).UTF8String);
    CHECK(b.enabled && b.target && b.action,"%s enabled=%d target=%s action=%s",phase,b.enabled,
          kind(b.target),b.action?sel_getName(b.action):"nil");
    CHECK(controlFor(direct)==b,"%s direct owner=%p expected=%p",phase,controlFor(direct),b);
    CHECK(controlFor(local)==b,"%s rail owner=%p expected=%p",phase,controlFor(local),b);
    CHECK(controlFor(root)==b,"%s content owner=%p expected=%p",phase,controlFor(root),b);
}
static void keyboardFocus(NSWindow *w,OxiContact *b,const char *phase) {
    if (!b) return; // missing contacts were reported by contactHit
    BOOL accepted=[w makeFirstResponder:b];
    NSResponder *first=w.firstResponder;
    NSControl *owner=[first isKindOfClass:NSView.class] ? controlFor((NSView *)first) : nil;
    fprintf(stderr,"%s focus accepted=%d first=%s:%p owner=%p expected=%p ring=%ld mask=%s\n",
        phase,accepted,kind(first),first,owner,b,(long)b.focusRingType,NSStringFromRect(b.focusRingMaskBounds).UTF8String);
    CHECK(accepted,"%s first=%s:%p",phase,kind(first),first);
    CHECK(owner==b,"%s focus owner=%p expected=%p",phase,owner,b);
    CHECK(!NSIsEmptyRect(b.focusRingMaskBounds),"%s mask=%s",phase,NSStringFromRect(b.focusRingMaskBounds).UTF8String);
}
static void scrollHit(OxiRail *rail,NSScrollView *scroll) {
    NSClipView *clip=scroll.contentView;
    NSPoint pt=[clip convertPoint:NSMakePoint(NSMidX(clip.bounds),NSMidY(clip.bounds)) toView:nil];
    NSView *hit=hitFrom(rail.window.contentView,pt);
    fprintf(stderr,"scroll hit=%s:%p enclosing=%p expected=%p clip=%s doc=%s scroller=%s hidden=%d\n",
        kind(hit),hit,hit.enclosingScrollView,scroll,NSStringFromRect(clip.bounds).UTF8String,
        NSStringFromRect(scroll.documentVisibleRect).UTF8String,kind(scroll.verticalScroller),scroll.verticalScroller.hidden);
    CHECK(hit==scroll || [hit isDescendantOf:scroll],"scroll target=%s:%p expected=%p",kind(hit),hit,scroll);
    NSScroller *bar=scroll.verticalScroller;
    if (bar && !bar.hiddenOrHasHiddenAncestor && bar.alphaValue>0 && !NSIsEmptyRect(bar.visibleRect)) {
        NSRect knob=[bar rectForPart:NSScrollerKnob];
        if (!NSIsEmptyRect(knob)) {
            NSPoint at=[bar convertPoint:NSMakePoint(NSMidX(knob),NSMidY(knob)) toView:nil];
            NSView *target=hitFrom(rail.window.contentView,at);
            fprintf(stderr,"knob=%s hit=%s:%p style=%ld\n",NSStringFromRect(knob).UTF8String,
                kind(target),target,(long)bar.scrollerStyle);
            // Inactive overlay scrollbars intentionally pass pointer events through.
            if (bar.scrollerStyle==NSScrollerStyleLegacy && bar.enabled)
                CHECK(controlFor(target)==bar,"scrollbar owner=%p expected=%p",controlFor(target),bar);
        }
    }
}

static void pointer(OxiRail *rail,double u,double v,double time) {
    NSPoint p=NSMakePoint(NSWidth(rail.bounds)*u,NSHeight(rail.bounds)*v);
    rail.clockTime=time;
    [rail sampleWindowPoint:[rail convertPoint:p toView:nil] time:time];
}

// Observe only: no manual tracking update or synthetic registration in QA.
static void checkTracking(OxiRail *rail,const char *phase) {
    NSTrackingArea *area=rail.area;
    NSUInteger owned=0;
    for (NSTrackingArea *candidate in rail.trackingAreas)
        if (candidate.owner==rail && (candidate.options & NSTrackingMouseMoved)) owned++;
    fprintf(stderr,"%s tracking=%p owned=%lu bounds=%s rect=%s flags=%lu\n",phase,area,
        (unsigned long)owned,NSStringFromRect(rail.bounds).UTF8String,NSStringFromRect(area.rect).UTF8String,
        (unsigned long)area.options);
    CHECK(owned==1,"%s motion areas=%lu",phase,(unsigned long)owned);
    CHECK(area && area.owner==rail && [rail.trackingAreas containsObject:area],"%s missing area=%p",phase,area);
    CHECK(!NSIsEmptyRect(area.rect) && NSEqualRects(area.rect,rail.bounds),"%s wrong tracking bounds",phase);
}

// Deliver an in-process AppKit event to the registered tracking owner.
// This exercises mouseMoved:, conversion, the real timer and idle shutdown.
// Physical tracking is measured separately by the signed QA app.
static void eventProbe(OxiRail *rail) {
    NSTrackingArea *area=rail.area;
    CHECK([rail.trackingAreas containsObject:area] && area.owner==rail,
        "area=%p owner=%p expected=%p",area,area.owner,rail);
    CHECK((area.options & NSTrackingMouseMoved)!=0,"tracking flags=%lu",(unsigned long)area.options);
    NSPoint local=NSMakePoint(NSWidth(rail.bounds)*0.33,NSHeight(rail.bounds)*0.45);
    CHECK(NSPointInRect(local,area.rect),"probe=%s tracking=%s",NSStringFromPoint(local).UTF8String,
        NSStringFromRect(area.rect).UTF8String);
    [rail clearField:nil];
    rail.controlled=NO;
    rail.probeEvent=[NSEvent mouseEventWithType:NSEventTypeMouseMoved location:[rail convertPoint:local toView:nil]
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:rail.window.windowNumber
        context:nil eventNumber:1 clickCount:0 pressure:0];
    NSUInteger before=rail.ticks, moves=rail.moves;
    [area.owner mouseMoved:rail.probeEvent];
    CHECK(rail.moves==moves+1,"moves before=%lu after=%lu",(unsigned long)moves,(unsigned long)rail.moves);
    if (!rail.quiet) {
        CHECK(rail.hasTrail && rail.decay.valid,"motion trail=%d timer=%p",rail.hasTrail,rail.decay);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:EmberLife+0.16]];
        CHECK(rail.ticks>before,"timer ticks=%lu",(unsigned long)(rail.ticks-before));
    }
    CHECK(!rail.hasTrail && !rail.decay,"settled trail=%d timer=%p",rail.hasTrail,rail.decay);
    NSUInteger stopped=rail.ticks;
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.09]];
    CHECK(!rail.decay && !rail.hasTrail,"idle timer=%p trail=%d",rail.decay,rail.hasTrail);
    CHECK(rail.ticks==stopped,"idle ticks=%lu",(unsigned long)(rail.ticks-stopped));
    rail.reduce=YES;
    [area.owner mouseMoved:rail.probeEvent];
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.09]];
    CHECK(rail.moves==moves+2,"reduced event not received; moves=%lu",(unsigned long)(rail.moves-moves));
    CHECK(!rail.hasTrail && !rail.decay && rail.ticks==stopped,"reduced trail=%d timer=%p ticks=%lu",
        rail.hasTrail,rail.decay,(unsigned long)(rail.ticks-stopped));
    fprintf(stderr,"AppKit probe moves=%lu decay ticks=%lu idle/reduced extra ticks=%lu\n",
        (unsigned long)(rail.moves-moves),(unsigned long)(stopped-before),(unsigned long)(rail.ticks-stopped));
    rail.controlled=YES;
    rail.probeEvent=nil;
    rail.reduce=NO;
    [rail clearField:nil];
}

#define VERIFY(test) do { if (!(test)) { fprintf(stderr,"Sidebar QA failed at line %d: %s\n",__LINE__,#test); return 1; } } while (0)
#ifndef OXI_KEY_QA
int main(int argc,const char **argv) {
    @autoreleasepool {
        if (argc!=4) return 64;
        NSString *mode=NSProcessInfo.processInfo.arguments[1], *folder=NSProcessInfo.processInfo.arguments.lastObject;
        BOOL busy=[mode hasSuffix:@"busy"];
        NSArray *frames=[NSJSONSerialization JSONObjectWithData:NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile options:0 error:NULL];
        VERIFY([frames isKindOfClass:NSArray.class] && frames.count==2 && present(frames[0]));
        OxiNavigator *nav=liveWindow.navigator;
        OxiRail *rail=nav.rail;
        rail.controlled=YES;
        NSWindow *window=liveWindow.window;
        [window orderBack:nil];
        [window.contentView layoutSubtreeIfNeeded];
        checkTracking(rail,"attached");
        if (!busy) {
            NSString *welcome=[folder stringByAppendingPathComponent:@"welcome"];
            VERIFY([NSFileManager.defaultManager createDirectoryAtPath:welcome withIntermediateDirectories:YES attributes:nil error:NULL]);
            VERIFY(exportWindow(window,welcome));
        }
        NSMutableDictionary *snapshot=[frames[1] mutableCopy];
        NSArray *rows=snapshot[@"conversations"];
        VERIFY(rows.count>=12 && [rows[0][@"selected"] boolValue]);
        if (!busy) snapshot[@"conversations"]=@[rows[0]];
        VERIFY(present(snapshot));
        if (busy) {
            for (int i=1;i<=2;i++) {
                NSData *key=pinKey(rows[i],nav.verified);
                VERIFY(key);
                [nav.pins addObject:key];
            }
            [nav.expanded addObject:[nav expansionKey:rows[0]]];
            [nav reload];
        }
        [window.contentView layoutSubtreeIfNeeded];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.18]];
        [nav.scroll.documentView scrollPoint:NSZeroPoint];
        [window.contentView layoutSubtreeIfNeeded];
        VERIFY(exportWindow(window,folder));
        NSData *idle=crop(rail,folder,@"idle");
        VERIFY(idle);
        flatControls(rail);
        contactHit(rail,nav.machine,"machine");
        contactHit(rail,nav.current,"selected");
        scrollHit(rail,nav.scroll);
        // Densely populated rows intentionally mask the interior. Exercise
        // opposite open gutters there, and the free interior on short lists.
        if (!busy) {
            NSData *boxes=rail.occupiedRows;
            for (NSUInteger i=0;i<boxes.length/sizeof(NSRect);i++) {
                NSRect row;
                [boxes getBytes:&row range:NSMakeRange(i*sizeof row,sizeof row)];
                CHECK(NSMaxY(row)<NSHeight(rail.bounds)*0.39-18,"unexpected row over free space: %s",NSStringFromRect(row).UTF8String);
            }
        }
        pointer(rail,busy ? 0.025 : 0.29,0.39,1);
        NSData *one=crop(rail,folder,@"pointer-one");
        VERIFY(one);
        contactHit(rail,nav.current,"pointer-one");
        pointer(rail,busy ? 0.975 : 0.705,0.64,2);
        NSData *two=crop(rail,folder,@"pointer-two");
        VERIFY(two);
        contactHit(rail,nav.machine,"pointer-two");
        if (!rail.quiet) {
            CHECK(![one isEqual:idle],"pointer-one equals idle (%lu bytes)",(unsigned long)one.length);
            CHECK(![two isEqual:one],"pointer-two equals pointer-one (%lu bytes)",(unsigned long)two.length);
            CHECK(![two isEqual:idle],"pointer-two equals idle (%lu bytes)",(unsigned long)two.length);
        }
        [rail exitAtTime:2.07];
        rail.clockTime=2.07;
        VERIFY(crop(rail,folder,@"exit"));
        rail.clockTime=3;
        [rail advance:3];
        NSData *settled=crop(rail,folder,@"settled");
        VERIFY(settled);
        CHECK(!rail.decay,"settled timer=%p",rail.decay);
        CHECK(!rail.hasTrail,"settled trail=%d",rail.hasTrail);
        CHECK([idle isEqual:settled],"idle=%lu settled=%lu bytes",(unsigned long)idle.length,(unsigned long)settled.length);
        rail.reduce=YES;
        pointer(rail,0.5,0.6,4);
        NSData *reduced=crop(rail,folder,@"reduce-motion");
        VERIFY(reduced);
        CHECK(!rail.hasTrail,"reduced trail=%d",rail.hasTrail);
        CHECK([idle isEqual:reduced],"idle=%lu reduced=%lu bytes",(unsigned long)idle.length,(unsigned long)reduced.length);
        rail.reduce=NO;
        rail.flat=YES;
        [rail clearField:nil];
        pointer(rail,0.4,0.7,5);
        VERIFY(crop(rail,folder,@"contrast-opaque"));
        CHECK(!rail.hasTrail,"contrast trail=%d",rail.hasTrail);
        rail.flat=NO;
        [rail clearField:nil];
        nav.machine.hovered=YES;
        VERIFY(crop(rail,folder,@"hover"));
        flatControls(rail);
        nav.machine.hovered=NO;
        keyboardFocus(window,nav.current,"selected");
        VERIFY(crop(rail,folder,@"focus"));
        keyboardFocus(window,nav.machine,"machine");
        if (!busy) {
            for (int i=0;i<16;i++) {
                @autoreleasepool {
                    double t=6+i*0.06;
                    rail.clockTime=t;
                    if (i<9) pointer(rail,0.11+i*0.095,0.62+0.055*sin(i*0.8),t);
                    else [rail advance:t];
                    NSString *name=[NSString stringWithFormat:@"motion-%02d",i];
                    VERIFY(crop(rail,folder,name));
                }
            }
        } else {
            NSView *doc=nav.scroll.documentView;
            CHECK(NSHeight(doc.bounds)>NSHeight(nav.scroll.contentView.bounds),"doc=%.1f clip=%.1f",
                NSHeight(doc.bounds),NSHeight(nav.scroll.contentView.bounds));
            [doc scrollPoint:NSMakePoint(0,140)];
            VERIFY(crop(rail,folder,@"scrolled"));
            CHECK(NSMinY(nav.scroll.documentVisibleRect)>0,"scroll y=%.1f",NSMinY(nav.scroll.documentVisibleRect));
            scrollHit(rail,nav.scroll);
        }
        VERIFY(!outgoing);
        CGFloat initial=NSWidth(rail.bounds);
        [liveWindow.split.splitView setPosition:initial<310 ? 350 : 266 ofDividerAtIndex:0];
        [window.contentView layoutSubtreeIfNeeded];
        VERIFY(crop(rail,folder,@"after-resize"));
        CHECK(fabs(NSWidth(rail.bounds)-initial)>5,"initial=%.1f final=%.1f",initial,NSWidth(rail.bounds));
        checkTracking(rail,"resized");
        CHECK(!rail.hasTrail,"resize trail=%d",rail.hasTrail);
        contactHit(rail,nav.machine,"resize");
        pointer(rail,busy ? 0.025 : 0.70,0.64,9);
        VERIFY(crop(rail,folder,@"resized"));
        [rail clearField:nil];
        fprintf(stderr,"%s %s sidebar %.1fx%.1f @%.1fx; motion %s\n",mode.UTF8String,
            argv[2],NSWidth(rail.bounds),NSHeight(rail.bounds),window.backingScaleFactor,rail.quiet?"reduced":"on");
        if (!busy) eventProbe(rail);
        // Deliver Return only to this test window's focused machine control.
        keyboardFocus(window,nav.machine,"Return");
        NSResponder *first=window.firstResponder;
        if ([first isKindOfClass:NSView.class] && controlFor((NSView *)first)==nav.machine && nav.machine) {
            NSEvent *key=[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
                timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber context:nil
                characters:@"\r" charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36];
            [first keyDown:key];
            CHECK(!liveWindow.inspector.collapsed,"Return collapsed=%d",liveWindow.inspector.collapsed);
            CHECK(liveWindow.inspectorTag==13,"Return inspector=%ld",(long)liveWindow.inspectorTag);
            CHECK(!outgoing,"Return unexpectedly queued %lu bytes",(unsigned long)outgoing.length);
        }
        fprintf(stderr,"sidebar failures=%d\n",failures);
        return failures ? 1 : 0;
    }
}
#endif
