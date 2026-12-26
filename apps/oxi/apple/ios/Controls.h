#import <UIKit/UIKit.h>

NSDictionary *copyDisplay(void);
@interface OxiPage : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property(nonatomic, strong, readonly) UITableView *tableView;
- (instancetype)initWithStyle:(UITableViewStyle)style;
+ (instancetype)pageForRoute:(uint64_t)route;
@end

NSDictionary *navigationResult(NSDictionary *input);
@interface OxiNavigator : OxiPage
+ (instancetype)browser;
@end
