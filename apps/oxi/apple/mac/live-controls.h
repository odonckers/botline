#import "events.h"

// An intent always belongs to the snapshot that created its control.
@interface OxiIntentButton : NSButton
@property(copy) NSDictionary *source;
@property(copy) NSDictionary *extras;
@property(copy) NSString *verb;
@end
@implementation OxiIntentButton
@end


static NSData *outgoing;
static NSString *acceptedDraft;
static BOOL closed;
static BOOL writing(void) {
    return sessionView && [displayV1[@"verified"] boolValue] && [displayV1[@"live"] boolValue] &&
        [displayV1[@"writable"] boolValue] && ![displayV1[@"unknown"] length] && ![displayV1[@"inflight"] length];
}
static BOOL queueEvent(NSDictionary *source, NSString *verb, NSDictionary *data) {
    if (!source || source != sessionView || outgoing || closed) return NO;
    outgoing = encodeIntent(source,verb,data);
    if (!outgoing) NSBeep();
    return outgoing != nil;
}
static OxiIntentButton *eventButton(id target, NSString *title, NSString *verb, NSDictionary *extras) {
    OxiIntentButton *button = [[OxiIntentButton alloc] initWithFrame:NSZeroRect];
    button.bezelStyle = NSBezelStyleRounded;
    button.title = title;
    button.target = target;
    button.action = @selector(emit:);
    button.keyEquivalent = @"";
    button.source = sessionView;
    button.verb = verb;
    button.extras = extras;
    return button;
}
