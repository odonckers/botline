// Standalone test executable. #13 packages host.m and headers only.
#define OXI_QA_CAPTURE 1
#import "host.m"

static void collectVisible(NSView *view, NSMutableArray *strings) {
    if (view.hidden) return;
    if ([view isKindOfClass:NSTextField.class]) [strings addObject:((NSTextField *)view).stringValue];
    if ([view isKindOfClass:OxiIntentButton.class]) [strings addObject:((OxiIntentButton *)view).title];
    for (NSView *child in view.subviews) collectVisible(child,strings);
}

static CGFloat traceWidths(const char *phase) {
    OxiSplitView *split = (OxiSplitView *)liveWindow.split.splitView;
    [liveWindow.window.contentView layoutSubtreeIfNeeded];
    CGFloat width = NSWidth(split.bounds), panel = NSWidth(liveWindow.panel.view.bounds);
    fprintf(stderr,"%s %s %s window=%.1f split=%.1f target=%.1f closed=%d preference=%d",
        option(@"split") ? "Machines" : "closed",option(@"--dark") ? "dark" : "light",phase,
        NSWidth(liveWindow.window.frame),width,width*0.4,liveWindow.inspector.collapsed,
        split.openingWidth.active);
    for (NSView *pane in split.arrangedSubviews)
        fprintf(stderr," [x=%.1f w=%.1f hidden=%d]",NSMinX(pane.frame),NSWidth(pane.frame),pane.hidden);
    fprintf(stderr," container=%.1f panel=%.1f\n",NSWidth(liveWindow.inspector.viewController.view.bounds),panel);
    return panel;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 4) return 64;
        NSData *data = [NSFileHandle.fileHandleWithStandardInput readDataToEndOfFile];
        NSArray *frames = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![frames isKindOfClass:NSArray.class] || !frames.count) return 1;
        for (NSDictionary *frame in frames) {
            if (![frame isKindOfClass:NSDictionary.class]) return 1;
            NSString *server = field(frame[@"display"],@"server");
            if (server.length && ![server isEqual:@"Oxi QA demo"]) return 1;
            NSData *json = [NSJSONSerialization dataWithJSONObject:frame options:0 error:NULL];
            NSString *text = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
            if (!oxi_mac_receive(text.UTF8String)) return 1;
        }
        BOOL diff = option(@"changes") || option(@"split");
        NSWindow *window = liveWindow.window;
        NSSize initial = window.frame.size;
        __block CGFloat minWidth = initial.width, maxWidth = initial.width;
        __block CGFloat heightDrift = 0;
        void (^measure)(void) = ^{
            NSSize size = window.frame.size;
            minWidth = MIN(minWidth,size.width);
            maxWidth = MAX(maxWidth,size.width);
            heightDrift = MAX(heightDrift,fabs(size.height-initial.height));
        };
        id observer = nil;
        if (diff) {
            observer = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResizeNotification
                object:window queue:nil usingBlock:^(NSNotification *note) { measure(); }];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.20]];
            traceWidths("initial");
            measure();
        }
        if (option(@"split")) {
            [liveWindow inspect:13];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
        }
        if (diff) {
            traceWidths("before");
            measure();
            [liveWindow showChanges:nil];
            traceWidths("opened");
            measure();
        }
        if (option(@"split")) {
            liveWindow.panel.mode.selectedSegment = 1;
            [liveWindow.panel update:liveWindow.panel.mode];
        }
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        fprintf(stderr,"App active %d, key window %d, Lookout visible %d\n",
            [NSApp isActive],[liveWindow.window isKeyWindow],liveWindow.navigator.rail && !liveWindow.navigator.rail.hidden);
        if (diff) {
            CGFloat fraction = traceWidths("settled")/NSWidth(liveWindow.split.splitView.bounds);
            measure();
            fprintf(stderr,"Changes width %.1f%%, window %.1f range %.1f..%.1f height drift %.1f, center minimum %.1f, transcript %.1f, composer %.1f\n",
                fraction*100,initial.width,minWidth,maxWidth,heightDrift,liveWindow.split.splitViewItems[1].minimumThickness,
                NSWidth(((NSView *)liveWindow.transcript.documentView).subviews.firstObject.bounds),
                NSWidth(liveWindow.input.subviews.firstObject.bounds));
            if (NSWidth(liveWindow.split.splitView.bounds) >= 1300 && fabs(fraction-0.4)>0.04) return 2;
            if (minWidth < initial.width-1 || maxWidth > initial.width+1 || heightDrift > 1) return 7;
            if (fabs(NSWidth(liveWindow.split.splitView.bounds)-initial.width) > 1) return 8;
        }
        if (!option(@"empty")) {
            NSMutableArray *visible = [NSMutableArray new];
            collectVisible(liveWindow.transcript.documentView,visible);
            NSCountedSet *counts = [[NSCountedSet alloc] initWithArray:visible];
            if ([counts countForObject:@"Read file  ·  note.txt"] != 1 ||
                [counts countForObject:@"Assistant"] != 1 ||
                [counts countForObject:@"I have a simulated two-file patch to review."] != 1 ||
                [counts countForObject:@"Technical evidence"] != 1 ||
                [counts countForObject:option(@"review") ? @"Confirm Reject once" : @"Review Reject once"] != 1 ||
                [counts countForObject:@"Review Allow once"] != (option(@"review") ? 0 : 1)) return 3;
            for (NSString *s in visible)
                for (NSString *bad in @[@"uid:",@"demo.sock",@"00000000-", @"{\"kind\"", @"user_message",@"text  ·  completed",
                    @"Assistant_Message",@"assistant_message",@"file_read",@"allow_once",@"reject_once",
                    @"\"description\"", @"\"id\"", @"\"label\""])
                    if ([s containsString:bad]) return 4;
        }

        for (NSString *choice in @[@"Reject",@"Allow once"]) {
            NSDictionary *answer = @{@"resolution":@"answered",@"label":choice,@"answer":@"choose"};
            if (![decisionText(answer) isEqual:[@"Decision recorded · " stringByAppendingString:choice]]) return 9;
        }
        if (option(@"split") && (liveWindow.panel.wrap.state != NSControlStateValueOn ||
            liveWindow.panel.scroll.hasHorizontalScroller)) return 10;
        NSSplitView *split = liveWindow.split.splitView;
        if (diff && NSWidth(split.bounds) >= 1300) {
            CGFloat desired = NSWidth(liveWindow.panel.view.bounds) - 64;
            [split setPosition:NSWidth(split.bounds)-desired-split.dividerThickness ofDividerAtIndex:1];
            traceWidths("moved");
            [liveWindow showChanges:nil];
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
            if (fabs(traceWidths("refreshed")-desired) > 3) return 6;
            measure();
            if (minWidth < initial.width-1 || maxWidth > initial.width+1 || heightDrift > 1) return 7;
            // Restore the opening composition only after testing divider retention.
            [split setPosition:NSWidth(split.bounds)-desired-64-split.dividerThickness ofDividerAtIndex:1];
            [window.contentView layoutSubtreeIfNeeded];
        }
        if (observer) [NSNotificationCenter.defaultCenter removeObserver:observer];
        // Only order the window for the existing visible-window export guard.
        [window orderBack:nil];
        if (!exportWindow(window,NSProcessInfo.processInfo.arguments.lastObject)) return 5;
        if (option(@"split")) {
            liveWindow.panel.wrap.state = NSControlStateValueOff;
            [liveWindow.panel update:liveWindow.panel.wrap];
            if (!liveWindow.panel.scroll.hasHorizontalScroller) return 11;
        }
        return 0;
    }
}
