// Read-only, one-window ABI. Parse synchronously and retain only immutable Foundation values.
// No option, route or credentials are inferred from a pending request or server greeting.
static NSDictionary *sessionView;
static NSDictionary *displayV1;
static BOOL receivedDisplay;
static BOOL validDisplay(id d) {
    if (![d isKindOfClass:NSDictionary.class] || ![d[@"v"] isEqual:@1] ||
        CFGetTypeID((__bridge CFTypeRef)d[@"v"]) == CFBooleanGetTypeID()) return NO;
    for (NSString *name in @[@"verified",@"live",@"exists",@"writable"]) {
        id value = d[name];
        if (!value || CFGetTypeID((__bridge CFTypeRef)value) != CFBooleanGetTypeID()) return NO;
    }
    for (NSString *name in @[@"machine",@"peer",@"route",@"server",@"log_id",@"role",@"bot",
        @"thread",@"task",@"title",@"selection",@"epoch",@"sequence",@"version",@"inflight",
        @"unknown",@"result",@"error"]) {
        if (![d[name] isKindOfClass:NSString.class]) return NO;
    }
    for (NSString *name in @[@"items",@"streaming",@"turns",@"tasks",@"pending",@"resolved",
        @"bots",@"threads",@"projects",@"actions"]) {
        if (![d[name] isKindOfClass:NSArray.class]) return NO;
        for (id row in d[name]) if (![row isKindOfClass:NSDictionary.class]) return NO;
    }
    return YES;
}

void oxi_display_utf8(const char *json) {
    if (!NSThread.isMainThread) return;
    @autoreleasepool {
        receivedDisplay = YES;
        displayV1 = nil;
        if (!json) return;
        NSData *copy = [NSData dataWithBytes:json length:strlen(json)];
        id value = [NSJSONSerialization JSONObjectWithData:copy options:0 error:NULL];
        if (validDisplay(value)) displayV1 = value;
    }
}

static NSString *field(NSDictionary *object, NSString *name) {
    id value = object[name];
    return [value isKindOfClass:NSString.class] ? value : @"";
}
static NSString *joined(NSArray<NSString *> *fields) {
    NSMutableArray *nonempty = [NSMutableArray new];
    for (NSString *value in fields) if (value.length) [nonempty addObject:value];
    return [nonempty componentsJoinedByString:@"  ·  "];
}
static NSString *decisionText(NSDictionary *record) {
    NSString *resolution = field(record,@"resolution"), *choice = field(record,@"label");
    NSString *answer = field(record,@"answer");
    if ([resolution isEqual:@"answered"] && [answer isEqual:@"choose"] && choice.length)
        return [@"Decision recorded · " stringByAppendingString:choice];
    return joined(@[resolution,choice,answer]);
}
static PreviewRow *appendView(NSUInteger kind, PreviewRow *parent, NSString *text) {
    PreviewRow *view = [PreviewRow new];
    view.text = text;
    view.kind = kind;
    view.children = [NSMutableArray new];
    if (kind <= 3) [(parent ? parent.children : roots) addObject:view];
    [ordered addObject:view];
    return view;
}

// Initial display only. The mount is read-only even if the client reports writable.
static void mountDisplay(void) {
    NSDictionary *d = displayV1;
    roots = [NSMutableArray new];
    ordered = [NSMutableArray new];
    byID = nil;
    NSString *server = field(d,@"server");
    BOOL trusted = [d[@"verified"] boolValue];
    slot[0] = trusted && server.length && ![server containsString:@"/"] && ![server hasPrefix:@"uid:"] ? server : (trusted ? @"Local machine" : @"Choose machine");
    slot[1] = d[@"bot"];
    slot[2] = trusted ? @"Verified" : @"Unverified";
    slot[3] = [d[@"title"] length] ? d[@"title"] : @"Oxi";
    slot[4] = @"Tools";
    slot[5] = @"Request";
    slot[6] = @"Read-only display";
    slot[8] = @"Read-only";
    slot[10] = joined(@[d[@"result"],d[@"error"]]);
    slot[12] = @"No memory data supplied.";
    slot[14] = joined(@[slot[0],slot[2],d[@"peer"],d[@"route"]]);
    slot[18] = @"New tabs unavailable in read-only mode";
    slot[23] = @"No conversation selected";
    slot[24] = [d[@"error"] length] ? d[@"error"] : slot[14];
    PreviewRow *machine = appendView(1,nil,slot[0].length ? slot[0] : @"Machines");
    PreviewRow *session = appendView(2,machine,slot[3]);
    for (NSDictionary *t in d[@"tasks"]) {
        appendView(3,session,joined(@[field(t,@"title"),field(t,@"phase"),field(t,@"doing")]));
    }
    for (NSDictionary *t in d[@"threads"]) {
        if (![field(t,@"id") isEqual:d[@"thread"]])
        {
            PreviewRow *row = appendView(2,machine,joined(@[field(t,@"title"),field(t,@"status")]));
            if (!field(t,@"task").length && !field(t,@"bot").length) {
                row.eventName = @"reopen";
                row.snapshot = sessionView;
                row.payload = @{@"thread":field(t,@"id")};
            }
        }
    }
    for (NSString *key in @[@"items",@"streaming"]) {
        for (NSDictionary *item in d[key]) {
            NSString *kind = field(item,@"kind");
            if ([kind isEqual:@"assistant_message"]) kind = @"text";
            NSString *status = field(item,@"status");
            NSString *role = [kind isEqual:@"text"] ? @"Assistant" :
                [kind isEqual:@"user_message"] ? @"You" : kind.capitalizedString;
            NSString *line = [status isEqual:@"completed"] ? role : joined(@[role,status]);
            NSString *body = field(item,@"text");
            BOOL tool = [kind isEqual:@"command"] || [kind isEqual:@"tool"];
            PreviewRow *row = appendView(tool ? 5 : 4,nil,[NSString stringWithFormat:@"%@\n%@",line,body]);
            row.messageKind = kind;
            if (tool) {
                NSString *name = [body componentsSeparatedByString:@"\n"].firstObject;
                row.text = [NSString stringWithFormat:@"%@    ·    %@\n%@",
                    name.length && name.length <= 60 ? name : role,status,[body isEqual:name] && name.length <= 60 ? @"" : body];
            }
            if (tool && [key isEqual:@"items"]) row.outputID = field(item,@"id");
        }
    }
    for (NSDictionary *r in d[@"resolved"]) {
        PreviewRow *decision = appendView(4,nil,decisionText(r));
        decision.messageKind = @"decision";
        decision.payload = r;
    }
    NSMutableArray *activity = [NSMutableArray new];
    for (NSDictionary *turn in d[@"turns"])
        [activity addObject:joined(@[field(turn,@"phase"),field(turn,@"outcome")])];
    if (slot[10].length) [activity addObject:slot[10]];
    appendView(7,nil,[activity componentsJoinedByString:@"\n"]);
}
