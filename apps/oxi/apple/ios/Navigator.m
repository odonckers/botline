#import "Controls.h"
#import <QuartzCore/QuartzCore.h>

static NSString *const pinOrder = @"oxi.demo.pinned.v1";

// Original mark over a stable tint. No contact names or message text enter preferences.
static UIImage *avatar(NSString *key, CGFloat size) {
    NSArray *colors = @[UIColor.systemIndigoColor, UIColor.systemTealColor, UIColor.systemOrangeColor,
                        UIColor.systemPurpleColor, UIColor.systemBlueColor, UIColor.systemPinkColor];
    NSUInteger seed = 0;
    for (NSUInteger i = 0; i < key.length; i++) seed = seed * 31 + [key characterAtIndex:i];
    UIImage *mark = [UIImage imageNamed:@"header.png"];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size)];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGRect box = CGRectMake(0, 0, size, size);
        [colors[seed % colors.count] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:box] fill];
        CGContextSetInterpolationQuality(ctx.CGContext, kCGInterpolationNone);
        CGRect inner = CGRectInset(box, floor(size * 0.16), floor(size * 0.16));
        [[UIBezierPath bezierPathWithRoundedRect:inner cornerRadius:size * 0.17] addClip];
        [mark drawInRect:inner];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static NSString *summary(NSDictionary *row) {
    NSString *status = row[@"status"], *preview = row[@"preview"];
    if (!status.length) return preview;
    if (!preview.length) return status;
    return [NSString stringWithFormat:@"%@\n%@", status, preview];
}

@implementation OxiNavigator {
    NSDictionary *_model;
    NSArray *_rows;
}

+ (instancetype)browser {
    OxiNavigator *page = [[self alloc] initWithStyle:UITableViewStylePlain];
    return [page apply:@"initial" key:@""] ? page : nil;
}

- (BOOL)apply:(NSString *)action key:(NSString *)key {
    NSMutableDictionary *input = [@{@"action":action, @"target":key} mutableCopy];
    for (NSString *field in @[@"expanded", @"selected", @"hostID"])
        if (_model[field]) input[field] = _model[field];
    NSArray *pins = [NSUserDefaults.standardUserDefaults stringArrayForKey:pinOrder];
    if (pins) input[@"pins"] = pins;
    NSDictionary *next = navigationResult(input);
    if (!next) return NO;
    _model = next;
    if (![pins isEqual:next[@"pins"]])
        [NSUserDefaults.standardUserDefaults setObject:next[@"pins"] forKey:pinOrder];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSDictionary *row in next[@"shelf"])
        if ([row[@"key"] isEqual:next[@"expanded"]]) [lines addObjectsFromArray:row[@"tasks"]];
    for (NSDictionary *row in next[@"recent"]) {
        [lines addObject:row];
        if ([row[@"key"] isEqual:next[@"expanded"]]) [lines addObjectsFromArray:row[@"tasks"]];
    }
    _rows = lines;
    if (self.isViewLoaded) [self refresh];
    uint64_t route = [next[@"route"] unsignedLongLongValue];
    if (route) {
        OxiPage *detail = [OxiPage pageForRoute:route];
        if (!detail) return NO;
        [self.navigationController pushViewController:detail animated:!UIAccessibilityIsReduceMotionEnabled()];
    }
    return YES;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Conversations";
    self.tableView.backgroundColor = UIColor.systemBackgroundColor;
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 76, 0, 16);
    self.tableView.sectionHeaderHeight = UITableViewAutomaticDimension;
    self.tableView.sectionHeaderTopPadding = 4;
    [self refresh];
}

// Menus capture the exact render they came from. Discard them after any switch or update.
- (UIAction *)intent:(NSString *)action key:(NSString *)key title:(NSString *)title icon:(NSString *)icon {
    __weak OxiNavigator *owner = self;
    NSDictionary *source = _model;
    return [UIAction actionWithTitle:title image:icon ? [UIImage systemImageNamed:icon] : nil
        identifier:nil handler:^(UIAction *sender) {
            OxiNavigator *page = owner;
            if (page && page->_model == source && page.navigationController.topViewController == page)
                [page apply:action key:key];
        }];
}

- (void)refresh {
    UIButtonConfiguration *chip = [UIButtonConfiguration tintedButtonConfiguration];
    chip.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    chip.baseForegroundColor = UIColor.labelColor;
    chip.baseBackgroundColor = UIColor.secondarySystemFillColor;
    chip.title = [_model[@"host"] stringByAppendingString:@"  ▾"];
    self.navigationItem.prompt = _model[@"trust"];
    chip.image = [UIImage systemImageNamed:_model[@"icon"]];
    chip.imagePadding = 8;
    chip.contentInsets = NSDirectionalEdgeInsetsMake(2, 12, 2, 12);
    UIButton *button = [UIButton buttonWithConfiguration:chip primaryAction:nil];
    button.accessibilityLabel = [NSString stringWithFormat:@"Switch machine, %@, %@", _model[@"host"], _model[@"trust"]];
    UIAction *studio = [self intent:@"switch" key:@"studio" title:@"Mac Studio · Hudson" icon:@"desktopcomputer"];
    UIAction *laptop = [self intent:@"switch" key:@"laptop" title:@"MacBook · Offline" icon:@"laptopcomputer"];
    UIAction *current = [_model[@"hostID"] isEqual:@"studio"] ? studio : laptop;
    current.state = UIMenuElementStateOn;
    current.attributes = UIMenuElementAttributesDisabled;
    button.menu = [UIMenu menuWithTitle:@"Demo machines" children:@[studio, laptop]];
    button.showsMenuAsPrimaryAction = YES;
    [button sizeToFit];
    button.frame = CGRectMake(0, 0, MIN(295, button.bounds.size.width + 8), 44);
    if (!UIAccessibilityIsReduceTransparencyEnabled() && !UIAccessibilityDarkerSystemColorsEnabled()) {
        button.layer.shadowColor = UIColor.blackColor.CGColor;
        button.layer.shadowOpacity = 0.08;
        button.layer.shadowOffset = CGSizeMake(0, 2);
        button.layer.shadowRadius = 4;
    }
    self.navigationItem.titleView = button;
    UILabel *empty = [UILabel new];
    empty.numberOfLines = 0;
    empty.textAlignment = NSTextAlignmentCenter;
    empty.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    empty.adjustsFontForContentSizeCategory = YES;
    empty.textColor = UIColor.secondaryLabelColor;
    empty.text = @"Offline\nSwitch machines to view conversations.";
    self.tableView.backgroundView = (_rows.count || [_model[@"shelf"] count]) ? nil : empty;
    [self.tableView reloadData];
}

- (UIAction *)disclosure:(NSDictionary *)row {
    BOOL open = [row[@"key"] isEqual:_model[@"expanded"]];
    return [self intent:@"toggle" key:row[@"key"] title:open ? @"Hide checklist" : @"Show checklist"
                   icon:open ? @"chevron.up" : @"chevron.down"];
}

- (UIMenu *)menuFor:(NSDictionary *)row pinned:(BOOL)pinned {
    UIAction *pin = [self intent:pinned ? @"unpin" : @"pin" key:row[@"key"]
                          title:pinned ? @"Unpin" : @"Pin" icon:pinned ? @"pin.slash" : @"pin"];
    NSMutableArray *actions = [NSMutableArray arrayWithObject:pin];
    if ([row[@"tasks"] count]) [actions addObject:[self disclosure:row]];
    return [UIMenu menuWithTitle:row[@"title"] children:actions];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section ? _rows.count : ([_model[@"shelf"] count] ? 1 : 0);
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (!section) return [_model[@"shelf"] count] ? @"Pinned" : nil;
    return [_model[@"recent"] count] ? @"Recent" : nil;
}

- (UITableViewCell *)shelf {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.isAccessibilityElement = NO;
    UIScrollView *scroll = [UIScrollView new];
    UIStackView *stack = [UIStackView new];
    scroll.translatesAutoresizingMaskIntoConstraints = stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.spacing = 12;
    [cell.contentView addSubview:scroll];
    [scroll addSubview:stack];
    UILayoutGuide *area = scroll.contentLayoutGuide;
    UIView *v = cell.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.leadingAnchor constraintEqualToAnchor:v.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:v.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:v.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:area.leadingAnchor constant:16], [stack.trailingAnchor constraintEqualToAnchor:area.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:area.topAnchor], [stack.bottomAnchor constraintEqualToAnchor:area.bottomAnchor],
        [stack.heightAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.heightAnchor]
    ]];
    for (NSDictionary *row in _model[@"shelf"]) {
        UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
        config.title = row[@"title"];
        config.image = avatar(row[@"key"], 56);
        config.imagePlacement = NSDirectionalRectEdgeTop;
        config.imagePadding = 6;
        config.baseForegroundColor = UIColor.labelColor;
        config.titleLineBreakMode = NSLineBreakByWordWrapping;
        config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
        config.contentInsets = NSDirectionalEdgeInsetsMake(8, 2, 12, 2);
        UIAction *open = [self intent:@"open" key:row[@"key"] title:row[@"title"] icon:nil];
        UIButton *b = [UIButton buttonWithConfiguration:config primaryAction:open];
        b.configuration = config;
        [b setTitle:row[@"title"] forState:UIControlStateNormal];
        b.menu = [self menuFor:row pinned:YES];
        b.accessibilityLabel = [NSString stringWithFormat:@"Pinned, %@, %@", row[@"title"], summary(row)];
        b.accessibilityHint = @"Touch and hold for options";
        if ([row[@"selected"] boolValue]) b.accessibilityTraits |= UIAccessibilityTraitSelected;
        CGFloat width = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ? MAX(200, self.tableView.bounds.size.width - 40) : [[UIFontMetrics defaultMetrics] scaledValueForValue:102];
        [b.widthAnchor constraintEqualToConstant:width].active = YES;
        [stack addArrangedSubview:b];
    }
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    if (!path.section) return [self shelf];
    NSDictionary *row = _rows[path.row];
    BOOL task = !row[@"key"];
    BOOL selected = [row[@"selected"] boolValue];
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *config = [UIListContentConfiguration cellConfiguration];
    BOOL large = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    config.textProperties.lineBreakMode = NSLineBreakByWordWrapping;
    config.secondaryTextProperties.lineBreakMode = NSLineBreakByWordWrapping;
    config.prefersSideBySideTextAndSecondaryText = NO;
    UIButton *disclosure = nil;
    config.text = row[@"title"];
    config.textProperties.font = [UIFont preferredFontForTextStyle:task ? UIFontTextStyleSubheadline : UIFontTextStyleHeadline];
    config.textProperties.numberOfLines = 0;
    BOOL compact = large && !task && [row[@"tasks"] count] && [row[@"preview"] length];
    NSString *detail = compact ? row[@"status"] : summary(row);
    config.secondaryText = detail;
    config.secondaryTextProperties.numberOfLines = UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory) ? 0 : 3;
    config.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    config.secondaryTextProperties.font = [UIFont preferredFontForTextStyle:task ? UIFontTextStyleFootnote : UIFontTextStyleSubheadline];
    config.textToSecondaryTextVerticalPadding = 3;
    if (large) {
        NSMutableParagraphStyle *words = [NSMutableParagraphStyle new];
        words.lineBreakMode = NSLineBreakByWordWrapping;
        words.lineBreakStrategy = NSLineBreakStrategyNone;
        words.hyphenationFactor = 0;
        words.usesDefaultHyphenation = NO;
        NSDictionary *style = @{NSParagraphStyleAttributeName:words};
        config.attributedText = [[NSAttributedString alloc] initWithString:row[@"title"] attributes:style];
        config.secondaryAttributedText = [[NSAttributedString alloc] initWithString:detail ?: @"" attributes:style];
    }
    if (task) {
        config.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(6, large ? 12 : 68, 6, 16);
        config.image = [UIImage systemImageNamed:[row[@"status"] isEqual:@"completed"] ? @"checkmark.circle" : @"circle"];
        config.imageProperties.tintColor = UIColor.secondaryLabelColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        config.image = large ? nil : avatar(row[@"key"], 46);
        config.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12, 16, 12, 12);
        if ([row[@"tasks"] count]) {
            UIAction *toggle = [self disclosure:row];
            UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
            [button setImage:toggle.image forState:UIControlStateNormal];
            [button addAction:toggle forControlEvents:UIControlEventTouchUpInside];
            button.frame = CGRectMake(0, 0, 44, 44);
            button.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", toggle.title, row[@"title"]];
            if (large) disclosure = button;
            else cell.accessoryView = button;
        }
    }
    if (disclosure) {
        UIListContentView *text = [[UIListContentView alloc] initWithConfiguration:config];
        text.isAccessibilityElement = YES;
        text.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", row[@"title"], detail];
        text.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
        cell.isAccessibilityElement = NO;
        UIView *v = cell.contentView;
        UIStackView *tools = [[UIStackView alloc] initWithArrangedSubviews:@[disclosure]];
        tools.distribution = UIStackViewDistributionFillEqually;
        if (compact) {
            // Only reveal the existing Blood preview, never fetch or open a thread.
            __weak OxiNavigator *owner = self;
            NSDictionary *source = _model;
            UIAction *show = [UIAction actionWithTitle:@"" image:[UIImage systemImageNamed:@"text.bubble"]
                identifier:nil handler:^(UIAction *action) {
                    OxiNavigator *page = owner;
                    if (!page || page->_model != source || page.navigationController.topViewController != page) return;
                    UIAlertController *preview = [UIAlertController alertControllerWithTitle:row[@"title"]
                        message:row[@"preview"] preferredStyle:UIAlertControllerStyleAlert];
                    [preview addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
                    [page presentViewController:preview animated:!UIAccessibilityIsReduceMotionEnabled() completion:nil];
                }];
            UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem primaryAction:show];
            button.accessibilityLabel = [@"Show preview, " stringByAppendingString:row[@"title"]];
            [tools addArrangedSubview:button];
        }
        text.translatesAutoresizingMaskIntoConstraints = tools.translatesAutoresizingMaskIntoConstraints = NO;
        [v addSubview:text];
        [v addSubview:tools];
        [NSLayoutConstraint activateConstraints:@[
            [text.leadingAnchor constraintEqualToAnchor:v.leadingAnchor],
            [text.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
            [text.topAnchor constraintEqualToAnchor:v.topAnchor],
            [text.bottomAnchor constraintEqualToAnchor:tools.topAnchor],
            [tools.heightAnchor constraintGreaterThanOrEqualToConstant:44],
            [tools.leadingAnchor constraintEqualToAnchor:v.leadingAnchor],
            [tools.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
            [tools.bottomAnchor constraintEqualToAnchor:v.bottomAnchor]
        ]];
    } else {
        cell.contentConfiguration = config;
    }
    cell.backgroundColor = selected ? UIColor.secondarySystemBackgroundColor : UIColor.systemBackgroundColor;
    cell.accessibilityTraits = task ? UIAccessibilityTraitStaticText : UIAccessibilityTraitButton;
    if (selected) cell.accessibilityTraits |= UIAccessibilityTraitSelected;
    cell.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", row[@"title"], summary(row)];
    return cell;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)table contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    if (!path.section || !_rows[path.row][@"key"]) return nil;
    UIMenu *menu = [self menuFor:_rows[path.row] pinned:NO];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggestions) { return menu; }];
}

- (NSIndexPath *)tableView:(UITableView *)table willSelectRowAtIndexPath:(NSIndexPath *)path {
    return path.section && _rows[path.row][@"key"] ? path : nil;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    if (path.section && _rows[path.row][@"key"]) [self apply:@"open" key:_rows[path.row][@"key"]];
}
@end
