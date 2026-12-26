#import <AppKit/AppKit.h>

// Local fixture layout data only. Never turn a row index into a command.
@interface PreviewRow : NSObject
@property NSUInteger kind;
@property(copy) NSString *text;
@property(copy) NSString *eventName, *outputID, *messageKind;
@property(copy) NSDictionary *payload, *snapshot;
@property(strong) NSMutableArray<PreviewRow *> *children;
@end
@implementation PreviewRow
@end
static NSMutableDictionary<NSNumber *, PreviewRow *> *byID;
static NSMutableArray<PreviewRow *> *ordered;
static NSMutableArray<PreviewRow *> *roots;
uint64_t oxi_row(uint64_t kind, uint64_t key, uint64_t parent, const uint8_t *bytes, uint64_t length) {
    if (![NSThread isMainThread] || !key || kind<1 || kind>8 || !bytes || !length) return 0;
    @autoreleasepool {
        if (!byID) {
            byID = [NSMutableDictionary new];
            ordered = [NSMutableArray new];
            roots = [NSMutableArray new];
        }
        PreviewRow *owner = byID[@(parent)];
        if (byID[@(key)] || (parent && !owner)) return 0;
        PreviewRow *row = [PreviewRow new];
        row.text = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
        if (!row.text) return 0;
        row.kind = kind;
        row.children = [NSMutableArray new];
        byID[@(key)] = row;
        [ordered addObject:row];
        if (kind <= 3) [(owner ? owner.children : roots) addObject:row];
        return 1;
    }
}
