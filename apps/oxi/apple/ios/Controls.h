#import <UIKit/UIKit.h>

NSDictionary *copyDisplay(void);
@interface OxiPage : UITableViewController
+ (instancetype)pageForRoute:(uint64_t)route;
@end

NSDictionary *navigationResult(NSDictionary *input);
@interface OxiNavigator : OxiPage
+ (instancetype)browser;
@end
