#import "ember.h"

// The native sidebar supplies its own material. Its content is a child of
// this transparent view, so no graphics layer sits above a control.
@interface OxiRail : NSView {
    EmberPoint trail[EmberLimit];
    int count;
    double lastSample;
}
@property(weak) NSScrollView *list;
@property(strong) NSTrackingArea *area;
@property(strong) NSTimer *decay;
#ifdef OXI_SIDEBAR_QA
@property BOOL controlled, reduce, flat;
@property double clockTime;
@property(strong) NSEvent *probeEvent;
@property NSUInteger ticks, moves;
#endif
@end

@implementation OxiRail
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    return hit == self ? nil : hit;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    [self setAccessibilityElement:NO];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(clearField:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(clearField:)
        name:NSApplicationDidResignActiveNotification object:nil];
    return self;
}
// AppKit may defer updateTrackingAreas until activation. Register as soon
// as the view has a window and nonempty bounds, including ordered-back windows.
- (void)syncMotionArea {
    NSTrackingArea *old=self.area;
    BOOL attached=self.window && !NSIsEmptyRect(self.bounds);
    BOOL registered=old && [self.trackingAreas containsObject:old];
    if (registered && attached && NSEqualRects(old.rect,self.bounds)) return;
    if (registered) [self removeTrackingArea:old];
    self.area=nil;
    if (!attached) return;
    self.area=[[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseEnteredAndExited|NSTrackingMouseMoved|NSTrackingActiveInKeyWindow
        owner:self userInfo:nil];
    [self addTrackingArea:self.area];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self syncMotionArea];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[NSWindowDidResignKeyNotification,NSWindowDidMiniaturizeNotification,
                             NSWindowWillCloseNotification,NSWindowDidChangeOcclusionStateNotification]) {
        [center removeObserver:self name:name object:nil];
        if (self.window) [center addObserver:self selector:@selector(clearField:) name:name object:self.window];
    }
    [self clearField:nil];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    [self syncMotionArea];
}
- (void)layout {
    [super layout];
    [self syncMotionArea];
}
- (BOOL)plain {
#ifdef OXI_SIDEBAR_QA
    if (self.flat) return YES;
#endif
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ||
           NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceTransparency;
}
- (BOOL)quiet {
#ifdef OXI_SIDEBAR_QA
    if (self.reduce) return YES;
#endif
    return self.plain || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}
- (BOOL)active {
#ifdef OXI_SIDEBAR_QA
    // The snapshot window stays non-key. Only the isolated event probe
    // substitutes activation, without grabbing focus or moving the pointer.
    if (self.probeEvent) return !self.hiddenOrHasHiddenAncestor && self.window.visible;
#endif
    return !self.hiddenOrHasHiddenAncestor && self.window.isKeyWindow && NSApp.isActive &&
        (self.window.occlusionState & NSWindowOcclusionStateVisible) && !NSIsEmptyRect(self.visibleRect);
}
- (void)clearField:(NSNotification *)note {
    [self.decay invalidate];
    self.decay = nil;
    count = 0;
    self.needsDisplay = YES;
}
- (void)viewDidHide { [super viewDidHide]; [self clearField:nil]; }
- (void)viewDidChangeEffectiveAppearance { [super viewDidChangeEffectiveAppearance]; [self clearField:nil]; }
- (void)viewDidChangeBackingProperties { [super viewDidChangeBackingProperties]; [self clearField:nil]; }
- (void)setFrameSize:(NSSize)size {
    BOOL changed = !NSEqualSizes(self.frame.size,size);
    [super setFrameSize:size];
    if (changed) {
        [self syncMotionArea];
        [self clearField:nil];
    }
}
- (NSRect)footprint {
    NSRect rect = NSZeroRect;
    for (int i=0;i<count;i++)
        rect=NSUnionRect(rect,NSMakeRect(trail[i].x-82,trail[i].y-82,164,164));
    return rect;
}
- (void)advance:(double)now {
    NSRect dirty = self.footprint;
    int expired = 0;
    while (expired<count && now-trail[expired].time>=EmberLife) expired++;
    count -= expired;
    if (expired) memmove(trail,trail+expired,count*sizeof *trail);
    if (!count) { [self.decay invalidate]; self.decay=nil; }
    [self setNeedsDisplayInRect:dirty];
}
- (void)sample:(NSPoint)p time:(double)now {
    if (self.quiet || !NSPointInRect(p,self.bounds)) return;
    if (count && now-lastSample<1.0/90.0) return;
    [self advance:now];
    if (count && hypot(p.x-trail[count-1].x,p.y-trail[count-1].y)<1) return;
    if (count==EmberLimit) {
        memmove(trail,trail+1,(EmberLimit-1)*sizeof *trail);
        count--;
    }
    trail[count++]=(EmberPoint){p.x,p.y,now};
    lastSample=now;
    [self setNeedsDisplayInRect:NSMakeRect(p.x-82,p.y-82,164,164)];
#ifdef OXI_SIDEBAR_QA
    if (self.controlled) return;
#endif
    if (self.decay) return;
    __weak OxiRail *weakSelf = self;
    self.decay = [NSTimer scheduledTimerWithTimeInterval:1.0/30.0 repeats:YES block:^(NSTimer *timer) {
        OxiRail *rail = weakSelf;
        if (!rail) { [timer invalidate]; return; }
        if (!rail.active || rail.quiet) { [rail clearField:nil]; return; }
#ifdef OXI_SIDEBAR_QA
        rail.ticks++;
#endif
        [rail advance:CACurrentMediaTime()];
    }];
}
- (BOOL)hasTrail { return count>0; }
- (void)sampleWindowPoint:(NSPoint)p time:(double)now {
    [self sample:[self convertPoint:p fromView:nil] time:now];
}
- (void)mouseMoved:(NSEvent *)event {
#ifdef OXI_SIDEBAR_QA
    if (self.controlled || (self.probeEvent && self.probeEvent!=event)) return;
    if (event.type==NSEventTypeMouseMoved) self.moves++;
#endif
    if (self.active && event.window == self.window)
        [self sampleWindowPoint:event.locationInWindow time:CACurrentMediaTime()];
}
- (void)mouseEntered:(NSEvent *)event { [self mouseMoved:event]; }
- (void)mouseExited:(NSEvent *)event {
#ifdef OXI_SIDEBAR_QA
    if (self.controlled || self.probeEvent) return;
#endif
    if (self.active) [self exitAtTime:CACurrentMediaTime()];
    else [self clearField:nil];
}
- (void)exitAtTime:(double)now {
    // No further samples. The finite trail expires on the existing timer.
    [self advance:now];
}
// A short document can report a visibleRect as tall as the entire clip.
// Only the arranged rows occupy space. Work in flipped rail coordinates.
- (NSData *)occupiedRows {
    NSView *doc=self.list.documentView;
    NSStackView *stack=(NSStackView *)doc.subviews.firstObject;
    NSMutableData *rects=[NSMutableData data];
    if (![stack isKindOfClass:NSStackView.class]) return rects;
    NSRect viewport=[self convertRect:self.list.contentView.bounds fromView:self.list.contentView];
    for (NSView *row in stack.arrangedSubviews) {
        if (row.hidden || [row isKindOfClass:NSBox.class]) continue;
        NSRect box=NSIntersectionRect(row.bounds,row.visibleRect);
        if (NSIsEmptyRect(box)) continue;
        box=NSIntersectionRect(viewport,[self convertRect:box fromView:row]);
        if (!NSIsEmptyRect(box)) [rects appendBytes:&box length:sizeof box];
    }
    return rects;
}
- (void)drawRect:(NSRect)dirty {
    double now=CACurrentMediaTime();
#ifdef OXI_SIDEBAR_QA
    if (self.controlled) now=self.clockTime;
#endif
    if (!count || self.plain) return;
    double width=NSWidth(self.bounds), height=NSHeight(self.bounds);
    if (width<1 || height<1) return;
    BOOL dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:
        @[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
    CGFloat scale=MAX(1,self.window.backingScaleFactor);
    double pitch=5;
    __attribute__((objc_precise_lifetime)) NSData *occupied=self.occupiedRows;
    const NSRect *rows=occupied.bytes;
    NSUInteger rowCount=occupied.length/sizeof(NSRect);
    NSRect viewport=[self convertRect:self.list.bounds fromView:self.list];
    CGContextRef c=NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(c);
    CGContextSetShouldAntialias(c,false);
    const CGFloat inks[][3]={{0.50,0.08,0.17},{0.90,0.14,0.23},{1.0,0.41,0.34}};
    for (int j=MAX(0,floor(NSMinY(dirty)/pitch));j<ceil(NSMaxY(dirty)/pitch);j++) {
        double mid=j*pitch+1.5;
        double gap=fmin(mid-NSMinY(viewport),NSMaxY(viewport)-mid);
        for (NSUInteger k=0;k<rowCount && gap>0;k++)
            gap=fmin(gap,fmax(NSMinY(rows[k])-mid,mid-NSMaxY(rows[k])));
        double freeSpace=emberEase((gap-2)/16);
        for (int i=MAX(0,floor(NSMinX(dirty)/pitch));i<ceil(NSMaxX(dirty)/pitch);i++) {
            double x=i*pitch,y=j*pitch;
            double light=emberLight(trail,count,now,x,y,57);
            EmberCell cell=emberSample(i,j,light);
            if (cell.alpha<0.004) continue;
            // Keep the gutters alive, but let the field recede under text.
            double margin=emberEase((11-fmin(x+1.5,width-x-1.5))/8);
            cell.alpha *= fmax(margin,freeSpace);
            if (cell.alpha<0.004) continue;
            const CGFloat *ink=inks[cell.ink];
            CGFloat size=round((cell.ink==2 ? 3 : 2)*scale)/scale;
            CGContextSetRGBFillColor(c,ink[0],ink[1],ink[2],cell.alpha*(dark ? 1.0 : 0.82));
            CGContextFillRect(c,CGRectMake(round(x*scale)/scale,round(y*scale)/scale,size,size));
        }
    }
    CGContextRestoreGState(c);
}
@end
