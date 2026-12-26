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
    UILabel *hint = (UILabel *)[draft viewWithTag:8125];
    if (![hint.text isEqual:@"Write a local draft"] || (!draft.text.length && !draft.isFirstResponder && hint.hidden)) return NO;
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
                if (!hint.hidden || CGRectGetMinY(table.frame) < container.safeAreaInsets.top - 1 ||
                    !draft.isFirstResponder || ![draft.text isEqual:sample] ||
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

// Check actual displayed cells, never data-source stand-ins. This is the UIKit
// side of the check. Compare the ordered transcript with VoiceOver on the Mac.
void checkDetails(OxiPage *page, NSInteger mode, NSInteger run) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
        [NSString stringWithFormat:@"ax-%ld", (long)run]];
    if ([NSFileManager.defaultManager fileExistsAtPath:path]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UITableView *table = page.tableView;
        [table layoutIfNeeded];
        CGPoint start = table.contentOffset;
        NSArray *ids = mode == 5 ? @[@"summary", @"requester", @"path", @"consequence", @"readonly"] :
            @[@"patch-0", @"counts-0", @"diff-0-0", @"diff-0-1", @"diff-0-2", @"diff-0-3",
              @"diff-0-4", @"diff-0-5", @"diff-0-6", @"diff-0-7", @"diff-0-8", @"diff-0-9",
              @"diff-0-10", @"diff-0-11", @"diff-0-12"];
        NSArray *labels = mode == 5 ? @[@"Read CHANGELOG.md, Pending request", @"Requester, Rowan",
            @"Full path, /demo/release/CHANGELOG.md", @"Consequences, The agent could read the file contents.",
            @"Decisions disabled, Missing: scope, recipient."] :
            @[@"site/styles/release.css", @"Added 4   removed 2", @"Hunk, @@ -8,4 +8,5 @@",
              @"Context, old line 8, new line 8, .release {", @"Removed, old line 9,   width: 680px;",
              @"Added, new line 9,   max-width: 680px;", @"Added, new line 10,   margin-inline: auto;",
              @"Context, old line 10, new line 11,   padding: 1rem;", @"Context, old line 11, new line 12, }",
              @"Hunk, @@ -21,3 +22,4 @@", @"Context, old line 21, new line 22, .release pre {",
              @"Removed, old line 22,   white-space: pre;", @"Added, new line 23,   white-space: pre-wrap;",
              @"Added, new line 24,   overflow-wrap: anywhere;", @"Context, old line 23, new line 25, }"];
        NSMutableString *log = [NSMutableString stringWithFormat:@"%@ — %@\n", page.title, page.navigationItem.prompt];
        BOOL ok = [page.navigationItem.prompt isEqual:@"Demo · Verified · Read only"];
        NSUInteger i = 0;
        for (NSInteger s = 0; s < table.numberOfSections; s++) {
            for (NSInteger r = 0; r < [table numberOfRowsInSection:s]; r++, i++) {
                NSIndexPath *index = [NSIndexPath indexPathForRow:r inSection:s];
                [table scrollToRowAtIndexPath:index atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
                [table layoutIfNeeded];
                UITableViewCell *cell = [table cellForRowAtIndexPath:index];
                // Check the real viewport after scrolling each detail row into view.
                ok &= table.clipsToBounds && CGRectGetMinY(table.frame) >= page.view.safeAreaInsets.top - 1;
                BOOL exposed = cell.window && [table.visibleCells containsObject:cell] && cell.isAccessibilityElement &&
                    !CGRectIsEmpty(cell.accessibilityFrame) && (cell.accessibilityTraits & UIAccessibilityTraitStaticText) &&
                    !(cell.accessibilityTraits & UIAccessibilityTraitButton);
                for (UIView *v = cell; v; v = v.superview)
                    if (v.hidden || v.alpha < 0.01 || v.accessibilityElementsHidden) exposed = NO;
                if ([cell.accessibilityIdentifier hasPrefix:@"diff-"] &&
                    UIContentSizeCategoryIsAccessibilityCategory(table.traitCollection.preferredContentSizeCategory)) {
                    UILabel *source = (UILabel *)[cell viewWithTag:8126];
                    CGRect box = [source convertRect:source.bounds toView:cell.contentView];
                    CGSize need = [source sizeThatFits:CGSizeMake(box.size.width, CGFLOAT_MAX)];
                    if (!source || source.numberOfLines || CGRectIsEmpty(box) ||
                        CGRectGetMaxX(box) > cell.contentView.bounds.size.width + 1 ||
                        need.height > box.size.height + 1 || need.width > box.size.width + 1) exposed = NO;
                }
                BOOL match = exposed && i < ids.count && [cell.accessibilityIdentifier isEqual:ids[i]] &&
                    [cell.accessibilityLabel isEqual:labels[i]];
                [log appendFormat:@"%@ %ld.%ld %@ %@\n", match ? @"OK" : @"FAIL", (long)s, (long)r,
                    cell.accessibilityIdentifier, cell.accessibilityLabel];
                ok &= match;
            }
        }
        [table setContentOffset:start animated:NO];
        [table layoutIfNeeded];
        [log appendString:ok && i == ids.count ? @"PASS\n" : @"FAIL\n"];
        [log writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
    });
}
