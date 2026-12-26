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
    NSMutableArray *expected = [NSMutableArray arrayWithObject:@"context"];
    for (NSString *key in @[@"items", @"streaming", @"pending"]) {
        for (NSDictionary *row in projection[key]) [expected addObject:row[@"id"]];
    }
    [expected addObject:@"patch-0"];
    if (![ids isEqual:expected] || ids.count < 3 || !page.navigationItem.rightBarButtonItem) return NO;
    if (page.navigationController.viewControllers.count != 2) return NO;
    return YES;
}
