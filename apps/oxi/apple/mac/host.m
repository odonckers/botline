#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
@interface FlippedDocument : NSView
@end
@implementation FlippedDocument
- (BOOL)isFlipped { return YES; }
@end

// Synchronous UTF-8 copy. No retained Blood pointers, callbacks or transport.
#import "rows.h"
#import "scene.h"
#import "snapshot.h"
static NSString *slot[35];
#import "display.h"
#import "live-controls.h"
uint64_t oxi_put(uint64_t index, const uint8_t *bytes, uint64_t length) {
    if (![NSThread isMainThread] || index >= 35 || (!bytes && length)) return 0;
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
    NSStackView *stack = [NSStackView new];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 12;
    stack.edgeInsets = NSEdgeInsetsMake(inset,inset,inset,inset);
    stack.detachesHiddenViews = NO;
    for (NSView *v in views) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [stack addArrangedSubview:v];
    }
    for (NSView *v in views) {
        if ([v isDescendantOf:stack] && ![v isKindOfClass:NSButton.class])
            [v.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-2*inset].active = YES;
    }
    return stack;
}

#import "controls.h"
#import "navigator.h"
#import "changes.h"
#import "requests.h"

static NSViewController *controller(NSView *v) {
    NSViewController *vc = [NSViewController new];
    vc.view = v;
    return vc;
}

// Keep the opening preference through deferred AppKit layout. Hand the
// divider back to AppKit before tracking or moving it programmatically.
@interface OxiSplitView : NSSplitView
@property(strong) NSLayoutConstraint *openingWidth;
@end
@implementation OxiSplitView
- (void)releaseOpeningWidth {
    self.openingWidth.active = NO;
    self.openingWidth = nil;
}
- (void)mouseDown:(NSEvent *)event {
    NSView *right = self.arrangedSubviews.lastObject;
    CGFloat x = [self convertPoint:event.locationInWindow fromView:nil].x;
    if (right && fabs(x - NSMinX(right.frame)) <= 16) [self releaseOpeningWidth];
    [super mouseDown:event];
}
- (void)setPosition:(CGFloat)position ofDividerAtIndex:(NSInteger)index {
    if (index == 1) [self releaseOpeningWidth];
    [super setPosition:position ofDividerAtIndex:index];
}
@end

@interface LookoutHost : NSObject <OxiNavigationOwner, NSToolbarDelegate, NSWindowDelegate, NSTextViewDelegate>
@property(strong) NSWindow *window;
@property(strong) NSSplitViewController *split;
@property(strong) NSSplitViewItem *inspector;
@property(strong) OxiPatchPanel *panel;
@property BOOL sizedChanges;
@property(strong) NSView *info;
- (void)showChanges:(id)sender;
@property(strong) NSTextField *heading, *detail, *status, *taskTitle, *identity, *trust;
@property(strong) OxiNavigator *navigator;
@property NSInteger event;
@property(strong) NSTextField *machine;
@property(strong) NSResponder *previous;
@property(strong) NSTextView *draft;
@property(strong) NSButton *send;
@property(strong) NSScrollView *transcript;
@property(strong) NSView *input, *destination, *welcome;
@property(strong) NSButton *chooseMachine, *railBrowse;
@property(strong) NSTextField *connectionError;
- (void)updateWelcome;
@property NSInteger inspectorTag;
@property(strong) NSButton *connect;
@property(strong) NSStackView *center;
- (void)emit:(OxiIntentButton *)button;
@end

@implementation LookoutHost
- (void)wake:(NSInteger)tag {
    if (sessionView) {
        if (!tag) { closed = YES; return; }
        [self inspect:tag];
        return;
    }
    self.event = tag;
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint
        modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}
- (BOOL)diffExample {
    return !receivedDisplay && option(@"--changes") && self.navigator.demo == self.navigator.items.firstObject;
}
- (NSDictionary *)patch {
    if ([self diffExample])
        return [NSJSONSerialization JSONObjectWithData:[slot[30] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    id value = displayV1[@"changes"];
    return [displayV1[@"verified"] boolValue] && [displayV1[@"live"] boolValue] && [value isKindOfClass:NSDictionary.class] ? value : nil;
}
- (void)showChanges:(id)sender {
    if (!self.inspector.collapsed && self.inspectorTag==30 && sender && [sender isKindOfClass:NSToolbarItem.class]) {
        self.inspector.collapsed = YES;
        return;
    }
    self.inspectorTag = 30;
    NSDictionary *patch = [sender isKindOfClass:OxiIntentButton.class] ? nil : [self patch];
    if (![self.panel.patch isEqual:patch]) [self.panel.folded removeAllIndexes];
    self.panel.patch = patch;
    if (patchFiles(patch).count) self.panel.requestScope = nil;
    NSMutableArray *outputs = [NSMutableArray new], *tasks = [NSMutableArray new];
    if (receivedDisplay && [displayV1[@"verified"] boolValue] && [displayV1[@"live"] boolValue]) {
        for (NSDictionary *item in displayV1[@"items"]) {
            NSString *kind = field(item,@"kind");
            if ([kind isEqual:@"tool"] || [kind isEqual:@"command"]) [outputs addObject:field(item,@"text")];
        }
        for (NSDictionary *task in displayV1[@"tasks"]) [tasks addObject:joined(@[field(task,@"title"),field(task,@"phase"),field(task,@"doing")])];
    } else if (!receivedDisplay && ![self diffExample]) {
        for (NSDictionary *task in self.navigator.demo[@"tasks"]) [tasks addObject:joined(@[field(task,@"title"),field(task,@"status")])];
        if (self.navigator.demo == self.navigator.items.firstObject)
            for (PreviewRow *row in ordered) if (row.kind==5) [outputs addObject:row.text];
    }
    self.panel.outputs = outputs;
    self.panel.tasks = tasks;
    if (sender) self.panel.tabs.selectedSegment = 0;
    [self.panel refresh];
    self.info.hidden = YES;
    self.panel.view.hidden = NO;
    if (NSWidth(self.window.frame)<1080) { NSSplitViewItem *leading = self.split.splitViewItems.firstObject; leading.collapsed = YES; }
    self.inspector.collapsed = NO;
    if (!self.sizedChanges) {
        OxiSplitView *split = (OxiSplitView *)self.split.splitView;
        [self.window.contentView layoutSubtreeIfNeeded];
        NSView *pane = self.inspector.viewController.view;
        if (![pane isDescendantOf:split]) return;
        self.sizedChanges = YES;
        // Follow the actual split through window placement and first layout.
        // A sampled constant goes stale when a window manager tiles the window.
        split.openingWidth = [pane.widthAnchor constraintEqualToAnchor:split.widthAnchor multiplier:0.40];
        // Keep all pane preferences below the window's stay-put priority.
        // Otherwise AppKit can satisfy both a held pane width and the ratio
        // by resizing the entire window instead of reflowing the conversation.
        split.openingWidth.priority = NSLayoutPriorityWindowSizeStayPut - 10;
        split.openingWidth.active = YES;
        [split layoutSubtreeIfNeeded];
    }
}
- (void)revealFile:(NSButton *)sender {
    if (sender.window != self.window || sender.tag < 0 || sender.tag >= patchFiles([self patch]).count) return;
    [self.panel.folded removeIndex:sender.tag];
    [self showChanges:sender];
    [self.window.contentView layoutSubtreeIfNeeded];
    NSView *doc = self.panel.scroll.documentView;
    NSView *head = self.panel.fileHeaders[sender.tag];
    [doc scrollPoint:NSMakePoint(0,NSMinY([doc convertRect:head.bounds fromView:head]))];
    NSAccessibilityPostNotification(head,NSAccessibilityLayoutChangedNotification);
}
- (void)inspect:(NSInteger)i {
    if (i == 30) { [self showChanges:nil]; return; }
    self.panel.view.hidden = YES;
    self.info.hidden = NO;
    self.inspectorTag = i;
    self.heading.stringValue = slot[i];
    self.detail.stringValue = slot[i+1];
    for (PreviewRow *r in ordered) {
        if ((i == 9 && r.kind == 7) || (i == 11 && r.kind == 8)) self.detail.stringValue = r.text;
    }
    if (!receivedDisplay && self.navigator.demo != self.navigator.items.firstObject && i == 9)
        self.detail.stringValue = field(self.navigator.demo,@"status");
    if ([self diffExample] && i == 9) self.detail.stringValue = field(self.navigator.demo,@"status");
    self.status.stringValue = slot[20] ?: @"";
    self.machine.hidden = i != 13;
    self.connect.hidden = !sessionView || i != 13;
    self.inspector.collapsed = NO;
    if (i == 13) {
        [self.window makeFirstResponder:self.machine];
        if (self.status.stringValue.length)
            NSAccessibilityPostNotification(self.status,NSAccessibilityValueChangedNotification);
    }
    NSAccessibilityPostNotification(self.heading,NSAccessibilityValueChangedNotification);
}
- (void)emit:(OxiIntentButton *)button {
    if ([button.verb isEqual:@"output"]) {
        if (button.source != sessionView || !writing() ||
            !queueEvent(button.source,@"output",button.extras)) return;
        self.panel.requestScope = contextFor(button.source);
        [self showChanges:button];
        return;
    }
    if (queueEvent(button.source,button.verb,button.extras)) button.enabled = NO;
}
- (void)disconnect:(id)sender { queueEvent(sessionView,@"disconnect",@{}); }
- (void)reconnect:(id)sender { queueEvent(sessionView,@"reconnect",@{}); }
- (void)browse:(id)sender {
    queueEvent(sessionView,@"browse",@{@"path":self.machine.stringValue});
}
- (void)sendText:(id)sender {
    if (writing() && self.draft.string.length && [self.draft.string isEqual:acceptedDraft] && !self.draft.hasMarkedText &&
        queueEvent(sessionView,@"send",@{@"text":self.draft.string})) self.send.enabled = NO;
}
- (void)textDidChange:(NSNotification *)note {
    if (note.object != self.draft || !writing() || self.draft.hasMarkedText) return;
    self.send.enabled = NO;
    queueEvent(sessionView,@"draft",@{@"text":self.draft.string});
}
- (void)windowWillClose:(NSNotification *)note { [self wake:0]; }
- (void)closeInspector:(id)sender {
    if (sessionView && [sessionView[@"review"] length]) {
        queueEvent(sessionView,@"back",@{@"request":sessionView[@"request"],@"option":sessionView[@"option"],@"review":sessionView[@"review"]});
        return;
    }
    self.inspector.collapsed = YES;
    [self.window makeFirstResponder:self.previous ?: self.navigator.machine];
    self.previous = nil;
}
- (void)intent:(id)sender {
    if (!self.inspector.collapsed && [self.heading.stringValue isEqualToString:slot[[sender tag]]]) {
        [self closeInspector:nil];
        return;
    }
    if (self.inspector.collapsed) self.previous = self.window.firstResponder == self.draft ? self.draft : self.navigator.machine;
    [self wake:[sender tag]];
}
- (void)chooseDestination:(id)sender {
    self.previous = self.chooseMachine;
    [self inspect:13];
}
- (void)updateWelcome {
    if (!sessionView) return;
    BOOL landing = ![sessionView[@"online"] boolValue] && ![displayV1[@"exists"] boolValue] &&
        ![displayV1[@"items"] count] && ![displayV1[@"streaming"] count] &&
        ![displayV1[@"pending"] count] && ![displayV1[@"resolved"] count] &&
        ![displayV1[@"unknown"] length] && ![displayV1[@"inflight"] length];
    self.center.hidden = landing;
    self.welcome.hidden = !landing;
    self.navigator.landing = landing;
    self.railBrowse.hidden = landing;
    self.connectionError.stringValue = slot[20] ?: @"";
    self.connectionError.hidden = !self.connectionError.stringValue.length;
    [self.navigator scheduleRail];
}
- (void)focusDraft:(id)sender {
    if (self.center.hidden) return;
    if (self.draft.window) [self.window makeFirstResponder:self.draft];
}
- (void)toggle:(id)sender { [self.split toggleSidebar:sender]; }
- (void)showExample:(NSDictionary *)record {
    if (receivedDisplay) return;
    self.taskTitle.stringValue = field(record,@"title");
    NSScrollView *old = self.transcript;
    self.transcript = [self conversation];
    [self.center removeArrangedSubview:old];
    [old removeFromSuperview];
    [self.center insertArrangedSubview:self.transcript atIndex:0];
    [self.transcript.widthAnchor constraintEqualToAnchor:self.center.widthAnchor constant:-24].active = YES;
    self.draft.string = @"";
    self.inspector.collapsed = YES;
}
- (NSButton *)button:(NSInteger)i {
    NSButton *b = [NSButton buttonWithTitle:slot[i] target:self action:@selector(intent:)];
    b.tag = i == 7 ? 5 : i;
    return b;
}
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)bar {
    return @[@"sidebar",@"compose",NSToolbarSidebarTrackingSeparatorItemIdentifier,@"destination",NSToolbarFlexibleSpaceItemIdentifier,@"9",@"15",@"changes"];
}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)bar {
    return [self toolbarDefaultItemIdentifiers:bar];
}
- (NSToolbarItem *)toolbar:(NSToolbar *)bar itemForItemIdentifier:(NSString *)key willBeInsertedIntoToolbar:(BOOL)flag {
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:key];
    if ([key isEqual:@"destination"]) {
        item.label = @"Conversation and destination";
        // Informational toolbar content has no target/action to validate.
        item.autovalidates = NO;
        item.enabled = YES;
        item.view = self.destination;
        item.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
        return item;
    }
    if ([key isEqual:@"compose"]) {
        item.label = @"New Thread";
        item.image = [NSImage imageWithSystemSymbolName:@"square.and.pencil" accessibilityDescription:item.label];
        item.toolTip = @"New Thread is unavailable on this connection";
        item.autovalidates = NO;
        item.enabled = NO;
        return item;
    }
    if ([key isEqual:@"changes"]) {
        item.label = @"Changes and outputs";
        item.toolTip = @"Changes (⇧⌘D)";
        item.image = [NSImage imageWithSystemSymbolName:@"sidebar.right" accessibilityDescription:item.label];
        item.target = self;
        item.action = @selector(showChanges:);
        return item;
    }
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
    NSMenuItem *diff = [view addItemWithTitle:@"Changes" action:@selector(showChanges:) keyEquivalent:@"d"];
    diff.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    diff.target = self;
    NSMenuItem *pin = [view addItemWithTitle:@"Pin or Unpin Conversation" action:@selector(pin:) keyEquivalent:@"p"];
    pin.target = self.navigator;
    pin.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    NSMenuItem *machines = [view addItemWithTitle:@"Switch Machine…" action:@selector(intent:) keyEquivalent:@"k"];
    machines.tag = 13;
    machines.target = self;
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
    NSMenuItem *focus = [view addItemWithTitle:@"Focus Composer" action:@selector(focusDraft:) keyEquivalent:@"l"];
    focus.target = self;
    NSMenuItem *close = [view addItemWithTitle:@"Close Inspector" action:@selector(closeInspector:) keyEquivalent:@"\033"];
    close.keyEquivalentModifierMask = 0;
    close.target = self;
    [view addItemWithTitle:@"Close Window" action:@selector(performClose:) keyEquivalent:@"w"];
    if (sessionView) {
        NSMenuItem *send = [view addItemWithTitle:@"Send" action:@selector(sendText:) keyEquivalent:@"\r"];
        send.target = self;
    }
    NSApp.mainMenu = bar;
}
- (void)saveSnapshot {
    NSArray *args = NSProcessInfo.processInfo.arguments;
    NSUInteger i = [args indexOfObject:@"--snapshot-dir"];
    BOOL ok = i != NSNotFound && i+1 < args.count && exportWindow(self.window,args[i+1]);
    if (!ok) fprintf(stderr,"Could not export the Oxi window.\n");
    [self wake:ok ? 0 : -1];
}
- (void)reportWindow {
    [self.window displayIfNeeded];
    printf("%ld\n",(long)self.window.windowNumber);
    fflush(stdout);
}
- (NSScrollView *)conversation {
    NSMutableArray *stream = [NSMutableArray new];
    BOOL tools = NO;
    BOOL alternate = !receivedDisplay && self.navigator.demo != self.navigator.items.firstObject;
    if (alternate) {
        [stream addObject:label(field(self.navigator.demo,@"title"),NSFontTextStyleHeadline)];
        [stream addObject:bubble(field(self.navigator.demo,@"preview"),NO)];
    }
    if ([self diffExample]) {
        [stream addObject:bubble([slot[31] substringFromIndex:4],YES)];
        [stream addObject:space(8)];
        [stream addObject:[NSStackView stackViewWithViews:@[markView(26),label(@"Rowan",NSFontTextStyleHeadline),[NSView new]]]];
        [stream addObject:bubble([slot[32] substringFromIndex:6],NO)];
        [stream addObject:bubble([slot[33] substringFromIndex:6],NO)];
    }
    BOOL assistant = NO;
    for (PreviewRow *r in ordered) {
        if (alternate || [self diffExample]) break;
        if ([r.messageKind isEqual:@"decision"]) {
            [stream addObject:toolRow(r.text,@"checkmark.bubble",NSColor.secondaryLabelColor,riskText(r.payload))];
            assistant = NO;
            continue;
        }
        if (r.kind == 4) {
            NSRange split = [r.text rangeOfString:@"\n"];
            BOOL user = receivedDisplay ? [r.messageKind isEqual:@"user_message"] : r == byID[@8];
            if (stream.count) [stream addObject:space(4)];
            BOOL continued = assistant && [r.messageKind isEqual:@"text"] && [r.text hasPrefix:@"Assistant\n"];
            assistant = [r.messageKind isEqual:@"text"];
            if (split.location != NSNotFound && !user && !continued) {
                NSString *name = [r.text substringToIndex:split.location];
                if (receivedDisplay && [name isEqual:@"text"]) name = @"Assistant";
                NSTextField *speaker = label(name,NSFontTextStyleHeadline);
                speaker.font = [NSFont systemFontOfSize:MAX(14,speaker.font.pointSize) weight:NSFontWeightSemibold];
                NSView *avatar = receivedDisplay ? symbolView(@"text.bubble",nil,28,NSColor.secondaryLabelColor) : markView(28);
                NSStackView *byline = [NSStackView stackViewWithViews:@[avatar,speaker,[NSView new]]];
                byline.spacing = 12;
                [stream addObject:byline];
            }
            if (user && [r.text hasPrefix:@"You  ·  "])
                [stream addObject:label([r.text substringToIndex:split.location],NSFontTextStyleCallout)];
            [stream addObject:bubble(split.location == NSNotFound ? r.text :
                [r.text substringFromIndex:NSMaxRange(split)],user)];
        }
        if (r.kind == 5) {
            if (!tools) {
                [stream addObject:space(3)];
                NSStackView *caption = [NSStackView stackViewWithViews:@[label(slot[4],NSFontTextStyleSubheadline),[NSView new]]];
                if (!receivedDisplay) {
                    NSProgressIndicator *meter = [NSProgressIndicator new];
                    meter.indeterminate = NO;
                    meter.maxValue = 3;
                    meter.doubleValue = 1;
                    meter.controlSize = NSControlSizeSmall;
                    [meter.widthAnchor constraintEqualToConstant:80].active = YES;
                    [meter setAccessibilityLabel:slot[3]];
                    [caption insertArrangedSubview:meter atIndex:0];
                }
                [stream addObject:insetRow(caption)];
                tools = YES;
            }
            NSString *symbol = @"wrench";
            NSColor *color = NSColor.secondaryLabelColor;
            if (!receivedDisplay) {
                if (r == byID[@10]) { symbol = @"checkmark.circle"; color = NSColor.systemGreenColor; }
                if (r == byID[@11]) { symbol = @"waveform"; color = NSColor.systemRedColor; }
                if (r == byID[@12]) { symbol = @"pause.circle"; color = NSColor.systemOrangeColor; }
            }
            NSString *detail = nil;
            if (!receivedDisplay) {
                if (r == byID[@10]) detail = @"The release tag matches v1.0.0.";
                if (r == byID[@11]) detail = @"38 of 46 tests reported. The run has not finished.";
                if (r == byID[@12]) detail = joined(@[slot[27],slot[6],slot[28]]);
            } else if (sessionView || displayV1) {
                NSRange separator = [r.text rangeOfString:@"\n"];
                if (separator.location != NSNotFound) detail = [r.text substringFromIndex:NSMaxRange(separator)];
            }
            NSString *summary = receivedDisplay ? [r.text componentsSeparatedByString:@"\n"].firstObject : r.text;
            [stream addObject:toolRow(summary,symbol,color,detail)];
            if (r.outputID.length && inspectable(sessionView,r.outputID)) {
                NSButton *capture = eventButton(self,@"Inspect output",@"output",@{@"item":r.outputID});
                capture.toolTip = @"Request captured output from this session";
                [capture setAccessibilityLabel:[@"Inspect output for " stringByAppendingString:summary]];
                [stream addObject:insetRow([NSStackView stackViewWithViews:@[capture,[NSView new]]])];
            }
            NSBox *line = [NSBox new];
            line.boxType = NSBoxSeparator;
            [stream addObject:insetRow(line)];
        }
        if (r.kind == 6) {
            NSButton *deny = [self button:21], *allow = [self button:22];
            deny.enabled = allow.enabled = NO;
            NSStackView *actions = [NSStackView stackViewWithViews:@[[self button:7],[NSView new],deny,allow]];
            NSStackView *title = [NSStackView stackViewWithViews:@[
                symbolView(@"lock",r.text,20,NSColor.systemOrangeColor),label(slot[5],NSFontTextStyleHeadline),[NSView new]]];
            NSTextField *scope = label(slot[6],NSFontTextStyleBody);
            scope.font = [NSFont systemFontOfSize:MAX(14,scope.font.pointSize)];
            NSTextField *path = label(slot[27],NSFontTextStyleBody);
            path.lineBreakMode = NSLineBreakByCharWrapping;
            path.font = [NSFont monospacedSystemFontOfSize:MAX(13,path.font.pointSize) weight:NSFontWeightRegular];
            NSTextField *reason = label(slot[28],NSFontTextStyleCallout);
            reason.textColor = NSColor.secondaryLabelColor;
            NSStackView *request = column(@[title,path,scope,reason,actions],16);
            request.spacing = 9;
            request.wantsLayer = YES;
            request.layer.cornerRadius = 12;
            request.layer.borderWidth = 1;
            request.layer.borderColor = [NSColor colorWithWhite:0.5 alpha:0.24].CGColor;
            request.layer.backgroundColor = [NSColor colorWithWhite:0.5 alpha:0.09].CGColor;
            [stream addObject:insetRow(request)];
        }
    }
    for (NSDictionary *pending in displayV1[@"pending"])
        [stream addObject:requestCard(self,pending)];
    if (sessionView) {
        for (NSString *key in @[@"error",@"result"])
            if ([displayV1[key] length]) [stream addObject:label(displayV1[key],NSFontTextStyleBody)];
        if ([displayV1[@"unknown"] length])
            [stream addObject:label(@"Outcome unknown. Check the session before retrying.",NSFontTextStyleBody)];
        else if ([displayV1[@"inflight"] length])
            [stream addObject:label(@"Waiting for a response…",NSFontTextStyleBody)];
    }
    if (!stream.count && writing() && [displayV1[@"exists"] boolValue]) {
        NSTextField *prompt = label(@"What would you like to work on?",NSFontTextStyleTitle2);
        prompt.alignment = NSTextAlignmentCenter;
        [stream addObject:space(86)];
        [stream addObject:prompt];
    }
    NSInteger fileIndex = 0;
    for (NSDictionary *file in patchFiles([self patch])) {
        NSButton *open = [NSButton buttonWithTitle:@"Show diff" target:self action:@selector(revealFile:)];
        open.tag = fileIndex++;
        [open setAccessibilityLabel:[@"Show changes in " stringByAppendingString:file[@"path"]]];
        open.image = [NSImage imageWithSystemSymbolName:@"chevron.left.forwardslash.chevron.right" accessibilityDescription:nil];
        open.imagePosition = NSImageLeading;
        open.bezelStyle = NSBezelStyleRounded;
        NSString *count = [NSString stringWithFormat:@"+%@  −%@",file[@"added"],file[@"removed"]];
        NSTextField *path = label(file[@"path"],NSFontTextStyleCallout);
        path.lineBreakMode = NSLineBreakByCharWrapping;
        NSStackView *summary = [NSStackView stackViewWithViews:@[path,codeLabel(count),open]];
        summary.edgeInsets = NSEdgeInsetsMake(10,12,10,12);
        summary.wantsLayer = YES;
        summary.layer.backgroundColor = [NSColor colorWithWhite:0.5 alpha:0.11].CGColor;
        summary.layer.cornerRadius = 10;
        [stream addObject:insetRow(summary)];
    }
    NSStackView *thread = column(stream,20);
    thread.spacing = 9;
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
        [thread.centerXAnchor constraintEqualToAnchor:doc.centerXAnchor],
        [thread.widthAnchor constraintLessThanOrEqualToAnchor:doc.widthAnchor],
        [thread.widthAnchor constraintLessThanOrEqualToConstant:752],
        [thread.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [thread.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor]]];
    // 752 is a reading cap, never a minimum for the center split item.
    NSLayoutConstraint *fill = [thread.widthAnchor constraintEqualToAnchor:doc.widthAnchor];
    fill.priority = NSLayoutPriorityDefaultLow + 1;
    fill.active = YES;
    return scroll;
}
- (void)open {
    [NSApplication sharedApplication];
#ifdef OXI_QA_CAPTURE
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
#else
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
#endif
    self.navigator = [OxiNavigator new];
    self.navigator.owner = self;
    if (option(@"--empty") && !receivedDisplay) { slot[0] = @"Oxi"; slot[3] = @"No machine selected"; }
    if ([self diffExample]) slot[3] = field(self.navigator.demo,@"title");
    [self menus];
    BOOL empty = option(@"--empty") || (receivedDisplay && ordered.count <= 3 && ![displayV1[@"exists"] boolValue]);
    if (option(@"--dark")) NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    if (option(@"--light")) NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    self.split = [NSSplitViewController new];
    self.split.splitView = [OxiSplitView new];
    self.split.splitView.vertical = YES;
    self.split.splitView.dividerStyle = NSSplitViewDividerStyleThin;

    [self.navigator reload];
    NSStackView *hostChip = [NSStackView stackViewWithViews:@[self.navigator.machine]];
    NSScrollView *list = self.navigator.scroll;
    [list setAccessibilityLabel:@"Conversations"];
    NSButton *browse = [self button:13];
    self.railBrowse = browse;
    browse.title = slot[25];
    [browse setAccessibilityLabel:slot[25]];
    LookoutArt *rail = [[LookoutArt alloc] initWithFrame:NSMakeRect(0,0,208,122)];
    NSMutableArray *railViews = [NSMutableArray arrayWithObjects:hostChip,list,nil];
    if (rail && (sessionView || !empty)) {
        [railViews addObject:rail];
        self.navigator.rail = rail;
        self.navigator.aspect = [rail.heightAnchor constraintEqualToAnchor:rail.widthAnchor multiplier:61.0/104.0];
        rail.hidden = YES;
        rail.played = YES;
    }
    NSStackView *bottom = [NSStackView stackViewWithViews:@[markView(23),browse,[NSView new]]];
    [railViews addObject:bottom];
    NSStackView *side = column(railViews,12);
    self.navigator.sidebar = side;
    NSSplitViewItem *sidebar = [NSSplitViewItem sidebarWithViewController:controller(side)];
    sidebar.holdingPriority = NSLayoutPriorityWindowSizeStayPut - 70;
    sidebar.minimumThickness = 254;
    sidebar.maximumThickness = 410;
    sidebar.preferredThicknessFraction = 0.19;
    sidebar.canCollapse = YES;
    sidebar.collapseBehavior = NSSplitViewItemCollapseBehaviorPreferResizingSiblingsWithFixedSplitView;
    [self.split addSplitViewItem:sidebar];

    NSScrollView *scroll = [self conversation];
    self.transcript = scroll;
    NSView *doc = scroll.documentView;
    self.draft = [[OxiEditor alloc] initWithFrame:NSMakeRect(0,0,300,48)];
    self.draft.editable = !receivedDisplay || writing();
    self.draft.delegate = self;
    self.send = [NSButton buttonWithTitle:@"Send" target:nil action:NULL];
    self.send.enabled = NO;
    if (sessionView) { self.send.target = self; self.send.action = @selector(sendText:); }
    NSView *input = composer(self.draft,self.send,slot[8],self);
    self.taskTitle = label(slot[3],NSFontTextStyleHeadline);
    self.identity = label(slot[0],NSFontTextStyleBody);
    self.trust = label(slot[2],NSFontTextStyleSubheadline);
    self.identity.lineBreakMode = NSLineBreakByCharWrapping;
    self.trust.lineBreakMode = NSLineBreakByCharWrapping;
    self.trust.textColor = NSColor.secondaryLabelColor;
    for (NSTextField *f in @[self.taskTitle,self.identity,self.trust]) {
        f.maximumNumberOfLines = 1;
        f.lineBreakMode = NSLineBreakByTruncatingTail;
        f.selectable = NO;
    }
    self.identity.textColor = NSColor.labelColor;
    self.taskTitle.textColor = NSColor.labelColor;
    self.taskTitle.font = [NSFont systemFontOfSize:MAX(13,self.taskTitle.font.pointSize) weight:NSFontWeightSemibold];
    [self.trust setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *heading = [NSStackView stackViewWithViews:@[self.identity,
        symbolView(@"chevron.right",nil,9,NSColor.tertiaryLabelColor),self.taskTitle,self.trust]];
    heading.spacing = 8;
    [heading.widthAnchor constraintLessThanOrEqualToConstant:460].active = YES;
    self.destination = heading;
    NSStackView *center = column(@[scroll,input],12);
    self.input = input;
    self.center = center;
    if (empty && !sessionView) {
        LookoutArt *art = [[LookoutArt alloc] initWithFrame:NSMakeRect(0,0,416,244)];
        NSButton *discover = [self button:13];
        discover.title = slot[25];
        NSView *above = [NSView new], *below = [NSView new];
        NSTextField *title = label(slot[23],NSFontTextStyleTitle2);
        NSTextField *hint = label(slot[24],NSFontTextStyleBody);
        title.font = [NSFont systemFontOfSize:MAX(19,title.font.pointSize) weight:NSFontWeightSemibold];
        hint.textColor = NSColor.secondaryLabelColor;
        title.alignment = hint.alignment = NSTextAlignmentCenter;
        center = [NSStackView new];
        center.detachesHiddenViews = NO;
        center.orientation = NSUserInterfaceLayoutOrientationVertical;
        center.alignment = NSLayoutAttributeCenterX;
        center.spacing = 16;
        [center addArrangedSubview:above];
        if (art) [center addArrangedSubview:art];
        [center addArrangedSubview:title];
        [center addArrangedSubview:hint];
        [center addArrangedSubview:discover];
        [center addArrangedSubview:below];
        if ([above isDescendantOf:center] && [below isDescendantOf:center])
            [above.heightAnchor constraintEqualToAnchor:below.heightAnchor].active = YES;
        [art.widthAnchor constraintEqualToConstant:416].active = YES;
        [art.heightAnchor constraintEqualToConstant:244].active = YES;
    }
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
    if (sessionView) {
        LookoutArt *scene = [[LookoutArt alloc] initWithFrame:NSMakeRect(0,0,312,183)];
        self.chooseMachine = [NSButton buttonWithTitle:@"Choose Machine…" target:self action:@selector(chooseDestination:)];
        self.chooseMachine.controlSize = NSControlSizeLarge;
        self.chooseMachine.toolTip = @"Switch Machine (⌘K)";
        self.connectionError = label(@"",NSFontTextStyleCallout);
        self.connectionError.alignment = NSTextAlignmentCenter;
        NSStackView *welcome = [NSStackView new];
        welcome.orientation = NSUserInterfaceLayoutOrientationVertical;
        welcome.alignment = NSLayoutAttributeCenterX;
        welcome.spacing = 20;
        welcome.translatesAutoresizingMaskIntoConstraints = NO;
        [paper addSubview:welcome];
        if (scene) {
            [welcome addArrangedSubview:scene];
            [scene.widthAnchor constraintEqualToConstant:312].active = YES;
            [scene.heightAnchor constraintEqualToConstant:183].active = YES;
        }
        [welcome addArrangedSubview:self.chooseMachine];
        [welcome addArrangedSubview:self.connectionError];
        [NSLayoutConstraint activateConstraints:@[
            [welcome.centerXAnchor constraintEqualToAnchor:paper.centerXAnchor],
            [welcome.centerYAnchor constraintEqualToAnchor:paper.centerYAnchor],
            [welcome.widthAnchor constraintLessThanOrEqualToAnchor:paper.widthAnchor constant:-48]]];
        self.welcome = welcome;
        [self updateWelcome];
    }
    NSSplitViewItem *main = [NSSplitViewItem splitViewItemWithViewController:controller(paper)];
    main.minimumThickness = 410;
    main.holdingPriority = NSLayoutPriorityDefaultLow - 1;
    [self.split addSplitViewItem:main];

    self.heading = label(slot[9],NSFontTextStyleHeadline);
    self.detail = label(slot[10],NSFontTextStyleBody);
    self.status = label(@"",NSFontTextStyleCallout);
    self.machine = [NSTextField new];
    self.machine.placeholderString = slot[26];
    [self.machine setAccessibilityLabel:slot[26]];
    NSButton *close = [NSButton buttonWithTitle:@"Close Inspector" target:self action:@selector(closeInspector:)];
    self.connect = [NSButton buttonWithTitle:@"Browse" target:self action:@selector(browse:)];
    self.connect.enabled = sessionView != nil;

    NSMutableArray *infoItems = [NSMutableArray arrayWithObjects:self.heading,self.machine,self.connect,self.detail,self.status,nil];
    if (sessionView) {
        [infoItems addObject:[NSButton buttonWithTitle:@"Disconnect" target:self action:@selector(disconnect:)]];
        [infoItems addObject:[NSButton buttonWithTitle:@"Reconnect" target:self action:@selector(reconnect:)]];
    }
    [infoItems addObject:[NSView new]];
    [infoItems addObject:close];
    NSStackView *info = column(infoItems,16);
    self.connect.hidden = YES;
    self.machine.hidden = YES;
    [info setAccessibilityLabel:@"Activity and Memory inspector"];
    self.info = info;
    self.panel = [[OxiPatchPanel alloc] initWithOwner:self];
    NSVisualEffectView *panelContainer = [NSVisualEffectView new];
    panelContainer.material = NSVisualEffectMaterialContentBackground;
    panelContainer.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    for (NSView *child in @[info,self.panel.view]) {
        child.translatesAutoresizingMaskIntoConstraints = NO;
        [panelContainer addSubview:child];
        [NSLayoutConstraint activateConstraints:@[
            [child.topAnchor constraintEqualToAnchor:panelContainer.topAnchor],
            [child.bottomAnchor constraintEqualToAnchor:panelContainer.bottomAnchor],
            [child.leadingAnchor constraintEqualToAnchor:panelContainer.leadingAnchor],
            [child.trailingAnchor constraintEqualToAnchor:panelContainer.trailingAnchor]]];
    }
    self.panel.view.hidden = YES;
    self.inspector = [NSSplitViewItem splitViewItemWithViewController:controller(panelContainer)];
    // Opening Machines or Changes should reflow the center inside the current frame.
    self.inspector.collapseBehavior = NSSplitViewItemCollapseBehaviorPreferResizingSiblingsWithFixedSplitView;
    self.inspector.holdingPriority = NSLayoutPriorityWindowSizeStayPut - 40;
    self.inspector.minimumThickness = 380;
    self.inspector.maximumThickness = 960;
    self.inspector.preferredThicknessFraction = 0.40;
    self.inspector.canCollapse = YES;
    [self.split addSplitViewItem:self.inspector];
    self.inspector.collapsed = YES;

    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,1360,880)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window = w;
    w.releasedWhenClosed = NO;
    w.delegate = self;
    w.contentViewController = self.split;
    [w setContentSize:NSMakeSize(1360,880)];
    w.contentMinSize = NSMakeSize(680,440);
    NSRect visible = NSScreen.mainScreen.visibleFrame;
    [w setFrame:NSMakeRect(0,0,MIN(option(@"--compact") ? 920 : [self diffExample] ? 1640 : 1360,visible.size.width-48),MIN(option(@"--compact") ? 650 : 880,visible.size.height-48)) display:NO];
    w.title = @"Oxi";
    w.titleVisibility = NSWindowTitleHidden;
    w.toolbarStyle = NSWindowToolbarStyleUnifiedCompact;
    w.titlebarAppearsTransparent = YES;
    NSToolbar *bar = [[NSToolbar alloc] initWithIdentifier:@"Oxi"];
    bar.delegate = self;
    bar.displayMode = NSToolbarDisplayModeIconOnly;
    w.toolbar = bar;
    if (empty && !sessionView) sidebar.collapsed = YES;
    [w center];
#ifdef OXI_QA_CAPTURE
    // Keep the QA window out of window management during the width checks.
    [w.contentView layoutSubtreeIfNeeded];
#else
    [w makeKeyAndOrderFront:nil];
#endif
    [self.navigator scheduleRail];
    if (!empty && !receivedDisplay) {
        [doc layoutSubtreeIfNeeded];
        [doc scrollPoint:NSMakePoint(0,MAX(0,NSHeight(doc.bounds)-NSHeight(scroll.contentView.bounds)))];
    }
    if (!empty) [self.split.splitView setPosition:MAX(276,NSWidth(w.frame)*0.21) ofDividerAtIndex:0];
    if ([self diffExample]) {
        [self showChanges:nil];
    }
    if (!empty) [w makeFirstResponder:self.navigator.machine];
    if (sessionView && self.center.hidden) [w makeFirstResponder:self.chooseMachine];
#ifndef OXI_QA_CAPTURE
    [NSApp activateIgnoringOtherApps:YES];
#endif
    if (sessionView) return;
    if (option(@"--snapshot-dir")) {
        [self performSelector:@selector(saveSnapshot) withObject:nil afterDelay:0.8];
    } else if (option(@"--capture")) {
        [self performSelector:@selector(reportWindow) withObject:nil afterDelay:1.0];
    }
}
@end

uint64_t oxi_next(void) {
    if (![NSThread isMainThread]) return UINT64_MAX;
    static LookoutHost *host;
    @autoreleasepool {
        if (!host) {
            if (receivedDisplay) {
                if (!displayV1) return UINT64_MAX;
                mountDisplay();
            }
            for (int i=0;i<27;i++) if (i != 20 && !slot[i]) return UINT64_MAX;
            host = [LookoutHost new];
            [host open];
        } else {
            NSInteger i = host.event;
            if (i < 5 || i > 17 || !(i & 1) || !slot[20]) return UINT64_MAX;
            [host inspect:i];
        }
        host.event = 0;
        [NSApp run];
        return host.event;
    }
}

#import "mac-loop.h"
