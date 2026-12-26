#import "pins.h"
#import "rail.h"

// Buttons own native keyboard, focus, AX and context-menu behavior. The visual
// treatment is shared by the compact shelf and conversation list.
@interface OxiContact : NSButton
@property(strong) NSDictionary *record, *source;
@property(copy) NSString *name, *snippet, *detail;
@property BOOL compact, chosen, machine;
@property(nonatomic) BOOL hovered;
#ifdef OXI_SIDEBAR_QA
@property NSUInteger focusDraws;
#endif
@property(strong) NSTrackingArea *hoverArea;
@end

static void navText(NSString *text, NSRect rect, NSFont *font, NSColor *ink, BOOL center) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    style.alignment = center ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    [text drawInRect:rect withAttributes:@{NSFontAttributeName:font,
        NSForegroundColorAttributeName:ink,NSParagraphStyleAttributeName:style}];
}
static CGFloat navScale(void) {
    return MAX(1,[NSFont preferredFontForTextStyle:NSFontTextStyleBody options:@{}].pointSize/13.0);
}
@implementation OxiContact
@synthesize hovered = _hovered;
+ (NSFocusRingType)defaultFocusRingType { return NSFocusRingTypeExterior; }
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    for (NSString *name in @[NSWindowDidBecomeKeyNotification,NSWindowDidResignKeyNotification]) {
        [center removeObserver:self name:name object:nil];
        if (self.window) [center addObserver:self selector:@selector(refreshFocus:) name:name object:self.window];
    }
    if (!self.window) return;
    // Install after AppKit configures the borderless cell. Keep the native
    // keyboard ring independent of the contact's backing shadow.
    self.shadow = nil;
    [(NSCell *)self.cell setFocusRingType:NSFocusRingTypeExterior];
    self.focusRingType = NSFocusRingTypeExterior;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)allowsVibrancy { return NO; }
- (BOOL)acceptsFirstResponder { return YES; }
- (void)refreshFocus:(NSNotification *)note {
    self.needsDisplay=YES;
    [self noteFocusRingMaskChanged];
}
- (BOOL)becomeFirstResponder {
    BOOL ok=[super becomeFirstResponder];
    [self refreshFocus:nil];
    return ok;
}
- (BOOL)resignFirstResponder {
    BOOL ok=[super resignFirstResponder];
    [self refreshFocus:nil];
    return ok;
}
- (NSSize)intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric,ceil((self.compact ? 76 : self.machine ? 58 : self.detail.length ? 73 : 59)*navScale()));
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea = [[NSTrackingArea alloc] initWithRect:self.bounds
        options:NSTrackingMouseEnteredAndExited|NSTrackingActiveInKeyWindow
        owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
}
- (void)setHovered:(BOOL)value {
    _hovered=value;
    self.needsDisplay=YES;
}
- (void)mouseEntered:(NSEvent *)event { self.hovered=self.enabled; }
- (void)mouseExited:(NSEvent *)event { self.hovered=NO; }
- (NSRect)focusRingMaskBounds { return NSInsetRect(self.bounds,2,2); }
- (void)drawFocusRingMask {
    [[NSBezierPath bezierPathWithRoundedRect:self.focusRingMaskBounds xRadius:9 yRadius:9] fill];
}
- (void)mouseDown:(NSEvent *)e { [self.window makeFirstResponder:self]; [super mouseDown:e]; }
- (void)keyDown:(NSEvent *)e {
    if (e.keyCode==36 || e.keyCode==76) { [self performClick:nil]; return; }
    [super keyDown:e];
}
- (void)drawRect:(NSRect)dirty {
    CGFloat s = navScale(), w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    BOOL dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:
        @[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
    BOOL contrast = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    BOOL hover = self.hovered && self.window.isKeyWindow;
#ifdef OXI_SIDEBAR_QA
    hover = self.hovered;
#endif
    if (self.chosen || hover || self.highlighted) {
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:self.focusRingMaskBounds xRadius:9 yRadius:9];
        CGFloat l = dark ? (self.chosen ? 0.205 : 0.165) : (self.chosen ? 0.865 : 0.91);
        if (self.highlighted || (hover && self.chosen)) l += dark ? 0.045 : -0.04;
        [[NSColor colorWithSRGBRed:l green:l blue:l alpha:1] setFill];
        [path fill];
        if (contrast) { [NSColor.labelColor setStroke]; [path stroke]; }
    }
    // The cell is custom drawn. Keep AppKit's exterior ring and paint the
    // system focus color inside the clipping boundary of scrolling rows.
    if (self.window.isKeyWindow && self.window.firstResponder==self) {
        NSBezierPath *ring=[NSBezierPath bezierPathWithRoundedRect:self.focusRingMaskBounds xRadius:9 yRadius:9];
        ring.lineWidth=contrast ? 3 : 2.5;
        [NSColor.keyboardFocusIndicatorColor setStroke];
        [ring stroke];
#ifdef OXI_SIDEBAR_QA
        self.focusDraws++;
#endif
    }
    NSString *seed = field(self.record,@"key");
    if (!seed.length) seed = self.name;
    NSUInteger n = 17;
    for (NSUInteger i=0;i<seed.length;i++) n = n*31+[seed characterAtIndex:i];
    CGFloat d = MIN((self.compact ? 46 : 36)*s,w*0.68);
    NSRect face = NSMakeRect(self.compact ? floor((w-d)/2) : 10, self.compact ? 5 : floor((h-d)/2),d,d);
    NSColor *tint = [NSColor colorWithHue:(n%359)/359.0 saturation:0.54 brightness:0.74 alpha:1];
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:face];
    [[[NSGradient alloc] initWithStartingColor:tint endingColor:[tint blendedColorWithFraction:0.34 ofColor:NSColor.blackColor]] drawInBezierPath:circle angle:90];
    if (self.machine) {
        NSImage *icon = [NSImage imageWithSystemSymbolName:@"desktopcomputer" accessibilityDescription:nil];
        [icon drawInRect:NSInsetRect(face,d*0.22,d*0.24)];
    } else {
        // Symmetric five-column pixel identicon, derived locally and never saved.
        CGFloat unit = MAX(2,floor(d/8));
        [NSColor.whiteColor setFill];
        for (int y=0;y<5;y++) for (int x=0;x<5;x++) {
            int bit = y*3+MIN(x,4-x);
            if ((n>>bit)&1 || (x==2 && y==2))
                NSRectFill(NSMakeRect(floor(NSMidX(face)+(x-2.5)*unit),floor(NSMidY(face)+(y-2.5)*unit),unit,unit));
        }
    }
    NSColor *ink = NSColor.labelColor;
    NSColor *muted = contrast ? ink : NSColor.secondaryLabelColor;
    if (self.compact) {
        navText(self.name,NSMakeRect(3,h-23*s,w-6,19*s),[NSFont systemFontOfSize:12*s weight:NSFontWeightMedium],ink,YES);
        return;
    }
    CGFloat left = NSMaxX(face)+10, width = MAX(1,w-left-(self.machine ? 30 : 8));
    navText(self.name,NSMakeRect(left,9*s,width,19*s),[NSFont systemFontOfSize:14*s weight:NSFontWeightSemibold],ink,NO);
    navText(self.snippet,NSMakeRect(left,29*s,width,19*s),[NSFont systemFontOfSize:13*s],muted,NO);
    if (self.detail.length) navText(self.detail,NSMakeRect(left,48*s,width,17*s),[NSFont systemFontOfSize:11*s weight:NSFontWeightMedium],muted,NO);
    if (self.machine) {
        // A raw template drawn by NSImage doesn't inherit NSButton's tint.
        NSBezierPath *arrows=[NSBezierPath bezierPath];
        arrows.lineWidth=contrast ? 2.2 : 1.8;
        arrows.lineCapStyle=NSLineCapStyleRound;
        arrows.lineJoinStyle=NSLineJoinStyleRound;
        CGFloat x=floor(w-19), y=floor(h/2);
        for (int sign=-1;sign<=1;sign+=2) {
            [arrows moveToPoint:NSMakePoint(x-4,y+sign*3)];
            [arrows lineToPoint:NSMakePoint(x,y+sign*7)];
            [arrows lineToPoint:NSMakePoint(x+4,y+sign*3)];
        }
        [ink setStroke];
        [arrows stroke];
    }
}
@end

@protocol OxiNavigationOwner
- (void)showExample:(NSDictionary *)record;
@end
@interface OxiNavigator : NSObject
@property(strong) NSScrollView *scroll;
@property(strong) OxiContact *machine, *current;
@property(strong) NSMutableOrderedSet *pins;
@property(strong) NSUserDefaults *store;
@property(strong) NSMutableSet *expanded;
@property(strong) NSArray *items;
@property(strong) NSDictionary *demo;
@property(weak) id<OxiNavigationOwner> owner;
@property NSInteger columns;
@property BOOL preview;
@property(weak) OxiRail *rail;
- (void)reload;
- (id)expansionKey:(NSDictionary *)r;
@end

@implementation OxiNavigator
- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _preview = !receivedDisplay;
    _expanded = [NSMutableSet set];
    if (_preview) {
        _items = [NSJSONSerialization JSONObjectWithData:[slot[29] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        if (option(@"--changes")) {
            NSMutableArray *examples = [_items mutableCopy];
            examples[0] = [NSJSONSerialization JSONObjectWithData:[slot[34] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
            _items = examples.copy;
        }
        _demo = _items.firstObject;
        _pins = [NSMutableOrderedSet orderedSetWithObject:pinKey(_items[1],YES)];
        [_expanded addObject:pinKey(_demo,YES)];
    } else {
#ifdef OXI_SIDEBAR_QA
        _pins = [NSMutableOrderedSet new];
#else
        _store = [[NSUserDefaults alloc] initWithSuiteName:@"com.odonckers.oxi.mac.navigator"];
        _pins = readPins(_store);
#endif
    }
    _machine = [OxiContact new];
    _machine.bordered = NO;
    _machine.focusRingType = NSFocusRingTypeExterior;
    _machine.machine = YES;
    _machine.title = @"";
    _machine.tag = 13;
    _machine.action = @selector(intent:);
    _columns = 3;
    _scroll = [NSScrollView new];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(scrolled:) name:NSViewBoundsDidChangeNotification object:_scroll.contentView];
    _scroll.contentView.postsFrameChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resized:) name:NSViewFrameDidChangeNotification object:_scroll.contentView];
    return self;
}
- (void)scrolled:(NSNotification *)note { self.rail.needsDisplay = YES; }
- (void)resized:(NSNotification *)note {
    self.rail.needsDisplay = YES;
    NSInteger cols = MAX(2,MIN(5,floor(NSWidth(self.scroll.contentView.bounds)/(80*navScale()))));
    if (cols != self.columns) {
        self.columns = cols;
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(reload) object:nil];
        [self performSelector:@selector(reload) withObject:nil afterDelay:0];
    }
}
- (BOOL)verified { return self.preview || [displayV1[@"verified"] boolValue]; }
- (BOOL)available { return self.preview || (self.verified && [displayV1[@"live"] boolValue] && [sessionView[@"online"] boolValue]); }
- (BOOL)currentSource:(OxiContact *)button {
    return button && button.record && button.source == sessionView && [self.items indexOfObjectIdenticalTo:button.record] != NSNotFound;
}
- (void)pin:(id)sender {
    NSArray *payload = [sender isKindOfClass:NSMenuItem.class] ? [sender representedObject] : nil;
    OxiContact *button = nil;
    if (payload) {
        button = [OxiContact new];
        button.record = payload[0];
        button.source = self.preview ? nil : payload[1];
    }
    if (!button) {
        id focus = self.scroll.window.firstResponder;
        button = [focus isKindOfClass:OxiContact.class] && focus != self.machine ? focus : self.current;
    }
    if (![self currentSource:button]) return;
    NSData *key = pinKey(button.record,self.verified);
    if (!key) return;
    changePin(self.store,self.pins,key,![self.pins containsObject:key]);
    [self reload];
}
- (void)open:(OxiContact *)button {
    if (![self currentSource:button] || !self.available || button.chosen) return;
    if (!pinKey(button.record,self.verified) && sessionView[@"conversations"]) return;
    if (self.preview) {
        self.demo = button.record;
        [self reload];
        [self.owner showExample:self.demo];
        return;
    }
    NSString *bot = field(button.record,@"bot"), *thread = field(button.record,@"id");
    if (bot.length) queueEvent(button.source,@"bot",@{@"id":bot});
    else if (thread.length) queueEvent(button.source,@"reopen",@{@"thread":thread});
}
- (void)expand:(OxiContact *)button {
    if (![self currentSource:button]) return;
    id key = [self expansionKey:button.record];
    if ([self.expanded containsObject:key]) [self.expanded removeObject:key];
    else [self.expanded addObject:key];
    [self reload];
}
- (OxiContact *)contact:(NSDictionary *)r compact:(BOOL)compact {
    OxiContact *b = [OxiContact new];
    b.title = @"";
    b.bordered = NO;
    b.focusRingType = NSFocusRingTypeExterior;
    b.record = r;
    b.source = sessionView;
    b.compact = compact;
    b.chosen = self.preview ? r == self.demo : [r[@"selected"] isEqual:@YES];
    if (b.chosen) self.current = b;
    b.name = field(r,@"title").length ? r[@"title"] : @"Conversation";
    BOOL offline = !self.available || (sessionView[@"conversations"] && !pinKey(r,self.verified));
    b.snippet = offline ? @"Unavailable" : field(r,@"preview");
    b.enabled = !offline;
    b.detail = field(r,@"status");
    b.target = self;
    b.action = @selector(open:);
    b.toolTip = joined(@[b.name,b.snippet,b.detail]);
    [b setAccessibilityLabel:b.toolTip];
    [b setAccessibilitySelected:b.chosen];
    NSData *key = pinKey(r,self.verified);
    if (key) {
        NSMenu *menu = [NSMenu new];
        NSMenuItem *item = [menu addItemWithTitle:[self.pins containsObject:key] ? @"Unpin" : @"Pin" action:@selector(pin:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = @[r,self.preview ? NSNull.null : sessionView];
        b.menu = menu;
    }
    return b;
}
- (NSArray *)tasks:(NSDictionary *)r {
    return self.available && [r[@"tasks"] isKindOfClass:NSArray.class] ? r[@"tasks"] : @[];
}
- (id)expansionKey:(NSDictionary *)r { return pinKey(r,self.verified) ?: r; }
- (NSButton *)disclosure:(NSDictionary *)r {
    OxiContact *toggle = [OxiContact new];
    toggle.record = r;
    toggle.source = sessionView;
    // Use a standard AppKit disclosure for keyboard and VoiceOver.
    NSButton *arrow = [NSButton buttonWithTitle:@"" target:self action:@selector(toggleList:)];
    [arrow setButtonType:NSButtonTypeOnOff];
    arrow.bordered = NO;
    arrow.imagePosition = NSImageOnly;
    arrow.contentTintColor = NSColor.labelColor;
    NSImageSymbolConfiguration *weight = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightSemibold];
    BOOL expanded = [self.expanded containsObject:[self expansionKey:r]];
    NSString *symbol = expanded ? @"chevron.down" : @"chevron.right";
    arrow.image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] imageWithSymbolConfiguration:weight];
    [arrow.widthAnchor constraintEqualToConstant:22].active = YES;
    [arrow.heightAnchor constraintGreaterThanOrEqualToConstant:24].active = YES;
    arrow.focusRingType = NSFocusRingTypeExterior;
    arrow.state = expanded ? NSControlStateValueOn : NSControlStateValueOff;
    [(NSCell *)arrow.cell setRepresentedObject:toggle];
    [arrow setAccessibilityLabel:[@"Checklist for " stringByAppendingString:field(r,@"title")]];
    [arrow setAccessibilityValue:arrow.state == NSControlStateValueOn ? @"Expanded" : @"Collapsed"];
    return arrow;
}
- (void)toggleList:(NSButton *)button { [self expand:[(NSCell *)button.cell representedObject]]; }
- (void)addTasks:(NSDictionary *)r to:(NSMutableArray *)views {
    if (![self.expanded containsObject:[self expansionKey:r]]) return;
    for (id task in [self tasks:r]) {
        if (![task isKindOfClass:NSDictionary.class]) continue;
        NSString *status = field(task,@"status");
        NSString *symbol = @"circle";
        NSColor *color = NSColor.secondaryLabelColor;
        if ([status.lowercaseString isEqual:@"done"]) { symbol = @"checkmark.circle"; color = NSColor.systemGreenColor; }
        if ([status.lowercaseString isEqual:@"running"]) { symbol = @"waveform"; color = NSColor.systemRedColor; }
        if ([status.lowercaseString isEqual:@"waiting"]) { symbol = @"pause.circle"; color = NSColor.systemOrangeColor; }
        NSTextField *text = label(joined(@[field(task,@"title"),status]),NSFontTextStyleCallout);
        text.selectable = NO;
        NSStackView *line = [NSStackView stackViewWithViews:@[symbolView(symbol,nil,15,color),text,[NSView new]]];
        line.edgeInsets = NSEdgeInsetsMake(3,28,3,4);
        [views addObject:line];
    }
}
- (void)reload {
    self.machine.target = self.owner;
    self.machine.name = slot[0].length ? slot[0] : @"Choose machine";
    self.machine.snippet = slot[2];
    self.machine.record = @{@"key":field(displayV1,@"peer")};
    self.machine.toolTip = joined(@[self.machine.name,self.machine.snippet,@"Switch machine"]);
    [self.machine setAccessibilityLabel:self.machine.toolTip];
    self.machine.needsDisplay = YES;
    if (!self.preview) {
        id rows = sessionView[@"conversations"];
        if ([rows isKindOfClass:NSArray.class]) self.items = rows;
        else {
            // Older catalog snapshots have no verified pin key or safe preview.
            NSMutableArray *catalog = [NSMutableArray new];
            if (self.available) for (PreviewRow *item in ordered) {
                if (!item.eventName) continue;
                [catalog addObject:@{@"title":item.text,@"bot":field(item.payload,@"id"),
                    @"id":field(item.payload,@"thread")}];
            }
            self.items = catalog;
        }
    }
    self.current = nil;
    NSMutableDictionary *keyed = [NSMutableDictionary new];
    NSMutableArray *recent = [NSMutableArray new], *shelf = [NSMutableArray new], *views = [NSMutableArray new];
    NSMutableSet *seen = [NSMutableSet new];
    for (id row in self.items) {
        if (![row isKindOfClass:NSDictionary.class]) continue;
        NSData *key = pinKey(row,self.verified);
        if (key && keyed[key]) continue;
        NSString *bot = field(row,@"bot"), *thread = field(row,@"id");
        if (!self.preview && !bot.length && !thread.length) continue;
        NSArray *route = bot.length ? @[@"bot",bot] : @[@"thread",thread];
        if ((bot.length || thread.length) && [seen containsObject:route]) continue;
        [seen addObject:route];
        if (key) keyed[key] = row;
        if (!key || ![self.pins containsObject:key]) [recent addObject:row];
    }
    for (NSData *k in self.pins) if (keyed[k]) [shelf addObject:keyed[k]];
    NSInteger cols = MAX(2,self.columns);
    if (shelf.count) [views addObject:label(@"Pinned",NSFontTextStyleSubheadline)];
    for (NSUInteger i=0;i<shelf.count;i+=cols) {
        NSStackView *line = [NSStackView new];
        line.distribution = NSStackViewDistributionFillEqually;
        line.spacing = 3;
        for (NSInteger j=0;j<cols;j++) {
            if (i+j>=shelf.count) { [line addArrangedSubview:[NSView new]]; continue; }
            NSDictionary *r = shelf[i+j];
            OxiContact *b = [self contact:r compact:YES];
            if ([self tasks:r].count) {
                NSStackView *cell = column(@[b,[self disclosure:r]],0);
                cell.alignment = NSLayoutAttributeCenterX;
                cell.spacing = 0;
                [b.widthAnchor constraintEqualToAnchor:cell.widthAnchor].active = YES;
                [line addArrangedSubview:cell];
            } else [line addArrangedSubview:b];
        }
        [views addObject:line];
        for (NSUInteger j=i;j<MIN(i+cols,shelf.count);j++) [self addTasks:shelf[j] to:views];
    }
    if (recent.count) [views addObject:label(@"Recent",NSFontTextStyleSubheadline)];
    for (NSDictionary *r in recent) {
        NSStackView *line = [NSStackView stackViewWithViews:@[[self contact:r compact:NO]]];
        line.spacing = 2;
        if ([self tasks:r].count) [line addArrangedSubview:[self disclosure:r]];
        [views addObject:line];
        [self addTasks:r to:views];
        NSBox *separator = [NSBox new];
        separator.boxType = NSBoxSeparator;
        [views addObject:separator];
    }
    if (!views.count) [views addObject:label(self.available ? @"No conversations available" : @"Offline · Browse machines to connect",NSFontTextStyleBody)];
    NSStackView *list = column(views,2);
    list.spacing = 5;
    NSClipView *clip = self.scroll.contentView;
    CGFloat y = NSMinY(self.scroll.documentVisibleRect);
    NSView *doc = [FlippedDocument new];
    self.scroll.documentView = doc;
    [doc addSubview:list];
    doc.translatesAutoresizingMaskIntoConstraints = list.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [doc.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [doc.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [doc.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [list.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [list.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [list.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [list.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor]]];
    [doc layoutSubtreeIfNeeded];
    [doc scrollPoint:NSMakePoint(0,y)];
    self.rail.needsDisplay = YES;
}
@end
