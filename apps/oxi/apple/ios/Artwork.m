#import "Artwork.h"
#import <QuartzCore/QuartzCore.h>

static UIImage *imageNamed(NSString *name) {
    NSString *file = [NSBundle.mainBundle pathForResource:name ofType:@"png"];
    return file ? [UIImage imageWithContentsOfFile:file] : nil;
}

static UIImageView *pixels(UIImage *image) {
    UIImageView *view = [[UIImageView alloc] initWithImage:image];
    view.layer.magnificationFilter = kCAFilterNearest;
    view.layer.minificationFilter = kCAFilterNearest;
    return view;
}

@implementation OxiArtwork {
    UIImageView *_still;
    UIImageView *_overlay;
    CGFloat _offset;
    BOOL _started;
}

- (instancetype)initWithImageName:(NSString *)name frames:(NSString *)frames
                          offset:(NSUInteger)offset duration:(NSUInteger)milliseconds {
    UIImage *image = imageNamed(name);
    if (!image || !(self = [super initWithFrame:CGRectZero])) return nil;
    self.accessibilityElementsHidden = YES;
    _still = pixels(image);
    [self addSubview:_still];
    if (!frames.length || !milliseconds) return self;
    NSMutableArray *images = [NSMutableArray array];
    for (NSString *file in [frames componentsSeparatedByString:@" "]) {
        UIImage *frame = imageNamed(file);
        if (!frame) return self;
        [images addObject:frame];
    }
    _offset = offset;
    _overlay = pixels(images.firstObject);
    _overlay.animationImages = images;
    _overlay.animationRepeatCount = 1;
    _overlay.animationDuration = milliseconds / 1000.0;
    _overlay.hidden = YES;
    [_still addSubview:_overlay];
    for (NSString *event in @[UIAccessibilityReduceMotionStatusDidChangeNotification,
                               UIApplicationWillResignActiveNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(cancel:)
                                                 name:event object:nil];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = _still.image.size;
    CGFloat scale = MIN(0.5, MIN(self.bounds.size.width / size.width, self.bounds.size.height / size.height));
    _still.frame = CGRectMake((self.bounds.size.width - size.width * scale) / 2,
                             (self.bounds.size.height - size.height * scale) / 2,
                             size.width * scale, size.height * scale);
    CGSize layer = _overlay.image.size;
    _overlay.frame = CGRectMake(_offset * scale, 0, layer.width * scale, layer.height * scale);
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) { [self stop]; return; }
    if (_started || !_overlay) return;
    _started = YES;
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    _overlay.hidden = NO;
    [_overlay startAnimating];
    [self performSelector:@selector(stop) withObject:nil afterDelay:_overlay.animationDuration
                  inModes:@[NSRunLoopCommonModes]];
}

- (void)cancel:(NSNotification *)notification { [self stop]; }

- (void)stop {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [_overlay stopAnimating];
    _overlay.hidden = YES;
}
@end
