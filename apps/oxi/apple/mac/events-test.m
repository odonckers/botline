#import "events.h"
#include <assert.h>
int main(void) {
    @autoreleasepool {
        NSDictionary *s = @{@"binding":@"opaque · 🌲",@"route":@"a/b",@"selection":@"9007199254740993",
            @"epoch":@"18446744073709551615",@"request":@"r",@"option":@"opt",@"review":@"token"};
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
