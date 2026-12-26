#import <UIKit/UIKit.h>

@interface OxiArtwork : UIView
- (instancetype)initWithImageName:(NSString *)name frames:(NSString *)frames
                          offset:(NSUInteger)offset duration:(NSUInteger)milliseconds;
- (void)stop;
@end
