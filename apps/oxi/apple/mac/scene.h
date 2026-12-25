#import <QuartzCore/QuartzCore.h>
static BOOL option(NSString *name) {
    return [NSProcessInfo.processInfo.arguments containsObject:name];
}
@interface LookoutArt : NSView
@property(strong) CALayer *beacon;
@end
@implementation LookoutArt
- (instancetype)initWithFrame:(NSRect)rect {
    self = [super initWithFrame:rect];
    if (!self) return nil;
    NSString *path = [NSProcessInfo.processInfo.environment[@"OXI_ART"] stringByAppendingPathComponent:@"Oxi.png"];
    NSImage *image = [[NSImage alloc] initWithContentsOfFile:path];
    CGImageRef pixels = [image CGImageForProposedRect:NULL context:nil hints:nil];
    if (!pixels || CGImageGetWidth(pixels)!=832 || CGImageGetHeight(pixels)!=488) return nil;
    self.wantsLayer = YES;
    self.layer.contents = (__bridge id)pixels;
    self.layer.contentsGravity = kCAGravityResizeAspect;
    self.layer.minificationFilter = kCAFilterNearest;
    self.layer.magnificationFilter = kCAFilterNearest;
    [self setAccessibilityElement:YES];
    [self setAccessibilityRole:NSAccessibilityImageRole];
    [self setAccessibilityLabel:@"Lookout tower above the Hudson Highlands"];
    self.beacon = [CALayer layer];
    self.beacon.bounds = CGRectMake(0,0,6,6);
    self.beacon.cornerRadius = 3;
    self.beacon.backgroundColor = NSColor.systemRedColor.CGColor;
    self.beacon.opacity = 0;
    [self.layer addSublayer:self.beacon];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(motion:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    [self motion:nil];
    return self;
}
- (void)layout {
    [super layout];
    self.beacon.position = CGPointMake(NSWidth(self.bounds)*305.0/416,NSHeight(self.bounds)*226.0/244);
}
- (void)motion:(NSNotification *)note {
    [self.beacon removeAllAnimations];
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion || note || option(@"--capture")) return;
    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
    pulse.fromValue = @0;
    pulse.toValue = @0.85;
    pulse.duration = 0.65;
    pulse.autoreverses = YES;
    pulse.repeatCount = 2;
    [self.beacon addAnimation:pulse forKey:@"lookout"];
}
@end
