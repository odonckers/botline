// Standalone test executable. #13 packages host.m and headers only.
#import "host.m"

static void collectVisible(NSView *view, NSMutableArray *strings) {
    if (view.hidden) return;
    if ([view isKindOfClass:NSTextField.class]) [strings addObject:((NSTextField *)view).stringValue];
    if ([view isKindOfClass:OxiIntentButton.class]) [strings addObject:((OxiIntentButton *)view).title];
    for (NSView *child in view.subviews) collectVisible(child,strings);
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
        if (option(@"split")) [liveWindow inspect:13];
        if (diff) {
            [liveWindow.window.contentView layoutSubtreeIfNeeded];
            [liveWindow showChanges:nil];
        }
        if (option(@"split")) {
            liveWindow.panel.mode.selectedSegment = 1;
            [liveWindow.panel update:liveWindow.panel.mode];
        }
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        fprintf(stderr,"App active %d, key window %d, Lookout visible %d\n",
            [NSApp isActive],[liveWindow.window isKeyWindow],liveWindow.navigator.rail && !liveWindow.navigator.rail.hidden);
        if (diff) {
            CGFloat fraction = NSWidth(liveWindow.panel.view.bounds)/NSWidth(liveWindow.split.splitView.bounds);
            fprintf(stderr,"Changes width %.1f%%\n",fraction*100);
            if (NSWidth(liveWindow.split.splitView.bounds) >= 1300 && fabs(fraction-0.4)>0.04) return 2;
        }
        if (!option(@"empty")) {
            NSMutableArray *visible = [NSMutableArray new];
            collectVisible(liveWindow.transcript.documentView,visible);
            NSCountedSet *counts = [[NSCountedSet alloc] initWithArray:visible];
            if ([counts countForObject:@"Technical evidence"] != 1 ||
                [counts countForObject:option(@"review") ? @"Confirm Deny" : @"Review Deny"] != 1 ||
                [counts countForObject:@"Review Allow once"] != (option(@"review") ? 0 : 1)) return 3;
            for (NSString *s in visible)
                for (NSString *bad in @[@"uid:",@"demo.sock",@"00000000-", @"{\"kind\"", @"user_message",@"text  ·  completed"])
                    if ([s containsString:bad]) return 4;
        }
        return exportWindow(liveWindow.window,NSProcessInfo.processInfo.arguments.lastObject) ? 0 : 5;
    }
}
