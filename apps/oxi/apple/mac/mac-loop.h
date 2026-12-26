#import "mac-host.h"

static LookoutHost *liveWindow;
static void prepareLive(void) {
    slot[7] = @"Details";
    slot[8] = writing() ? @"Message   ·   ⌘Return to send" : @"Read only";
    slot[9] = @"Activity";
    slot[11] = @"Memory";
    slot[13] = @"Machines";
    slot[15] = @"Commands";
    slot[16] = @"⌘L   Composer\n⌘.   Activity\n⌃⌘S   Sidebar";
    slot[17] = @"New tab";
    slot[18] = @"New tabs unavailable";
    slot[19] = @"Machines";
    // A failed inventory can have a status before there is any display error.
    // Rebuild the notice solely from this snapshot, never the last Browse click.
    NSString *error = field(displayV1,@"error");
    slot[20] = error;
    if ([sessionView[@"online"] isEqual:@NO] && [sessionView[@"catalog"] isEqual:@YES] &&
        field(sessionView,@"route").length) {
        NSString *status = field(sessionView,@"status");
        NSString *reason = [status isEqual:error] ? error : joined(@[status,error]);
        slot[20] = [NSString stringWithFormat:@"%@\nCheck the socket path and try Browse again.",
            reason.length ? reason : @"Disconnected"];
    }
    slot[25] = @"Browse machines";
    slot[26] = @"Socket path";
    for (NSDictionary *bot in displayV1[@"bots"]) {
        PreviewRow *row = appendView(2,roots.firstObject,field(bot,@"name"));
        row.eventName = @"bot";
        row.snapshot = sessionView;
        row.payload = @{@"id":field(bot,@"id")};
    }
}
static BOOL sameConversation(NSDictionary *a, NSDictionary *b) {
    for (NSString *key in @[@"machine",@"peer",@"route",@"server",@"log_id",@"role",@"thread",@"task",@"bot",@"selection",@"epoch"]) {
        if (![a[key] isEqual:b[key]]) return NO;
    }
    return YES;
}
uint64_t oxi_mac_receive(const char *json) {
    if (!NSThread.isMainThread || closed) return 0;
    @autoreleasepool {
        NSData *bytes = json ? [NSData dataWithBytes:json length:strlen(json)] : nil;
        NSDictionary *s = bytes ? [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL] : nil;
        BOOL ok = [s isKindOfClass:NSDictionary.class] && contextFor(s) && validDisplay(s[@"display"]);
        for (NSString *key in @[@"review",@"request",@"option"])
            if (ok && ![s[key] isKindOfClass:NSString.class]) ok = NO;
        if (!ok) {
            closed = YES;
            outgoing = nil;
            [liveWindow.window orderOut:nil];
            return 0;
        }
        if ([sessionView isEqual:s] && [acceptedDraft isEqual:s[@"draft"]]) {
            liveWindow.send.enabled = writing() && liveWindow.draft.string.length &&
                [liveWindow.draft.string isEqual:s[@"draft"]];
            return 1;
        }
        if (outgoing) return 0;
        NSDictionary *old = displayV1;
        BOOL same = sameConversation(old,s[@"display"]);
        // A draft echo changes neither the view hierarchy nor the authority
        // captured by existing controls. Keep their original snapshot alive.
        if (same && [s[@"draft"] isKindOfClass:NSString.class] &&
            [liveWindow.draft.string isEqual:s[@"draft"]]) {
            NSMutableDictionary *echo = [sessionView mutableCopy];
            echo[@"draft"] = s[@"draft"];
            if ([echo isEqual:s]) {
                acceptedDraft = s[@"draft"];
                liveWindow.send.enabled = writing() && acceptedDraft.length > 0;
                return 1;
            }
        }
        if (![liveWindow.panel.requestScope isEqual:contextFor(s)]) liveWindow.panel.requestScope = nil;
        sessionView = s;
        acceptedDraft = field(s,@"draft");
        displayV1 = s[@"display"];
        receivedDisplay = YES;
        mountDisplay();
        prepareLive();
        if (!liveWindow) {
            liveWindow = [LookoutHost new];
            [liveWindow open];
            [NSApp finishLaunching];
        } else {
            liveWindow.taskTitle.stringValue = slot[3];
            liveWindow.identity.stringValue = slot[0];
            liveWindow.trust.stringValue = slot[2];
            NSScrollView *oldScroll = liveWindow.transcript;
            CGFloat y = NSMinY(oldScroll.documentVisibleRect);
            BOOL follow = !same || NSMaxY(oldScroll.documentVisibleRect) >= NSHeight(oldScroll.documentView.bounds)-3;
            NSScrollView *scroll = [liveWindow conversation];
            [liveWindow.center removeArrangedSubview:oldScroll];
            [oldScroll removeFromSuperview];
            [liveWindow.center insertArrangedSubview:scroll atIndex:0];
            [scroll.widthAnchor constraintEqualToAnchor:liveWindow.center.widthAnchor constant:-24].active = YES;
            liveWindow.transcript = scroll;
            [liveWindow updateWelcome];
            [liveWindow.center layoutSubtreeIfNeeded];
            CGFloat bottom = MAX(0,NSHeight(scroll.documentView.bounds)-NSHeight(scroll.contentView.bounds));
            [scroll.documentView scrollPoint:NSMakePoint(0,follow ? bottom : MIN(y,bottom))];
            [liveWindow.navigator reload];
            if (!same) {
                [liveWindow.draft.inputContext discardMarkedText];
                [liveWindow.draft.undoManager removeAllActions];
                liveWindow.draft.string = @"";
                // Keep an already open picker available for an offline catalog.
                // All other selection changes still dismiss the old inspector.
                if (liveWindow.inspectorTag != 13 || ![s[@"online"] isEqual:@NO] ||
                    ![s[@"catalog"] isEqual:@YES]) liveWindow.inspector.collapsed = YES;
            }
            if (!liveWindow.inspector.collapsed) [liveWindow inspect:liveWindow.inspectorTag];
        }
        if ([s[@"draft"] isKindOfClass:NSString.class] && !liveWindow.draft.hasMarkedText &&
            ![liveWindow.draft.string isEqual:s[@"draft"]]) liveWindow.draft.string = s[@"draft"];
        NSStackView *group = (NSStackView *)liveWindow.input.subviews.firstObject;
        NSStackView *footer = group.arrangedSubviews.lastObject;
        for (NSView *v in footer.arrangedSubviews) {
            if ([v.identifier isEqual:@"composerHint"]) [(NSTextField *)v setStringValue:slot[8]];
        }
        [liveWindow.draft setAccessibilityLabel:slot[8]];
        liveWindow.draft.editable = writing();
        liveWindow.draft.needsDisplay = YES;
        liveWindow.send.enabled = writing() && liveWindow.draft.string.length > 0 &&
            [liveWindow.draft.string isEqual:s[@"draft"]];
        return 1;
    }
}

uint64_t oxi_mac_take(uint8_t *destination, uint64_t capacity) {
    if (!NSThread.isMainThread || !liveWindow || !destination) return UINT64_MAX;
    @autoreleasepool {
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:0.05];
        while (!closed && !outgoing && limit.timeIntervalSinceNow > 0) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:limit
                inMode:NSDefaultRunLoopMode dequeue:YES];
            if (e) [NSApp sendEvent:e];
            [NSApp updateWindows];
        }
        if (closed) return 0;
        NSData *data = outgoing ?: encodeIntent(nil,@"tick",nil);
        if (!data.length || data.length >= capacity) return UINT64_MAX;
        memcpy(destination,data.bytes,data.length);
        destination[data.length] = 0;
        outgoing = nil;
        return data.length;
    }
}
