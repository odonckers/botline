#import <UIKit/UIKit.h>
#import "Oxi.h"

#if !TARGET_OS_SIMULATOR
#error Simulator only
#endif

@interface OxiScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

@implementation OxiScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session
      options:(UISceneConnectionOptions *)options {
    UIViewController *root = [UIViewController new];
    UITextView *text = [UITextView new];
    text.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    BOOL mounted = oxi_mount((uintptr_t)(__bridge void *)root, (uintptr_t)(__bridge void *)text);
    if (blood_last_trap_code() || !mounted) {
        NSLog(@"Blood mount failed");
        return;
    }
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:root];
    [self.window makeKeyAndVisible];
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
    if (!self.window.isKeyWindow || nav.topViewController.view.window != self.window) return;
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mounted"];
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
