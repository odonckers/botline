#import <QuartzCore/QuartzCore.h>
static BOOL option(NSString *name) {
    return [NSProcessInfo.processInfo.arguments containsObject:name];
}
static id artwork(NSString *filename, size_t width, size_t height) {
    NSString *path = [NSProcessInfo.processInfo.environment[@"OXI_ART"] stringByAppendingPathComponent:filename];
    if (!path) return nil;
    NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
    CGImageRef pixels = [image CGImageForProposedRect:NULL context:nil hints:nil];
    if (!pixels || CGImageGetWidth(pixels)!=width || CGImageGetHeight(pixels)!=height) return nil;
    return (__bridge id)pixels;
}
static void pixelLayer(CALayer *layer, id image) {
    layer.contents = image;
    layer.contentsGravity = kCAGravityResizeAspect;
    layer.minificationFilter = kCAFilterNearest;
    layer.magnificationFilter = kCAFilterNearest;
}
@interface LookoutArt : NSView
@property(strong) CALayer *beacon;
@property(strong) CALayer *scene;
@property BOOL played;
@end
@implementation LookoutArt
- (instancetype)initWithFrame:(NSRect)rect {
    self = [super initWithFrame:rect];
    if (!self) return nil;
    id still = artwork(@"Oxi.png",832,488);
    if (!still) return nil;
    self.wantsLayer = YES;
    self.scene = [CALayer layer];
    pixelLayer(self.scene,still);
    [self.layer addSublayer:self.scene];
    self.beacon = [CALayer layer];
    pixelLayer(self.beacon,nil);
    [self.layer addSublayer:self.beacon];
    [self setAccessibilityElement:NO];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(stop:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stop:)
        name:NSApplicationDidResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(play:)
        name:NSApplicationDidBecomeActiveNotification object:nil];
    return self;
}
- (void)layout {
    [super layout];
    CGFloat scale = MIN(NSWidth(self.bounds)/832,NSHeight(self.bounds)/488);
    CGFloat x = (NSWidth(self.bounds)-832*scale)/2, y = (NSHeight(self.bounds)-488*scale)/2;
    self.scene.frame = CGRectMake(x,y,832*scale,488*scale);
    self.beacon.frame = CGRectMake(x+560*scale,y+392*scale,96*scale,96*scale);
}
- (void)viewDidHide { [super viewDidHide]; [self stop:nil]; }
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (!self.window) [self stop:nil];
}
- (void)stop:(NSNotification *)note { [self.beacon removeAllAnimations]; }
- (void)play:(NSNotification *)note {
    if (self.played || !self.window.visible || self.hiddenOrHasHiddenAncestor) return;
    self.played = YES;
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion || option(@"--capture") || option(@"--snapshot-dir")) return;
    NSMutableArray *frames = [NSMutableArray new];
    for (NSNumber *index in @[@0,@1,@2,@3,@2,@1]) {
        id frame = artwork([NSString stringWithFormat:@"beacon-%@.png",index],96,96);
        if (!frame) return;
        [frames addObject:frame];
    }
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"contents"];
    a.values = frames;
    a.calculationMode = kCAAnimationDiscrete;
    a.duration = 0.75;
    [self.beacon addAnimation:a forKey:@"lookout"];
}
@end
