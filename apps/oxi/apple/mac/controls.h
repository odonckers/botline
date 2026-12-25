// Keep AppKit disclosure, focus and AX selection. Draw one opaque background
// without the source-list material compositing another selection above it.
@interface OxiOutline : NSOutlineView
@end
@implementation OxiOutline
- (BOOL)allowsVibrancy { return NO; }
@end

@interface OxiOutlineLabel : NSTextField
@end
@implementation OxiOutlineLabel
- (BOOL)allowsVibrancy { return NO; }
@end

@interface OxiRowView : NSTableRowView
@end
@implementation OxiRowView
- (BOOL)allowsVibrancy { return NO; }
- (NSBackgroundStyle)interiorBackgroundStyle { return NSBackgroundStyleNormal; }
- (void)setSelected:(BOOL)value {
    [super setSelected:value];
    self.needsDisplay = YES;
}
- (void)setEmphasized:(BOOL)value {
    [super setEmphasized:value];
    self.needsDisplay = YES;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}
- (void)drawBackgroundInRect:(NSRect)dirty {
    [super drawBackgroundInRect:dirty];
    if (!self.selected) return;
    NSRect rect = NSInsetRect(self.bounds,3,1);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:7 yRadius:7];
    BOOL dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:
        @[NSAppearanceNameDarkAqua,NSAppearanceNameAqua]] isEqual:NSAppearanceNameDarkAqua];
    CGFloat white = dark ? (self.emphasized ? 0.22 : 0.18) : (self.emphasized ? 0.90 : 0.94);
    [[NSColor colorWithSRGBRed:white green:white blue:white alpha:1] setFill];
    [path fill];
    [NSColor.separatorColor setStroke];
    [path stroke];
}
@end

static NSImageView *symbolView(NSString *name, NSString *description, CGFloat width, NSColor *color) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:description];
    NSImageView *view = [NSImageView imageViewWithImage:image];
    view.contentTintColor = color;
    [view.widthAnchor constraintEqualToConstant:width].active = YES;
    return view;
}

static NSView *space(CGFloat height) {
    NSView *s = [NSView new];
    [s.heightAnchor constraintEqualToConstant:height].active = YES;
    return s;
}
static NSView *markView(CGFloat size) {
    id mark = artwork(@"header.png",627,627);
    if (!mark) return symbolView(@"person.crop.circle",nil,size,NSColor.secondaryLabelColor);
    NSView *icon = [NSView new];
    icon.wantsLayer = YES;
    pixelLayer(icon.layer,mark);
    icon.layer.cornerRadius = size*0.24;
    icon.layer.masksToBounds = YES;
    [icon.widthAnchor constraintEqualToConstant:size].active = YES;
    [icon.heightAnchor constraintEqualToConstant:size].active = YES;
    return icon;
}
static NSView *bubble(NSString *text, BOOL user) {
    NSTextField *body = label(text,NSFontTextStyleBody);
    body.font = [NSFont systemFontOfSize:MAX(16,body.font.pointSize)];
    body.lineBreakMode = NSLineBreakByWordWrapping;
    NSStackView *box = column(@[body],user ? 13 : 0);
    NSView *wrapper = [NSView new];
    box.translatesAutoresizingMaskIntoConstraints = NO;
    [wrapper addSubview:box];
    [NSLayoutConstraint activateConstraints:@[
        [box.topAnchor constraintEqualToAnchor:wrapper.topAnchor],
        [box.bottomAnchor constraintEqualToAnchor:wrapper.bottomAnchor],
        [box.trailingAnchor constraintEqualToAnchor:wrapper.trailingAnchor],
        [box.leadingAnchor constraintGreaterThanOrEqualToAnchor:wrapper.leadingAnchor constant:40]]];
    if (user) {
        box.wantsLayer = YES;
        box.layer.cornerRadius = 16;
        box.layer.backgroundColor = [NSColor colorWithWhite:0.5 alpha:0.13].CGColor;
        [body setAccessibilityLabel:[@"You. " stringByAppendingString:text]];
    } else {
        [box.leadingAnchor constraintEqualToAnchor:wrapper.leadingAnchor constant:40].active = YES;
    }
    return wrapper;
}
static NSView *insetRow(NSView *v) {
    NSView *wrapper = [NSView new];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    [wrapper addSubview:v];
    [NSLayoutConstraint activateConstraints:@[
        [v.leadingAnchor constraintEqualToAnchor:wrapper.leadingAnchor constant:40],
        [v.trailingAnchor constraintEqualToAnchor:wrapper.trailingAnchor],
        [v.topAnchor constraintEqualToAnchor:wrapper.topAnchor],
        [v.bottomAnchor constraintEqualToAnchor:wrapper.bottomAnchor]]];
    return wrapper;
}
@interface OxiDisclosure : NSButton
@property(weak) NSTextField *detail;
@end
@implementation OxiDisclosure
- (BOOL)isAccessibilityExpanded { return self.state == NSControlStateValueOn; }
- (void)toggleDetail:(id)sender {
    self.detail.hidden = ![self isAccessibilityExpanded];
    NSAccessibilityPostNotification(self,NSAccessibilityValueChangedNotification);
}
@end

static NSView *toolRow(NSString *text, NSString *symbol, NSColor *color, NSString *detail) {
    NSArray *parts = [text componentsSeparatedByString:@"    ·    "];
    NSTextField *name = label(parts.firstObject,NSFontTextStyleBody);
    name.font = [NSFont systemFontOfSize:MAX(14,name.font.pointSize)];
    NSTextField *state = label(parts.count==2 ? parts.lastObject : @"",NSFontTextStyleCallout);
    state.textColor = NSColor.secondaryLabelColor;
    NSStackView *row = [NSStackView stackViewWithViews:@[symbolView(symbol,nil,18,color),name,[NSView new],state]];
    row.spacing = 10;
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:25].active = YES;
    if (!detail.length) return insetRow(row);
    NSTextField *description = label(detail,NSFontTextStyleBody);
    description.textColor = NSColor.secondaryLabelColor;
    OxiDisclosure *toggle = [[OxiDisclosure alloc] initWithFrame:NSZeroRect];
    [toggle setButtonType:NSButtonTypeOnOff];
    toggle.bezelStyle = NSBezelStyleDisclosure;
    toggle.title = @"";
    toggle.detail = description;
    toggle.target = toggle;
    toggle.action = @selector(toggleDetail:);
    toggle.toolTip = [@"Inspect " stringByAppendingString:parts.firstObject];
    [toggle setAccessibilityLabel:toggle.toolTip];
    [toggle setAccessibilityHelp:@"Press Space to show or hide details."];
    [row addArrangedSubview:toggle];
    NSStackView *group = column(@[row,description],0);
    group.detachesHiddenViews = YES;
    description.hidden = YES;
    return insetRow(group);
}

static NSView *composer(NSTextView *editor, NSButton *send, NSString *hint) {
    NSScrollView *scroll = [NSScrollView new];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    editor.richText = NO;
    editor.allowsUndo = YES;
    editor.drawsBackground = NO;
    editor.font = [NSFont preferredFontForTextStyle:NSFontTextStyleBody options:@{}];
    editor.textContainerInset = NSMakeSize(3,4);
    editor.verticallyResizable = YES;
    editor.horizontallyResizable = NO;
    editor.textContainer.widthTracksTextView = YES;
    editor.autoresizingMask = NSViewWidthSizable;
    editor.maxSize = NSMakeSize(CGFLOAT_MAX,CGFLOAT_MAX);
    [editor setAccessibilityLabel:hint];
    scroll.documentView = editor;
    [scroll.heightAnchor constraintEqualToConstant:48].active = YES;
    send.image = [NSImage imageWithSystemSymbolName:@"arrow.up.circle.fill" accessibilityDescription:@"Send"];
    send.imagePosition = NSImageOnly;
    send.bordered = NO;
    send.toolTip = @"Send (⌘Return)";
    NSStackView *input = [NSStackView stackViewWithViews:@[scroll,send]];
    NSStackView *box = column(@[input],8);
    box.wantsLayer = YES;
    box.layer.cornerRadius = 14;
    box.layer.borderWidth = 1;
    box.layer.borderColor = [NSColor colorWithWhite:0.5 alpha:0.35].CGColor;
    NSTextField *caption = label(hint,NSFontTextStyleCallout);
    caption.textColor = NSColor.secondaryLabelColor;
    NSStackView *group = column(@[caption,box],0);
    group.spacing = 6;
    NSView *wrapper = [NSView new];
    group.translatesAutoresizingMaskIntoConstraints = NO;
    [wrapper addSubview:group];
    [NSLayoutConstraint activateConstraints:@[
        [group.topAnchor constraintEqualToAnchor:wrapper.topAnchor],
        [group.bottomAnchor constraintEqualToAnchor:wrapper.bottomAnchor],
        [group.centerXAnchor constraintEqualToAnchor:wrapper.centerXAnchor],
        [group.widthAnchor constraintLessThanOrEqualToConstant:712],
        [group.widthAnchor constraintLessThanOrEqualToAnchor:wrapper.widthAnchor constant:-24]]];
    NSLayoutConstraint *goal = [group.widthAnchor constraintEqualToConstant:712];
    goal.priority = 749;
    goal.active = YES;
    return wrapper;
}
