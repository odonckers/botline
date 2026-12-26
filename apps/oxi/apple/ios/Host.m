#import "Oxi.h"
#import <UIKit/UIKit.h>
#import "Controls.h"

#if !TARGET_OS_SIMULATOR
#error Simulator only
#endif

void checkSidebar(OxiPage *page, NSInteger run);
BOOL checkPage(OxiPage *page, NSDictionary *projection);
void checkDetails(OxiPage *page, NSInteger mode, NSInteger run);
@interface OxiScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

@implementation OxiScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session
      options:(UISceneConnectionOptions *)options {
    uint64_t sceneIndex = [NSUserDefaults.standardUserDefaults integerForKey:@"OxiSceneIndex"];
    NSMutableArray *pages = [NSMutableArray array];
    for (uint64_t index = 0; index < 3; index++) {
        uint64_t route = oxi_route(sceneIndex, index);
        if (blood_last_trap_code()) return;
        if (!route) break;
        OxiPage *page = [OxiPage pageForRoute:route];
        if (!page) return;
        [pages addObject:page];
    }
    if (!pages.count) return;
    UINavigationController *nav = [UINavigationController new];
    [nav setViewControllers:pages animated:NO];
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = nav;
    [self.window makeKeyAndVisible];
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
    if (!self.window.isKeyWindow || nav.topViewController.view.window != self.window) return;
    OxiPage *page = (OxiPage *)nav.topViewController;
    [self.window layoutIfNeeded];
    NSUserDefaults *args = NSUserDefaults.standardUserDefaults;
    if (![args integerForKey:@"OxiSceneIndex"]) {
        NSDictionary *projection = copyDisplay();
        if (!projection || !checkPage(page, projection)) return;
    } else {
        NSInteger mode = [args integerForKey:@"OxiSceneIndex"];
        if ((mode == 1 || mode == 2) && !page.tableView.tableHeaderView) return;
        if (!page.tableView.visibleCells.count) return;
        if (mode == 3 && [args boolForKey:@"OxiSidebarQA"])
            checkSidebar(page, [args integerForKey:@"OxiRun"]);
        if ((mode == 5 || mode == 6) && [args boolForKey:@"OxiDetailQA"])
            checkDetails(page, mode, [args integerForKey:@"OxiRun"]);
    }
    NSString *stamp = [NSString stringWithFormat:@"mounted-%ld", (long)[args integerForKey:@"OxiRun"]];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:stamp];
    [@"ok" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
@end

@interface OxiApp : UIResponder <UIApplicationDelegate>
@end
@implementation OxiApp
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(OxiApp.class));
    }
}
