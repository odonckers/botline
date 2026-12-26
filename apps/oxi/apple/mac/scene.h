#import <QuartzCore/QuartzCore.h>
static BOOL option(NSString *name) {
    return [NSProcessInfo.processInfo.arguments containsObject:name];
}
static id artwork(NSString *filename, size_t width, size_t height) {
#ifdef OXI_KEY_QA
    NSString *path = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:filename];
#else
    NSString *path = [NSProcessInfo.processInfo.environment[@"OXI_ART"] stringByAppendingPathComponent:filename];
#endif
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
#import "ember.h"
// Source coordinates, top down. The two sky openings follow the eclipse
// and beacon. A broken shoreline tapers into the reflection on the left.
static double lookoutCoverage(double u,double v) {
    double eclipse=1-hypot((u-.255)/.225,(v-.327)/.31);
    double beacon=1-hypot((u-.723)/.103,(v-.278)/.266);
    double tower=1-hypot((u-.68)/.24,(v-.44)/.312);
    double shore=1-hypot((u-.493)/.494,(v-.515+.048*sin(9*u))/.209);
    double water=1-hypot((u-.284-.065*sin(7*v))/.238,(v-.673)/.284);
    double beam=1-hypot((u-.448)/.155,(v-.355)/.105);
    double edge=fmax(beam,fmax(fmax(eclipse,beacon),fmax(tower,fmax(shore,water))));
    double grain=.045*sin(42*u+9*v)+.032*sin(57*v-13*u)+.025*cos(93*u+17*v);
    double rim=emberEase((fmin(u,1-u)-.012)/.065);
    return rim*emberEase((edge+grain+.045)/.30);
}
@interface LookoutArt : NSView
@property(strong) id still;
@end
@implementation LookoutArt
- (instancetype)initWithFrame:(NSRect)rect {
    self = [super initWithFrame:rect];
    if (!self) return nil;
    _still = artwork(@"Oxi.png",832,488);
    if (!_still) return nil;
    [self setAccessibilityElement:NO];
    return self;
}
- (void)drawRect:(NSRect)dirty {
    CGContextRef c=NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(c);
    CGContextSetInterpolationQuality(c,kCGInterpolationNone);
    CGContextSetShouldAntialias(c,false);
    CGFloat w=NSWidth(self.bounds),h=NSHeight(self.bounds);
    for (int y=0;y<h;y+=2) {
        int left=-1;
        for (int x=0;x<=w+1;x+=2) {
            double u=(x+1)/w, v=1-(y+1)/h;
            BOOL keep=x<w && emberNoise(x,y)<lookoutCoverage(u,v);
            if (keep && left<0) left=x;
            if (!keep && left>=0) {
                CGContextAddRect(c,CGRectMake(left,y,x-left,2));
                left=-1;
            }
        }
    }
    CGContextClip(c);
    CGContextDrawImage(c,self.bounds,(__bridge CGImageRef)self.still);
    CGContextRestoreGState(c);
}
@end
