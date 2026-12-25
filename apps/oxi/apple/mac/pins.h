#import <Foundation/Foundation.h>

// NSData preserves the supplied UTF-8 bytes, including canonically distinct IDs.
// Only ordered keys cross the preferences boundary. Never prune absent peers.
static NSData *pinKey(NSDictionary *row, BOOL verified) {
    NSString *key = row[@"key"];
    if (!verified || ![key isKindOfClass:NSString.class] || !key.length) return nil;
    return [key dataUsingEncoding:NSUTF8StringEncoding];
}
static NSString *const PinOrder = @"PinnedConversationKeys.v1";
static NSMutableOrderedSet *readPins(NSUserDefaults *store) {
    NSMutableOrderedSet *keys = [NSMutableOrderedSet orderedSet];
    for (id key in [store arrayForKey:PinOrder])
        if ([key isKindOfClass:NSData.class] && [key length]) [keys addObject:key];
    return keys;
}
static void changePin(NSUserDefaults *store, NSMutableOrderedSet *keys, NSData *key, BOOL pin) {
    if (!key.length) return;
    if (pin) [keys addObject:key]; else [keys removeObject:key];
    [store setObject:keys.array forKey:PinOrder];
}
