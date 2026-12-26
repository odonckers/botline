#import "../Controls.h"

// Executed only in the disposable simulator test run. Inspect real UIKit controls.
BOOL checkPage(OxiPage *page, NSDictionary *projection) {
    UITableView *table = page.tableView;
    [table layoutIfNeeded];
    if (!table.visibleCells.count || ![page.title isEqual:projection[@"title"]]) return NO;
    NSMutableArray *ids = [NSMutableArray array];
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger row = 0; row < [table numberOfRowsInSection:section]; row++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:section];
            UITableViewCell *cell = [page tableView:table cellForRowAtIndexPath:path];
            if (!cell.accessibilityLabel.length || !cell.accessibilityIdentifier.length) return NO;
            if ([table rectForRowAtIndexPath:path].size.height < 44) return NO;
            [ids addObject:cell.accessibilityIdentifier];
        }
    }
    NSMutableArray *expected = [NSMutableArray array];
    for (NSString *key in @[@"items", @"streaming"]) {
        for (NSDictionary *row in projection[key]) [expected addObject:row[@"id"]];
    }
    [expected addObject:@"patch-0"];
    for (NSDictionary *row in projection[@"pending"]) [expected addObject:row[@"id"]];
    if (![ids isEqual:expected] || ids.count < 3 || !page.navigationItem.rightBarButtonItem) return NO;
    if (page.navigationController.viewControllers.count != 2) return NO;
    UIView *container = page.view;
    UITextView *draft = (UITextView *)[container viewWithTag:8124];
    if (![draft isKindOfClass:UITextView.class] || !draft.editable || draft.delegate ||
        ![draft.accessibilityIdentifier isEqual:@"local-draft"] || !page.navigationItem.prompt.length) return NO;
    UIView *composer = draft.superview.superview;
    if (composer.superview != container || table.superview != container || draft.inputAccessoryView ||
        table.keyboardDismissMode != UIScrollViewKeyboardDismissModeInteractive ||
        CGRectGetMaxY(table.frame) > CGRectGetMinY(composer.frame)) return NO;
    NSUserDefaults *args = NSUserDefaults.standardUserDefaults;
    if ([args boolForKey:@"OxiCaptureDraft"]) {
        NSString *sample = @"Check the release notes first.";
        NSString *run = [args stringForKey:@"OxiRun"];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![draft becomeFirstResponder]) return;
            [draft insertText:sample];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                [container layoutIfNeeded];
                CGRect editor = [draft convertRect:draft.bounds toView:container];
                CGRect keyboard = container.keyboardLayoutGuide.layoutFrame;
                if (!draft.isFirstResponder || ![draft.text isEqual:sample] ||
                    CGRectGetMinY(editor) < 0 || CGRectGetMaxY(editor) > CGRectGetMinY(keyboard)) return;
                CGFloat gap = CGRectGetMinY(keyboard) - CGRectGetMaxY(composer.frame);
                if (gap < 0 || gap > 8 || CGRectGetMaxY(table.frame) > CGRectGetMinY(composer.frame)) return;
                // Confirm the pending request is reachable with focus still in the editor.
                NSInteger section = table.numberOfSections - 1;
                NSIndexPath *last = [NSIndexPath indexPathForRow:[table numberOfRowsInSection:section] - 1 inSection:section];
                [table scrollToRowAtIndexPath:last atScrollPosition:UITableViewScrollPositionBottom animated:NO];
                [table layoutIfNeeded];
                CGRect row = [table convertRect:[table rectForRowAtIndexPath:last] toView:container];
                if (!draft.isFirstResponder || CGRectGetMaxY(row) > CGRectGetMinY(composer.frame) ||
                    CGRectGetMinY(row) < container.safeAreaInsets.top - 1) return;
                NSString *state = keyboard.size.height > 150 ? @"keyboard" : @"draft";
                NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
                    [@"draft-" stringByAppendingString:run]];
                [state writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
            });
        });
    }
    return YES;
}
