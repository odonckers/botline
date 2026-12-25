#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
@interface FlippedDocument : NSView
@end
@implementation FlippedDocument
- (BOOL)isFlipped { return YES; }
@end

// Synchronous UTF-8 copy. No retained Blood pointers, callbacks or transport.
static NSString *slot[21];
uint64_t oxi_put(uint64_t index, const uint8_t *bytes, uint64_t length) {
    if (![NSThread isMainThread] || index >= 21 || (!bytes && length)) return 0;
    @autoreleasepool {
        NSString *s = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
        if (!s) return 0;
        slot[index] = s;
        return 1;
    }
}

static NSTextField *label(NSString *text, NSFontTextStyle style) {
    NSTextField *field = [NSTextField wrappingLabelWithString:text];
    field.font = [NSFont preferredFontForTextStyle:style options:@{}];
    field.selectable = YES;
    field.maximumNumberOfLines = 0;
    [field setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return field;
}

static NSStackView *column(NSArray<NSView *> *views, CGFloat inset) {
    NSStackView *stack = [NSStackView stackViewWithViews:views];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 12;
    stack.edgeInsets = NSEdgeInsetsMake(inset,inset,inset,inset);
    stack.detachesHiddenViews = NO;
    for (NSView *v in views) {
        if (![v isKindOfClass:NSButton.class])
            [v.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-2*inset].active = YES;
    }
    return stack;
}

static NSViewController *controller(NSView *v) {
    NSViewController *vc = [NSViewController new];
    vc.view = v;
    return vc;
}

@interface LookoutHost : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate, NSToolbarDelegate, NSWindowDelegate>
@property(strong) NSWindow *window;
@property(strong) NSSplitViewController *split;
@property(strong) NSSplitViewItem *inspector;
@property(strong) NSTextField *heading, *detail, *status;
@property(strong) NSOutlineView *outline;
@property NSInteger event;
@end

@implementation LookoutHost
- (NSInteger)outlineView:(NSOutlineView *)v numberOfChildrenOfItem:(id)item {
    return [item isEqual:@2] ? 0 : 1;
}
- (id)outlineView:(NSOutlineView *)v child:(NSInteger)i ofItem:(id)item {
    return item ? @([item integerValue]+1) : @0;
}
- (BOOL)outlineView:(NSOutlineView *)v isItemExpandable:(id)item {
    return ![item isEqual:@2];
}
- (NSView *)outlineView:(NSOutlineView *)v viewForTableColumn:(NSTableColumn *)c item:(NSNumber *)item {
    NSInteger i = item.integerValue;
    NSTextField *f = [NSTextField labelWithString:slot[i]];
    f.font = [NSFont preferredFontForTextStyle:NSFontTextStyleCallout options:@{}];
    f.lineBreakMode = NSLineBreakByTruncatingTail;
    f.toolTip = slot[i];
    NSImageView *icon = [NSImageView imageViewWithImage:
        [NSImage imageWithSystemSymbolName:@[@"desktopcomputer",@"person",@"clock"][i] accessibilityDescription:nil]];
    return [NSStackView stackViewWithViews:@[icon,f]];
}
- (void)wake:(NSInteger)tag {
    self.event = tag;
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}
- (void)windowWillClose:(NSNotification *)note { [self wake:0]; }
- (void)intent:(id)sender { [self wake:[sender tag]]; }
- (void)toggle:(id)sender { [self.split toggleSidebar:sender]; }
- (void)activateRow:(id)sender {
    if (self.outline.selectedRow >= 0)
        [self wake:[[self.outline itemAtRow:self.outline.selectedRow] isEqual:@0] ? 13 : 9];
}
- (NSButton *)button:(NSInteger)i {
    NSButton *b = [NSButton buttonWithTitle:slot[i] target:self action:@selector(intent:)];
    b.tag = i == 7 ? 5 : i;
    return b;
}
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)bar {
    return @[@"sidebar", NSToolbarFlexibleSpaceItemIdentifier, @"9",@"15",@"17",@"11"];
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)bar {
    return [self toolbarDefaultItemIdentifiers:bar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)bar itemForItemIdentifier:(NSString *)key willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:key];
    NSInteger i = key.integerValue;
    item.label = i ? slot[i] : @"Toggle Sidebar";
    item.toolTip = item.label;
    item.image = [NSImage imageWithSystemSymbolName:
        (@{@"sidebar":@"sidebar.left",@"9":@"waveform",@"15":@"command",@"17":@"plus",@"11":@"sidebar.right"})[key]
        accessibilityDescription:item.label];
    item.target = self;
    item.tag = i;
    item.action = i ? @selector(intent:) : @selector(toggle:);
    return item;
}
- (void)menus {
    NSMenu *bar = [NSMenu new];
    NSMenu *app = [[NSMenu alloc] initWithTitle:@"Oxi"];
    [bar addItemWithTitle:@"Oxi" action:NULL keyEquivalent:@""].submenu = app;
    [app addItemWithTitle:@"Quit Oxi" action:@selector(performClose:) keyEquivalent:@"q"];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [bar addItemWithTitle:@"Edit" action:NULL keyEquivalent:@""].submenu = edit;
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSMenu *view = [[NSMenu alloc] initWithTitle:@"View"];
    [bar addItemWithTitle:@"View" action:NULL keyEquivalent:@""].submenu = view;
    NSMenuItem *sidebar = [view addItemWithTitle:@"Toggle Sidebar" action:@selector(toggle:) keyEquivalent:@"s"];
    sidebar.target = self;
    sidebar.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagCommand;
    for (NSNumber *num in @[@15,@9,@17,@11]) {
        NSInteger i = num.integerValue;
        NSMenuItem *item = [view addItemWithTitle:slot[i] action:@selector(intent:)
            keyEquivalent:(@{@15:@"p",@9:@".",@17:@"t",@11:@"m"})[num]];
        item.keyEquivalentModifierMask = NSEventModifierFlagCommand | ((i==15 || i==11) ? NSEventModifierFlagShift : 0);
        item.target = self;
        item.tag = i;
    }
    [view addItemWithTitle:@"Close Window" action:@selector(performClose:) keyEquivalent:@"w"];
    NSApp.mainMenu = bar;
}
- (void)open {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [self menus];
    self.split = [NSSplitViewController new];
    self.split.splitView.vertical = YES;
    self.split.splitView.dividerStyle = NSSplitViewDividerStyleThin;

    NSOutlineView *tree = [NSOutlineView new];
    self.outline = tree;
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"machine"];
    col.resizingMask = NSTableColumnAutoresizingMask;
    [tree addTableColumn:col];
    tree.outlineTableColumn = col;
    tree.headerView = nil;
    tree.style = NSTableViewStyleSourceList;
    tree.rowHeight = 26;
    tree.indentationPerLevel = 11;
    tree.backgroundColor = NSColor.clearColor;
    tree.dataSource = self;
    tree.delegate = self;
    tree.target = self;
    tree.doubleAction = @selector(activateRow:);
    [tree setAccessibilityLabel:slot[19]];
    NSScrollView *list = [NSScrollView new];
    list.drawsBackground = NO;
    list.hasVerticalScroller = YES;
    list.documentView = tree;
    NSButton *plus = [self button:17];
    plus.image = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:slot[17]];
    plus.imagePosition = NSImageOnly;
    plus.bordered = NO;
    plus.toolTip = slot[17];
    NSStackView *head = [NSStackView stackViewWithViews:@[label(slot[19],NSFontTextStyleSubheadline),[NSView new],plus]];
    NSStackView *side = column(@[head,list,[self button:13]],8);
    NSSplitViewItem *sidebar = [NSSplitViewItem sidebarWithViewController:controller(side)];
    sidebar.minimumThickness = 210;
    sidebar.maximumThickness = 340;
    sidebar.preferredThicknessFraction = 0.19;
    sidebar.canCollapse = YES;
    [self.split addSplitViewItem:sidebar];

    NSProgressIndicator *progress = [NSProgressIndicator new];
    progress.indeterminate = NO;
    progress.maxValue = 2;
    progress.doubleValue = 1;
    [progress setAccessibilityLabel:slot[3]];
    NSStackView *thread = column(@[label(slot[4],NSFontTextStyleBody),progress,
        label(slot[5],NSFontTextStyleHeadline),label(slot[6],NSFontTextStyleBody),[self button:7]],20);
    NSScrollView *scroll = [NSScrollView new];
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    NSView *doc = [FlippedDocument new];
    scroll.documentView = doc;
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    thread.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:thread];
    [NSLayoutConstraint activateConstraints:@[
        [doc.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
        [doc.topAnchor constraintEqualToAnchor:scroll.contentView.topAnchor],
        [doc.leadingAnchor constraintEqualToAnchor:scroll.contentView.leadingAnchor],
        [thread.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [thread.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor],
        [thread.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [thread.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor]]];
    NSTextField *draft = [NSTextField new];
    draft.placeholderString = slot[8];
    draft.font = [NSFont preferredFontForTextStyle:NSFontTextStyleBody options:@{}];
    [draft setAccessibilityLabel:slot[8]];
    NSStackView *center = column(@[scroll,draft],8);
    NSVisualEffectView *paper = [NSVisualEffectView new];
    paper.material = NSVisualEffectMaterialContentBackground;
    paper.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    paper.wantsLayer = YES;
    paper.layer.cornerRadius = 8;
    paper.layer.masksToBounds = YES;
    [paper addSubview:center];
    center.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [center.topAnchor constraintEqualToAnchor:paper.topAnchor],
        [center.bottomAnchor constraintEqualToAnchor:paper.bottomAnchor],
        [center.leadingAnchor constraintEqualToAnchor:paper.leadingAnchor],
        [center.trailingAnchor constraintEqualToAnchor:paper.trailingAnchor]]];
    NSSplitViewItem *main = [NSSplitViewItem splitViewItemWithViewController:controller(paper)];
    main.minimumThickness = 410;
    [self.split addSplitViewItem:main];

    self.heading = label(slot[9],NSFontTextStyleHeadline);
    self.detail = label(slot[10],NSFontTextStyleBody);
    self.status = label(@"",NSFontTextStyleCaption1);
    NSStackView *info = column(@[self.heading,self.detail,self.status,[NSView new]],16);
    self.inspector = [NSSplitViewItem inspectorWithViewController:controller(info)];
    self.inspector.minimumThickness = 230;
    self.inspector.maximumThickness = 320;
    self.inspector.canCollapse = YES;
    [self.split addSplitViewItem:self.inspector];
    self.inspector.collapsed = YES;

    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1160,740)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window = w;
    w.releasedWhenClosed = NO;
    w.delegate = self;
    w.contentViewController = self.split;
    [w setContentSize:NSMakeSize(1160,740)];
    w.contentMinSize = NSMakeSize(680,440);
    w.title = slot[3];
    w.subtitle = slot[0];
    w.toolbarStyle = NSWindowToolbarStyleUnifiedCompact;
    NSToolbar *bar = [[NSToolbar alloc] initWithIdentifier:@"Oxi"];
    bar.delegate = self;
    bar.displayMode = NSToolbarDisplayModeIconOnly;
    w.toolbar = bar;
    [tree reloadData];
    [tree expandItem:nil expandChildren:YES];
    [tree selectRowIndexes:[NSIndexSet indexSetWithIndex:2] byExtendingSelection:NO];
    [w center];
    [w makeKeyAndOrderFront:nil];
    [w makeFirstResponder:tree];
    [NSApp activateIgnoringOtherApps:YES];
}
@end

uint64_t oxi_next(void) {
    if (![NSThread isMainThread]) return UINT64_MAX;
    static LookoutHost *host;
    @autoreleasepool {
        if (!host) {
            for (int i=0;i<20;i++) if (!slot[i]) return UINT64_MAX;
            host = [LookoutHost new];
            [host open];
        } else {
            NSInteger i = host.event;
            if (i < 5 || i > 17 || !(i & 1) || !slot[20]) return UINT64_MAX;
            host.heading.stringValue = slot[i];
            host.detail.stringValue = slot[i+1];
            host.status.stringValue = slot[20];
            host.inspector.collapsed = NO;
        }
        host.event = 0;
        [NSApp run];
        return host.event;
    }
}
