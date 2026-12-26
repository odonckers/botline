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

@interface OxiEditor : NSTextView
@end
@implementation OxiEditor
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    if (self.string.length || self.hasMarkedText) return;
    NSString *prompt = self.editable ? @"Message the agent…" : @"Read-only conversation";
    [prompt drawAtPoint:NSMakePoint(self.textContainerInset.width + self.textContainer.lineFragmentPadding,
        self.textContainerInset.height) withAttributes:@{NSFontAttributeName:self.font,
        NSForegroundColorAttributeName:NSColor.placeholderTextColor}];
}
@end

static NSView *composer(NSTextView *editor, NSButton *send, NSString *hint, id owner) {
    NSScrollView *scroll = [NSScrollView new];
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    editor.richText = NO;
    editor.allowsUndo = YES;
    editor.drawsBackground = NO;
    editor.font = [NSFont systemFontOfSize:MAX(15,[NSFont preferredFontForTextStyle:NSFontTextStyleBody options:@{}].pointSize)];
    editor.textContainerInset = NSMakeSize(3,4);
    editor.verticallyResizable = YES;
    editor.horizontallyResizable = NO;
    editor.textContainer.widthTracksTextView = YES;
    editor.autoresizingMask = NSViewWidthSizable;
    editor.maxSize = NSMakeSize(CGFLOAT_MAX,CGFLOAT_MAX);
    [editor setAccessibilityLabel:hint];
    scroll.documentView = editor;
    [scroll.heightAnchor constraintEqualToConstant:38].active = YES;
    send.image = [NSImage imageWithSystemSymbolName:@"arrow.up.circle.fill" accessibilityDescription:@"Send"];
    send.imagePosition = NSImageOnly;
    send.bordered = NO;
    send.toolTip = @"Send (⌘Return)";
    NSButton *shield = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"shield" accessibilityDescription:@"Machine and permissions"]
        target:owner action:@selector(intent:)];
    shield.bordered = NO;
    shield.tag = 13;
    shield.toolTip = @"Machine and permissions";
    NSButton *context = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"plus.circle" accessibilityDescription:@"Show captured context"]
        target:owner action:@selector(showChanges:)];
    context.bordered = NO;
    context.toolTip = @"Review captured changes and outputs";
    NSTextField *caption = label(hint,NSFontTextStyleCallout);
    caption.textColor = NSColor.secondaryLabelColor;
    caption.identifier = @"composerHint";
    send.image = [send.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:28 weight:NSFontWeightMedium]];
    for (NSButton *control in @[context,shield,send]) {
        if (control != send) control.image = [control.image imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithPointSize:18 weight:NSFontWeightMedium]];
        [control.widthAnchor constraintEqualToConstant:30].active = YES;
        [control.heightAnchor constraintEqualToConstant:30].active = YES;
    }
    NSStackView *input = [NSStackView stackViewWithViews:@[context,shield,caption,[NSView new],send]];
    NSStackView *group = column(@[scroll,input],8);
    group.spacing = 2;
    group.wantsLayer = YES;
    group.layer.cornerRadius = 16;
    group.layer.borderWidth = 1;
    group.layer.backgroundColor = [NSColor colorWithWhite:0.5 alpha:0.12].CGColor;
    group.layer.borderColor = [NSColor colorWithWhite:0.6 alpha:0.34].CGColor;
    CALayer *edge = [CALayer layer];
    edge.frame = CGRectMake(0,0,NSWidth(group.bounds),1);
    edge.autoresizingMask = kCALayerWidthSizable;
    edge.backgroundColor = [NSColor colorWithWhite:1 alpha:0.14].CGColor;
    [group.layer addSublayer:edge];
    group.layer.shadowOpacity = 0.10;
    group.layer.shadowRadius = 6;
    group.layer.shadowOffset = CGSizeMake(0,-2);
    NSView *wrapper = [NSView new];
    group.translatesAutoresizingMaskIntoConstraints = NO;
    [wrapper addSubview:group];
    [NSLayoutConstraint activateConstraints:@[
        [group.topAnchor constraintEqualToAnchor:wrapper.topAnchor],
        [group.bottomAnchor constraintEqualToAnchor:wrapper.bottomAnchor],
        [group.centerXAnchor constraintEqualToAnchor:wrapper.centerXAnchor],
        [group.widthAnchor constraintLessThanOrEqualToConstant:608],
        [group.widthAnchor constraintLessThanOrEqualToAnchor:wrapper.widthAnchor constant:-24]]];
    // Fill the available inset up to the cap without asking the window to grow.
    NSLayoutConstraint *goal = [group.widthAnchor constraintEqualToAnchor:wrapper.widthAnchor constant:-24];
    goal.priority = NSLayoutPriorityDefaultLow + 1;
    goal.active = YES;
    return wrapper;
}
