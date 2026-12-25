#import <UIKit/UIKit.h>

NSDictionary *copyDisplay(void);
@interface OxiPage : UITableViewController
+ (instancetype)pageForRoute:(uint64_t)route;
@end
