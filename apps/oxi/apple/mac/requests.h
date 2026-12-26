// Present request metadata only. Choices and review authority come exclusively from Blood.
static NSString *riskText(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if (![NSJSONSerialization isValidJSONObject:value]) return [value description];
    NSData *json = [NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    return [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
}

static NSView *requestCard(id owner, NSDictionary *pending) {
    NSString *request = field(pending,@"id"), *turn = field(pending,@"turn");
    NSString *raw = field(pending,@"details"), *summary = field(pending,@"summary");
    id parsed = [NSJSONSerialization JSONObjectWithData:[raw dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    NSDictionary *details = [parsed isKindOfClass:NSDictionary.class] ? parsed : @{};
    BOOL reviewing = [sessionView[@"review"] length] > 0;
    BOOL current = reviewing && [request isEqual:sessionView[@"request"]];
    NSString *heading = current ? @"Review decision" : [pending[@"agent"] boolValue] ? @"Agent request" : @"Request";
    NSStackView *title = [NSStackView stackViewWithViews:@[
        symbolView(@"lock",nil,18,NSColor.systemOrangeColor),label(heading,NSFontTextStyleHeadline),[NSView new]]];
    NSMutableArray *parts = [NSMutableArray arrayWithObjects:title,
        label(joined(@[slot[0],slot[2],slot[3]]),NSFontTextStyleCallout),nil];
    BOOL fileRead = [field(details,@"action") isEqual:@"file_read"];
    if (fileRead || summary.length)
        [parts addObject:label(fileRead ? joined(@[@"Read file",summary]) : summary,NSFontTextStyleHeadline)];
    // Only explicit display fields identify a requester or a content recipient.
    // The connected machine receives the decision, not necessarily the file.
    if (fileRead) {
        NSMutableArray *missing = [NSMutableArray new];
        for (NSArray *pair in @[@[@"requester",@"Requested by"],@[@"resolved_path",@"Resolved path"],
                                 @[@"recipient",@"File contents go to"]]) {
            NSString *value = field(details,pair[0]);
            if (value.length) {
                NSTextField *fact = label([NSString stringWithFormat:@"%@  ·  %@",pair[1],value],NSFontTextStyleBody);
                if ([pair[0] isEqual:@"resolved_path"]) fact.lineBreakMode = NSLineBreakByCharWrapping;
                [parts addObject:fact];
            } else {
                [missing addObject:@{@"requester":@"requester",@"resolved_path":@"resolved path",
                    @"recipient":@"file recipient"}[pair[0]]];
            }
        }
        if (missing.count) [parts addObject:label([@"Not provided — " stringByAppendingString:
            [missing componentsJoinedByString:@", "]],NSFontTextStyleCallout)];
    }
    if (!details.count && raw.length) [parts addObject:label(@"Request details are in Technical evidence.",NSFontTextStyleBody)];
    if (!details[@"scope"] && !fileRead) [parts addObject:label(@"No separate scope supplied.",NSFontTextStyleBody)];
    // Descriptions can explain a choice but never supply a control or its ID.
    NSMutableSet *rejectOnce = [NSMutableSet new], *allowOnce = [NSMutableSet new];
    BOOL additional = NO;
    NSArray *riskKeys = @[@"scope",@"warning",@"risk",@"consequence",@"reason",@"description",
        @"path",@"command",@"destination",@"permissions",@"duration",@"arguments",@"impact"];
    for (NSString *key in [details.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        id value = details[key];
        if (fileRead && [@[@"requester",@"resolved_path",@"recipient"] containsObject:key] && field(details,key).length) continue;
        if (([key isEqual:@"summary"] && [value isEqual:summary]) ||
            ([key isEqual:@"action"] && fileRead) ||
            ([key isEqual:@"kind"] && [value isEqual:@"approval"])) continue;
        if ([key isEqual:@"options"] && [value isKindOfClass:NSArray.class]) {
            for (id option in value) {
                if (![option isKindOfClass:NSDictionary.class]) { additional = YES; continue; }
                NSString *name = field(option,@"label");
                for (NSString *attribute in option) {
                    if ([attribute isEqual:@"id"] || [attribute isEqual:@"label"]) continue;
                    if (![riskKeys containsObject:attribute] || ![option[attribute] isKindOfClass:NSString.class]) { additional = YES; continue; }
                    NSString *text = riskText(option[attribute]);
                    if ([attribute isEqual:@"description"]) {
                        if ([name isEqual:@"Allow once"] && [text isEqual:@"allow_once"]) {
                            [allowOnce addObject:field(option,@"id")];
                            continue;
                        }
                        if ([name isEqual:@"Reject"] && [text isEqual:@"reject_once"]) {
                            [rejectOnce addObject:field(option,@"id")];
                            continue;
                        }
                    }
                    [parts addObject:label(joined(@[name,attribute.capitalizedString,text]),NSFontTextStyleBody)];
                }
            }
            continue;
        }
        if (![value isKindOfClass:NSString.class] || (![riskKeys containsObject:key] && ![@[@"action",@"kind",@"summary"] containsObject:key])) {
            additional = YES;
            continue;
        }
        [parts addObject:label([NSString stringWithFormat:@"%@ — %@",key.capitalizedString,riskText(value)],NSFontTextStyleBody)];
    }
    if (additional) [parts addObject:label(@"Additional request details are in Technical evidence.",NSFontTextStyleCallout)];
    NSMutableArray *evidence = [NSMutableArray arrayWithObjects:slot[14],displayV1[@"log_id"],
        displayV1[@"thread"],displayV1[@"bot"],turn,request,raw,nil];
    NSMutableOrderedSet *effects = [NSMutableOrderedSet new];
    NSMutableArray *buttons = [NSMutableArray new];
    for (NSDictionary *a in displayV1[@"actions"]) {
        NSString *choice = field(a,@"option"), *name = field(a,@"label");
        if (!request.length || !choice.length || !name.length || ![field(a,@"request") isEqual:request] ||
            ![field(a,@"turn") isEqual:turn] || ![field(a,@"details") isEqual:raw]) continue;
        NSString *effect = field(a,@"consequence");
        [evidence addObject:effect];
        if (reviewing && (!current || ![choice isEqual:sessionView[@"option"]])) continue;
        NSString *standard = [NSString stringWithFormat:@"Send “%@” for “%@” to %@ on thread %@, turn %@. This answers the request once. Execution is not confirmed.",
            name,summary,displayV1[@"server"],displayV1[@"thread"],turn];
        BOOL reject = [name isEqual:@"Reject"] && [rejectOnce containsObject:choice];
        BOOL allow = [name isEqual:@"Allow once"] && [allowOnce containsObject:choice];
        if (fileRead && (allow || reject)) {
            [effects addObject:allow ? @"Approval permits one read of this file." :
                @"Rejection applies only to this request."];
        }
        [effects addObject:[effect isEqual:standard] ? [NSString stringWithFormat:
            @"Your decision goes to %@ for this request only. Execution is not confirmed.",slot[0]] :
            [NSString stringWithFormat:@"%@ — %@",name,effect.length ? effect : @"Consequence not supplied."]];
        if (!sessionView) continue;
        NSDictionary *extra = @{@"request":request,@"option":choice};
        if (current) {
            extra = @{@"request":request,@"option":choice,@"review":sessionView[@"review"]};
            [buttons addObject:eventButton(owner,@"Back",@"back",extra)];
        }
        NSString *caption = [(current ? @"Confirm " : @"Review ") stringByAppendingString:name];
        if (reject) caption = current ? @"Confirm rejection" : @"Review rejection";
        if (allow) caption = current ? @"Confirm one-time approval" : @"Review approval";
        NSButton *pick = eventButton(owner,caption,current ? @"confirm" : @"choose",extra);
        pick.enabled = writing();
        [buttons addObject:pick];
    }
    for (NSString *effect in effects) [parts addObject:label(effect,NSFontTextStyleBody)];
    [parts addObject:toolRow(@"Technical evidence",@"doc.text",NSColor.secondaryLabelColor,
        [evidence componentsJoinedByString:@"\n"])];
    if (buttons.count) {
        NSStackView *actions = [NSStackView stackViewWithViews:buttons];
        if (buttons.count > 2 || actions.fittingSize.width > 308)
            actions.orientation = NSUserInterfaceLayoutOrientationVertical;
        [parts addObject:actions];
    }
    NSStackView *card = column(parts,14);
    card.spacing = 8;
    card.wantsLayer = YES;
    card.layer.cornerRadius = 12;
    card.layer.backgroundColor = [NSColor colorWithWhite:0.5 alpha:0.09].CGColor;
    return insetRow(card);
}
