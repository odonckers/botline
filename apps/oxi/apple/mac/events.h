#import <Foundation/Foundation.h>

// All string values, including decimal counters, come from the rendered snapshot.
// The adapter cannot invent a binding, authorize a choice or resolve a request.
static NSDictionary *contextFor(NSDictionary *snapshot) {
    NSMutableDictionary *context = [NSMutableDictionary new];
    for (NSString *key in @[@"binding",@"route",@"selection",@"epoch"]) {
        if (![snapshot[key] isKindOfClass:NSString.class]) return nil;
        context[key] = snapshot[key];
    }
    return context.copy;
}
// Only committed display items can be inspected. Streaming fragments are not targets.
static BOOL inspectable(NSDictionary *snapshot, NSString *itemID) {
    NSDictionary *display = snapshot[@"display"];
    if (!itemID.length || ![display[@"verified"] boolValue] || ![display[@"live"] boolValue] ||
        ![display[@"exists"] boolValue] || ![display[@"writable"] boolValue] ||
        [display[@"unknown"] length] || [display[@"inflight"] length]) return NO;
    NSUInteger matches = 0;
    for (NSDictionary *item in display[@"items"]) {
        if (![item[@"id"] isEqual:itemID]) continue;
        if (![item[@"kind"] isEqual:@"command"] && ![item[@"kind"] isEqual:@"tool"]) return NO;
        matches++;
    }
    return matches == 1;
}
static NSData *encodeIntent(NSDictionary *snapshot, NSString *type, NSDictionary *extras) {
    if ([type isEqual:@"tick"]) return [@"{\"type\":\"tick\"}" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary *event = [contextFor(snapshot) mutableCopy];
    if (!event) return nil;
    NSArray *keys = (@{@"output":@[@"item"],@"browse":@[@"path"],@"reopen":@[@"thread"],@"bot":@[@"id"],
        @"draft":@[@"text"],@"send":@[@"text"],@"disconnect":@[],@"reconnect":@[],
        @"choose":@[@"request",@"option"],@"confirm":@[@"request",@"option",@"review"],
        @"back":@[@"request",@"option",@"review"]})[type];
    if (!keys || extras.count != keys.count) return nil;
    for (NSString *key in keys) {
        NSString *value = extras[key];
        if (![value isKindOfClass:NSString.class]) return nil;
        if (!value.length && ![type isEqual:@"draft"] && ![type isEqual:@"browse"]) return nil;
        if (keys.count == 3 && ![value isEqual:snapshot[key]]) return nil;
        event[key] = value;
    }
    if ([type isEqual:@"output"] && !inspectable(snapshot,event[@"item"])) return nil;
    event[@"type"] = type;
    NSData *data = [NSJSONSerialization dataWithJSONObject:event options:0 error:NULL];
    return data.length && data.length < 65536 ? data : nil;
}
