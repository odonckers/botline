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

static BOOL presentQAFrame(NSDictionary *frame) {
    if (![frame isKindOfClass:NSDictionary.class]) return NO;
    NSString *server = field(frame[@"display"],@"server");
    if (server.length && ![server isEqual:@"Oxi QA demo"]) return NO;
    NSData *json = [NSJSONSerialization dataWithJSONObject:frame options:0 error:NULL];
    NSString *text = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    return oxi_mac_receive(text.UTF8String) == 1;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 4) return 64;
        NSData *data = [NSFileHandle.fileHandleWithStandardInput readDataToEndOfFile];
        NSArray *frames = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        if (![frames isKindOfClass:NSArray.class] || !frames.count) return 1;
        // Capture startup before exercising the picker with the two failures and retry.
        NSArray *startup = option(@"empty") ? @[frames.firstObject] : frames;
        for (NSDictionary *frame in startup) if (!presentQAFrame(frame)) return 1;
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
        if (option(@"empty")) {
            if (!liveWindow.center.hidden || liveWindow.welcome.hidden ||
                !liveWindow.inspector.collapsed || liveWindow.chooseMachine.hiddenOrHasHiddenAncestor ||
                !liveWindow.chooseMachine.enabled || liveWindow.chooseMachine.action != @selector(chooseDestination:)) return 12;
        } else {
            if (liveWindow.center.hidden || !liveWindow.welcome.hidden) return 13;
            NSMutableArray *visible = [NSMutableArray new];
            collectVisible(liveWindow.transcript.documentView,visible);
            NSCountedSet *counts = [[NSCountedSet alloc] initWithArray:visible];
            if ([counts countForObject:@"Read file  ·  note.txt"] != 1 ||
                [counts countForObject:@"Assistant"] != 1 ||
                [counts countForObject:@"I have a simulated two-file patch to review."] != 1 ||
                [counts countForObject:@"Technical evidence"] != 1 ||
                [counts countForObject:@"Not provided — requester, resolved path, file recipient"] != 1 ||
                [counts countForObject:@"Your decision goes to Oxi QA demo for this request only. Execution is not confirmed."] != 1 ||
                [counts countForObject:option(@"review") ? @"Confirm rejection" : @"Review rejection"] != 1 ||
                [counts countForObject:@"Review approval"] != (option(@"review") ? 0 : 1)) return 3;
            for (NSString *s in visible)
                for (NSString *bad in @[@"uid:",@"demo.sock",@"00000000-", @"{\"kind\"", @"user_message",@"text  ·  completed",
                    @"Assistant_Message",@"assistant_message",@"file_read",@"allow_once",@"reject_once",
                    @"\"description\"", @"\"id\"", @"\"label\""])
                    if ([s containsString:bad]) return 4;
        }

        if (option(@"request")) {
            // Extra facts must be explicit. This isolated display probe has no matching actions.
            NSDictionary *facts = @{@"action":@"file_read",@"requester":@"Rowan",
                @"resolved_path":@"/demo/note.txt",@"recipient":@"QA agent",@"internal":@"hidden-marker"};
            NSDictionary *pending = @{@"summary":@"note.txt",@"details":riskText(facts)};
            NSMutableArray *visible = [NSMutableArray new];
            collectVisible(requestCard(liveWindow,pending),visible);
            NSString *text = [visible componentsJoinedByString:@" "];
            if (![text containsString:@"Requested by  ·  Rowan"] || ![text containsString:@"Resolved path  ·  /demo/note.txt"] ||
                ![text containsString:@"File contents go to  ·  QA agent"] || [text containsString:@"hidden-marker"] ||
                [text containsString:@"Review approval"]) return 14;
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
        if (option(@"empty")) {
            [liveWindow.chooseMachine performClick:nil];
            if (liveWindow.inspector.collapsed || liveWindow.machine.hidden || outgoing) return 15;
            if (frames.count != 4) return 16;
            for (NSUInteger i = 1; i < frames.count; i++) {
                NSString *path = field(frames[i],@"route");
                liveWindow.machine.stringValue = path;
                [liveWindow.connect performClick:nil];
                uint8_t buffer[65536];
                uint64_t length = oxi_mac_take(buffer,sizeof buffer);
                if (!length || length >= sizeof buffer) return 17;
                NSData *event = [NSData dataWithBytes:buffer length:length];
                NSDictionary *intent = [NSJSONSerialization JSONObjectWithData:event options:0 error:NULL];
                if (![intent[@"type"] isEqual:@"browse"] || ![intent[@"path"] isEqual:path] ||
                    ![contextFor(intent) isEqual:contextFor(sessionView)]) return 17;
                if (!presentQAFrame(frames[i])) return 18;
                if (i == 3) break;
                [liveWindow.window.contentView layoutSubtreeIfNeeded];
                if (liveWindow.inspector.collapsed || liveWindow.machine.hiddenOrHasHiddenAncestor ||
                    liveWindow.connect.hiddenOrHasHiddenAncestor || !liveWindow.connect.enabled ||
                    ![liveWindow.machine.stringValue isEqual:path] || liveWindow.status.hiddenOrHasHiddenAncestor ||
                    ![liveWindow.status.stringValue containsString:@"Cannot verify local socket"] ||
                    ![liveWindow.status.stringValue containsString:@"Browse again"] ||
                    liveWindow.connectionError.hiddenOrHasHiddenAncestor || outgoing) return 19;
            }
            if (!liveWindow.connectionError.hidden || !liveWindow.inspector.collapsed || outgoing) return 20;
        }
        return 0;
    }
}
