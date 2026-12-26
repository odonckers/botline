// The host consumes a projected patch. Paths and text are display strings only.
static NSArray *safeArray(id value) {
    return [value isKindOfClass:NSArray.class] ? value : @[];
}
static NSArray *patchFiles(NSDictionary *patch) {
    NSMutableArray *files = [NSMutableArray new];
    for (id f in safeArray(patch[@"files"])) {
        if (![f isKindOfClass:NSDictionary.class] || !field(f,@"path").length ||
            ![f[@"added"] isKindOfClass:NSNumber.class] || ![f[@"removed"] isKindOfClass:NSNumber.class] ||
            ![f[@"lines"] isKindOfClass:NSArray.class]) continue;
        [files addObject:f];
    }
    return files;
}
static NSTextField *codeLabel(NSString *value) {
    NSTextField *field = label(value,NSFontTextStyleBody);
    field.font = [NSFont monospacedSystemFontOfSize:13*navScale() weight:NSFontWeightRegular];
    field.lineBreakMode = NSLineBreakByWordWrapping;
    return field;
}
static NSView *codeLine(NSDictionary *line, NSInteger side, BOOL wrap) {
    NSString *kind = field(line,@"kind");
    BOOL added = [kind isEqual:@"add"], removed = [kind isEqual:@"remove"];
    BOOL blank = (added && side<0) || (removed && side>0);
    NSString *old = field(line,@"old"), *next = field(line,@"new");
    NSString *numbers = side ? (side<0 ? old : next) :
        [NSString stringWithFormat:@"%@  %@",[[@"    " stringByAppendingString:old] substringFromIndex:MIN(old.length,4ul)],
        [[@"    " stringByAppendingString:next] substringFromIndex:MIN(next.length,4ul)]];
    NSTextField *gutter = codeLabel(blank ? @"" : numbers);
    gutter.alignment = NSTextAlignmentRight;
    gutter.textColor = NSColor.secondaryLabelColor;
    gutter.selectable = NO;
    [gutter.widthAnchor constraintGreaterThanOrEqualToConstant:(side ? 34 : 82)*navScale()].active = YES;
    NSTextField *sign = codeLabel(blank ? @"" : added ? @"+" : removed ? @"−" : @" ");
    [sign.widthAnchor constraintEqualToConstant:12*navScale()].active = YES;
    NSTextField *body = codeLabel(blank ? @"" : field(line,@"text"));
    if (!wrap) {
        body.maximumNumberOfLines = 1;
        body.lineBreakMode = NSLineBreakByClipping;
        [body setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    NSStackView *row = [NSStackView stackViewWithViews:@[gutter,sign,body,[NSView new]]];
    row.spacing = 6;
    row.alignment = NSLayoutAttributeTop;
    row.edgeInsets = NSEdgeInsetsMake(3,4,3,5);
    if (!blank && (added || removed || [kind isEqual:@"hunk"])) {
        NSColor *accent = added ? NSColor.systemGreenColor : removed ? NSColor.systemRedColor : NSColor.systemBlueColor;
        row.wantsLayer = YES;
        row.layer.backgroundColor = [accent colorWithAlphaComponent:0.14].CGColor;
        sign.textColor = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? NSColor.labelColor : accent;
    }
    return row;
}

@interface OxiPatchPanel : NSObject
@property(strong) NSStackView *view, *options;
@property(strong) NSSegmentedControl *tabs, *mode;
@property(strong) NSButton *wrap;
@property(strong) NSScrollView *scroll;
@property(strong) NSMutableIndexSet *folded;
@property(strong) NSDictionary *patch;
@property(copy) NSArray *outputs, *tasks;
@property(copy) NSDictionary *requestScope;
@property(strong) NSMutableArray<NSView *> *fileHeaders;
- (void)refresh;
@end
@implementation OxiPatchPanel
- (instancetype)initWithOwner:(id)owner {
    self = [super init];
    if (!self) return nil;
    _folded = [NSMutableIndexSet indexSet];
    _tabs = [NSSegmentedControl segmentedControlWithLabels:@[@"Changes",@"Outputs",@"Tasks"]
        trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(update:)];
    _tabs.selectedSegment = 0;
    _tabs.segmentStyle = NSSegmentStyleRounded;
    _tabs.selectedSegmentBezelColor = NSColor.controlAccentColor;
    [_tabs setAccessibilityLabel:@"Inspector"];
    NSButton *close = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Close inspector"]
        target:owner action:@selector(closeInspector:)];
    close.bordered = NO;
    close.toolTip = @"Close selected panel";
    [close setAccessibilityLabel:close.toolTip];
    NSPopUpButton *more = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [more addItemsWithTitles:@[@"+",@"Changes",@"Outputs",@"Tasks",@"Terminal unavailable"]];
    more.menu.autoenablesItems = NO;
    [more itemAtIndex:4].enabled = NO;
    more.target = self;
    more.action = @selector(pick:);
    [more setAccessibilityLabel:@"Open panel"];
    NSStackView *bar = [NSStackView stackViewWithViews:@[_tabs,close,[NSView new],more]];
    _mode = [NSSegmentedControl segmentedControlWithLabels:@[@"Unified",@"Split"] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(update:)];
    _mode.selectedSegment = 0;
    _mode.controlSize = NSControlSizeSmall;
    _wrap = [NSButton checkboxWithTitle:@"Wrap" target:self action:@selector(update:)];
    _wrap.state = NSControlStateValueOn;
    NSPopUpButton *scope = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [scope addItemsWithTitles:@[@"Captured",@"Last Turn",@"Uncommitted",@"Branch"]];
    scope.menu.autoenablesItems = NO;
    for (NSInteger i=1;i<scope.numberOfItems;i++) [scope itemAtIndex:i].enabled = NO;
    scope.toolTip = @"Only captured tool output is available. No repository or branch data was supplied.";
    scope.controlSize = NSControlSizeSmall;
    NSStackView *format = [NSStackView stackViewWithViews:@[scope,[NSView new],_mode,_wrap]];
    NSTextField *limits = label(@"Only captured tool output appears here. Turn and Git scopes aren’t available.",NSFontTextStyleBody);
    limits.textColor = NSColor.labelColor;
    _options = column(@[format,limits],0);
    _options.spacing = 6;
    _scroll = [NSScrollView new];
    _scroll.drawsBackground = NO;
    _scroll.hasVerticalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _view = column(@[bar,_options,_scroll],12);
    return self;
}
- (void)pick:(NSPopUpButton *)sender {
    if (sender.indexOfSelectedItem<1 || sender.indexOfSelectedItem>3) return;
    self.tabs.selectedSegment = sender.indexOfSelectedItem-1;
    [self refresh];
}
- (void)update:(id)sender {
    if (sender == self.mode)
        self.wrap.state = self.mode.selectedSegment ? NSControlStateValueOff : NSControlStateValueOn;
    [self refresh];
}
- (void)fold:(NSButton *)sender {
    if ([self.folded containsIndex:sender.tag]) [self.folded removeIndex:sender.tag];
    else [self.folded addIndex:sender.tag];
    [self refresh];
}
- (void)refresh {
    self.fileHeaders = [NSMutableArray new];
    NSMutableArray *rows = [NSMutableArray new];
    BOOL changes = self.tabs.selectedSegment == 0;
    self.options.hidden = !changes;
    BOOL wrap = !changes || self.wrap.state == NSControlStateValueOn;
    if (changes) {
        NSArray *files = patchFiles(self.patch);
        if (!files.count) {
            NSString *message = self.requestScope ? @"Output requested. No patch has been supplied for this selection." :
                @"No captured changes. Choose Inspect output on a command or tool in the conversation.";
            [rows addObject:label(message,NSFontTextStyleBody)];
        }
        if ([self.patch[@"truncated"] isEqual:@YES]) [rows addObject:label(@"Partial patch · Output truncated",NSFontTextStyleHeadline)];
        NSInteger index = 0;
        for (NSDictionary *file in files) {
            BOOL folded = [self.folded containsIndex:index];
            NSButton *button = [NSButton buttonWithTitle:@"" target:self action:@selector(fold:)];
            button.bezelStyle = NSBezelStyleDisclosure;
            [button setButtonType:NSButtonTypeOnOff];
            button.state = folded ? NSControlStateValueOff : NSControlStateValueOn;
            button.tag = index++;
            [button setAccessibilityLabel:field(file,@"path")];
            NSTextField *path = label(file[@"path"],NSFontTextStyleHeadline);
            path.lineBreakMode = NSLineBreakByCharWrapping;
            NSTextField *plus = codeLabel([NSString stringWithFormat:@"+%@",file[@"added"]]);
            NSTextField *minus = codeLabel([NSString stringWithFormat:@"−%@",file[@"removed"]]);
            plus.textColor = NSColor.systemGreenColor;
            minus.textColor = NSColor.systemRedColor;
            NSStackView *head = [NSStackView stackViewWithViews:@[button,path,[NSView new],plus,minus]];
            head.edgeInsets = NSEdgeInsetsMake(12,3,10,6);
            [self.fileHeaders addObject:head];
            [rows addObject:head];
            if (folded) continue;
            for (id line in file[@"lines"]) {
                if (![line isKindOfClass:NSDictionary.class]) continue;
                if (self.mode.selectedSegment == 0 || [field(line,@"kind") isEqual:@"hunk"]) {
                    [rows addObject:codeLine(line,0,wrap)];
                } else {
                    NSStackView *pair = [NSStackView stackViewWithViews:@[codeLine(line,-1,wrap),codeLine(line,1,wrap)]];
                    pair.distribution = NSStackViewDistributionFillEqually;
                    pair.spacing = 1;
                    [rows addObject:pair];
                }
            }
        }
    } else {
        BOOL tools = self.tabs.selectedSegment == 1;
        for (NSString *text in (tools ? self.outputs : self.tasks)) {
            [rows addObject:tools ? codeLabel(text) : label(text,NSFontTextStyleBody)];
            [rows addObject:space(12)];
        }
        if (!rows.count) [rows addObject:label(tools ? @"No captured output." : @"No tasks supplied.",NSFontTextStyleBody)];
    }
    NSStackView *content = column(rows,0);
    content.spacing = 0;
    self.scroll.hasHorizontalScroller = !wrap;
    NSClipView *clip = self.scroll.contentView;
    NSView *doc = [FlippedDocument new];
    self.scroll.documentView = doc;
    [doc addSubview:content];
    doc.translatesAutoresizingMaskIntoConstraints = content.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [doc.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [doc.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [doc.widthAnchor constraintGreaterThanOrEqualToAnchor:clip.widthAnchor],
        [content.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [content.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor]]];
    NSLayoutConstraint *width = [doc.widthAnchor constraintEqualToAnchor:clip.widthAnchor];
    width.priority = wrap ? NSLayoutPriorityRequired : 250;
    width.active = YES;
}
@end
