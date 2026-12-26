#import "events.h"
#import "pins.h"
static void checkOfflinePin(void) {
    NSString *suite = [@"oxi.test." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *device = [[NSUserDefaults alloc] initWithSuiteName:suite];
    NSDictionary *a = @{@"key":@"fixture-peer-A",@"title":@"Same",@"preview":@"never saved"};
    NSDictionary *replacement = @{@"key":@"fixture-peer-B",@"title":@"Same"};
    NSMutableOrderedSet *pins = readPins(device);
    changePin(device,pins,pinKey(a,YES),YES);
    changePin(device,pins,pinKey(a,YES),YES);
    changePin(device,pins,pinKey(a,NO),NO);
    changePin(device,pins,pinKey(@{@"key":@""},YES),YES);
    pins = readPins(device);
    assert(pins.count == 1 && [pins containsObject:pinKey(a,YES)]);
    assert(![pins containsObject:pinKey(replacement,YES)]);
    assert([[device arrayForKey:PinOrder] isEqual:@[pinKey(a,YES)]]);
    changePin(device,pins,pinKey(a,YES),NO);
    assert(!readPins(device).count);
    [device removePersistentDomainForName:suite];
}
#include <assert.h>
int main(void) {
    @autoreleasepool {
        checkOfflinePin();
        NSDictionary *s = @{@"binding":@"opaque · 🌲",@"route":@"a/b",@"selection":@"9007199254740993",
            @"epoch":@"18446744073709551615",@"request":@"r",@"option":@"opt",@"review":@"token"};
        NSMutableDictionary *live = [s mutableCopy];
        NSDictionary *tool = @{@"id":@"opaque-7",@"kind":@"tool"};
        NSMutableDictionary *display = [@{@"verified":@YES,@"live":@YES,@"exists":@YES,
            @"writable":@YES,@"items":@[tool]} mutableCopy];
        live[@"display"] = display;
        NSDictionary *request = @{@"item":@"opaque-7"};
        NSData *capture = encodeIntent(live,@"output",request);
        NSDictionary *decoded = [NSJSONSerialization JSONObjectWithData:capture options:0 error:NULL];
        assert([decoded[@"type"] isEqual:@"output"] && [decoded[@"item"] isEqual:@"opaque-7"]);
        assert(!decoded[@"text"] && !decoded[@"option"] && decoded.count == 6);
        for (NSString *key in contextFor(live)) assert([decoded[key] isEqual:live[key]]);
        assert(!encodeIntent(live,@"send",request));
        assert(!encodeIntent(live,@"output",@{@"item":@"other"}));
        display[@"items"] = @[tool,tool];
        assert(!encodeIntent(live,@"output",request));
        display[@"items"] = @[@{@"kind":@"text",@"id":@"opaque-7"}];
        assert(!encodeIntent(live,@"output",request));
        display[@"items"] = @[@{@"kind":@"command",@"id":@"opaque-7"}];
        assert(encodeIntent(live,@"output",request));
        display[@"verified"] = @NO;
        assert(!encodeIntent(live,@"output",request));
        NSDictionary *choice = @{@"request":@"r",@"option":@"opt"};
        NSDictionary *confirmation = @{@"request":@"r",@"option":@"opt",@"review":@"token"};
        NSData *bytes = encodeIntent(s,@"confirm",confirmation);
        NSDictionary *out = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:NULL];
        assert([out[@"type"] isEqual:@"confirm"]);
        for (NSString *key in s) assert([out[key] isEqual:s[key]]);
        assert(!encodeIntent(s,@"confirm",choice));
        assert(!encodeIntent(s,@"back",@{@"request":@"r",@"option":@"opt",@"review":@"old"}));
        assert(!encodeIntent(s,@"choose",confirmation));
        assert(encodeIntent(s,@"choose",choice));
        assert(encodeIntent(s,@"back",confirmation));
        assert(encodeIntent(s,@"draft",@{@"text":@""}));
        assert(!encodeIntent(s,@"send",@{@"text":@""}));
        assert(!encodeIntent(s,@"send",@{@"text":[@"x" stringByPaddingToLength:65536 withString:@"x" startingAtIndex:0]}));
        assert(!encodeIntent(@{},@"browse",@{@"path":@""}));
        assert(!encodeIntent(s,@"grant",@{}));
        assert(encodeIntent(s,@"tick",nil).length==15);
    }
}
