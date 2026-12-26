#import <QuartzCore/QuartzCore.h>
#import "Artwork.h"
#import "Controls.h"
#import "Oxi.h"

@interface OxiLine : NSObject
@property(nonatomic, copy) NSString *label, *note, *identifier, *icon;
@property(nonatomic) uint64_t destination, style;
@end
@implementation OxiLine
@end

// UIKit owns native objects. The callback is synchronous and borrows no bytes after return.
static NSString *pendingDisplay;
void oxi_display_utf8(const char *json) {
    pendingDisplay = json ? [[NSString alloc] initWithUTF8String:json] : nil;
}

NSDictionary *copyDisplay(void) {
    NSCAssert(NSThread.isMainThread, @"Main thread required");
    pendingDisplay = nil;
    BOOL ok = oxi_snapshot();
    uint64_t trap = blood_last_trap_code();
    NSData *bytes = [pendingDisplay dataUsingEncoding:NSUTF8StringEncoding];
    pendingDisplay = nil;
    if (!ok || trap || !bytes) return nil;
    id data = [NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil];
    if (![data isKindOfClass:NSDictionary.class] || ![data[@"v"] isEqual:@1]) return nil;
    return data;
}

NSDictionary *navigationResult(NSDictionary *input) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:input options:0 error:nil];
    pendingDisplay = nil;
    BOOL ok = json && oxi_navigate(json.bytes, json.length);
    uint64_t trap = blood_last_trap_code();
    NSData *copy = [pendingDisplay dataUsingEncoding:NSUTF8StringEncoding];
    pendingDisplay = nil;
    if (!ok || trap || !copy) return nil;
    return [NSJSONSerialization JSONObjectWithData:copy options:0 error:nil];
}

// UIKit handles typesetting and reflow. Blood supplies line roles and content.
static UITableViewCell *codeLine(OxiLine *row, BOOL large) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    NSArray *numbers = [row.note componentsSeparatedByString:@"|"];
    BOOL add = row.style == 11, remove = row.style == 12, hunk = row.style == 13;
    NSString *sign = add ? @"+" : remove ? @"−" : @" ";
    NSString *old = numbers.firstObject, *next = numbers.lastObject;
    NSString *gutter = [NSString stringWithFormat:@"%@%@ %@%@ %@",
        old.length < 3 ? [@"   " substringFromIndex:old.length] : @"", old,
        next.length < 3 ? [@"   " substringFromIndex:next.length] : @"", next, sign];
    UILabel *left = [UILabel new], *code = [UILabel new];
    UIFont *font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleFootnote]
        scaledFontForFont:[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular]];
    left.font = code.font = font;
    left.adjustsFontForContentSizeCategory = code.adjustsFontForContentSizeCategory = YES;
    left.text = gutter;
    left.textColor = UIColor.secondaryLabelColor;
    [left setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [left setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    code.tag = 8126;
    code.text = row.label.length ? row.label : @" ";
    UIView *source = code;
    if (large) {
        // Use native space and hyphen boundaries before falling back to
        // grapheme breaks for an oversized token. Never edit the literal.
        code.numberOfLines = 0;
        code.lineBreakMode = NSLineBreakByWordWrapping;
        code.lineBreakStrategy = NSLineBreakStrategyNone;
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.lineBreakMode = code.lineBreakMode;
        paragraph.lineBreakStrategy = code.lineBreakStrategy;
        paragraph.usesDefaultHyphenation = NO;
        paragraph.hyphenationFactor = 0;
        code.attributedText = [[NSAttributedString alloc] initWithString:code.text
            attributes:@{NSParagraphStyleAttributeName:paragraph}];
        [code setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [code setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    } else {
        UIScrollView *strip = [UIScrollView new];
        strip.alwaysBounceVertical = NO;
        code.translatesAutoresizingMaskIntoConstraints = NO;
        [strip addSubview:code];
        UILayoutGuide *content = strip.contentLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [code.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
            [code.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
            [code.topAnchor constraintEqualToAnchor:content.topAnchor],
            [code.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
            [code.heightAnchor constraintEqualToAnchor:strip.frameLayoutGuide.heightAnchor]
        ]];
        [code setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [code setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
        source = strip;
    }
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:hunk ? @[source] : @[left, source]];
    stack.axis = large ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    stack.alignment = large ? UIStackViewAlignmentFill : UIStackViewAlignmentTop;
    stack.spacing = large ? 2 : 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:stack];
    UIView *v = cell.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-10],
        [stack.topAnchor constraintEqualToAnchor:v.topAnchor constant:5],
        [stack.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-5]
    ]];
    UIColor *tint = add ? UIColor.systemGreenColor : remove ? UIColor.systemRedColor : UIColor.systemBlueColor;
    if (add || remove || hunk) cell.backgroundColor = [tint colorWithAlphaComponent:0.12];
    cell.separatorInset = UIEdgeInsetsMake(0, 10000, 0, 0);
    cell.accessibilityIdentifier = row.identifier;
    // One focus stop for the gutter and its source line.
    cell.isAccessibilityElement = YES;
    NSMutableArray *spoken = [NSMutableArray arrayWithObject:
        add ? @"Added" : remove ? @"Removed" : hunk ? @"Hunk" : @"Context"];
    if (old.length) [spoken addObject:[@"old line " stringByAppendingString:old]];
    if (next.length) [spoken addObject:[@"new line " stringByAppendingString:next]];
    [spoken addObject:code.text];
    cell.accessibilityLabel = [spoken componentsJoinedByString:@", "];
    cell.accessibilityTraits = UIAccessibilityTraitStaticText;
    return cell;
}

static UITableViewCell *sentMessage(OxiLine *row) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.backgroundConfiguration = [UIBackgroundConfiguration clearConfiguration];
    UILabel *speaker = [UILabel new], *message = [UILabel new];
    speaker.text = row.label;
    speaker.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    speaker.textColor = UIColor.secondaryLabelColor;
    speaker.textAlignment = NSTextAlignmentRight;
    message.text = row.note;
    message.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    speaker.adjustsFontForContentSizeCategory = message.adjustsFontForContentSizeCategory = YES;
    speaker.numberOfLines = message.numberOfLines = 0;
    UIStackView *bubble = [[UIStackView alloc] initWithArrangedSubviews:@[speaker, message]];
    bubble.axis = UILayoutConstraintAxisVertical;
    bubble.spacing = 4;
    bubble.layoutMarginsRelativeArrangement = YES;
    bubble.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, 15, 12, 15);
    bubble.backgroundColor = UIColor.tertiarySystemFillColor;
    bubble.layer.cornerRadius = 17;
    bubble.layer.cornerCurve = kCACornerCurveContinuous;
    bubble.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *v = cell.contentView;
    [v addSubview:bubble];
    [NSLayoutConstraint activateConstraints:@[
        [bubble.widthAnchor constraintLessThanOrEqualToAnchor:v.widthAnchor multiplier:0.87],
        [bubble.trailingAnchor constraintEqualToAnchor:v.trailingAnchor],
        [bubble.topAnchor constraintEqualToAnchor:v.topAnchor constant:2],
        [bubble.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-2],
        [v.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    cell.accessibilityIdentifier = row.identifier;
    cell.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", row.label, row.note];
    cell.accessibilityTraits = UIAccessibilityTraitStaticText;
    return cell;
}

@implementation OxiPage {
    NSMutableArray<NSMutableArray<OxiLine *> *> *_groups;
    uint64_t _action;
    OxiArtwork *_art;
    NSString *_footer;
    NSString *_draftKey;
    UIStackView *_composer;
    UITextView *_editor;
    UIButton *_done;
    UILabel *_placeholder;
    NSLayoutConstraint *_hintHeight;
}

- (instancetype)initWithStyle:(UITableViewStyle)style {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:style];
    }
    return self;
}

+ (instancetype)pageForRoute:(uint64_t)route {
    if (route == 2) return [OxiNavigator browser];
    NSAssert(NSThread.isMainThread, @"Main thread required");
    OxiPage *page = [[self alloc] initWithStyle:UITableViewStyleInsetGrouped];
    page->_groups = [NSMutableArray array];
    pendingDisplay = nil;
    BOOL mounted = oxi_mount((uintptr_t)(__bridge void *)page, route);
    uint64_t trap = blood_last_trap_code();
    pendingDisplay = nil;
    if (trap || !mounted || !page->_groups.count) return nil;
    return page;
}

- (void)showImage:(NSString *)name frames:(NSString *)frames offset:(uint64_t)x duration:(uint64_t)ms {
    _art = [[OxiArtwork alloc] initWithImageName:name frames:frames offset:x duration:ms];
}

- (void)setHost:(NSString *)name access:(NSString *)access draftKey:(NSString *)key {
    self.navigationItem.prompt = access;
    UILabel *title = [UILabel new], *host = [UILabel new];
    title.text = self.title;
    host.text = name;
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    host.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    host.textColor = UIColor.secondaryLabelColor;
    title.textAlignment = host.textAlignment = NSTextAlignmentCenter;
    UIStackView *heading = [[UIStackView alloc] initWithArrangedSubviews:@[title, host]];
    heading.axis = UILayoutConstraintAxisVertical;
    heading.isAccessibilityElement = YES;
    heading.accessibilityTraits = UIAccessibilityTraitHeader;
    heading.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@", self.title, name, access];
    if (title.font.lineHeight + host.font.lineHeight > 43) {
        // Match compact system bar metrics and expose both lines to the large content viewer.
        host.font = [UIFont systemFontOfSize:12];
        title.font = [UIFont boldSystemFontOfSize:17];
        heading.showsLargeContentViewer = YES;
        heading.largeContentTitle = heading.accessibilityLabel;
        [heading addInteraction:[[UILargeContentViewerInteraction alloc] initWithDelegate:nil]];
    }
    self.navigationItem.titleView = heading;
    _draftKey = [key copy];
}

// The immutable Blood page owns one editor. No defaults, restoration or send path.
- (void)installComposer {
    UILabel *notice = [UILabel new];
    notice.text = _footer;
    notice.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    notice.adjustsFontForContentSizeCategory = YES;
    notice.textColor = UIColor.secondaryLabelColor;
    notice.numberOfLines = 0;
    _editor = [UITextView new];
    _placeholder = [UILabel new];
    _placeholder.tag = 8125;
    _placeholder.text = @"Write a local draft";
    _placeholder.textColor = UIColor.secondaryLabelColor;
    _placeholder.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCallout];
    _placeholder.adjustsFontForContentSizeCategory = YES;
    _placeholder.numberOfLines = 0;
    _placeholder.userInteractionEnabled = NO;
    _placeholder.isAccessibilityElement = NO;
    _placeholder.translatesAutoresizingMaskIntoConstraints = NO;
    _editor.accessibilityLabel = _footer;
    _editor.accessibilityHint = _placeholder.text;
    _editor.accessibilityIdentifier = @"local-draft";
    _editor.tag = 8124;
    _editor.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _editor.adjustsFontForContentSizeCategory = YES;
    _editor.autocorrectionType = UITextAutocorrectionTypeNo;
    _editor.spellCheckingType = UITextSpellCheckingTypeNo;
    _editor.backgroundColor = UIColor.tertiarySystemFillColor;
    _editor.layer.cornerRadius = 12;
    _editor.textContainerInset = UIEdgeInsetsMake(8, 7, 8, 7);
    [_editor addSubview:_placeholder];
    UILayoutGuide *frame = _editor.frameLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_placeholder.leadingAnchor constraintEqualToAnchor:frame.leadingAnchor constant:12],
        [_placeholder.trailingAnchor constraintEqualToAnchor:frame.trailingAnchor constant:-12],
        [_placeholder.centerYAnchor constraintEqualToAnchor:frame.centerYAnchor],
        [_editor.heightAnchor constraintGreaterThanOrEqualToConstant:ceil(MAX(50, _editor.font.lineHeight + 18))]
    ]];
    _hintHeight = [_editor.heightAnchor constraintGreaterThanOrEqualToAnchor:_placeholder.heightAnchor constant:16];
    _hintHeight.active = YES;
    NSLayoutConstraint *compact = [_editor.heightAnchor constraintEqualToConstant:50];
    compact.priority = UILayoutPriorityDefaultLow;
    compact.active = YES;
    _done = [UIButton buttonWithType:UIButtonTypeSystem];
    [_done setImage:[UIImage systemImageNamed:@"keyboard.chevron.compact.down"] forState:UIControlStateNormal];
    _done.accessibilityLabel = @"Dismiss keyboard";
    [_done addTarget:self action:@selector(closeKeyboard) forControlEvents:UIControlEventTouchUpInside];
    NSLayoutConstraint *tapWidth = [_done.widthAnchor constraintEqualToConstant:44];
    tapWidth.priority = UILayoutPriorityDefaultHigh;
    tapWidth.active = YES;
    _done.hidden = YES;
    for (NSNotificationName name in @[UITextViewTextDidBeginEditingNotification, UITextViewTextDidEndEditingNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(editingChanged:) name:name object:_editor];
    }
    UIStackView *input = [[UIStackView alloc] initWithArrangedSubviews:@[_editor, _done]];
    input.spacing = 4;
    _composer = [[UIStackView alloc] initWithArrangedSubviews:@[notice, input]];
    _composer.axis = UILayoutConstraintAxisVertical;
    _composer.spacing = 6;
    _composer.layoutMarginsRelativeArrangement = YES;
    _composer.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(9, 12, 10, 12);
    _composer.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    _composer.layer.cornerRadius = 18;
    _composer.layer.cornerCurve = kCACornerCurveContinuous;
    _composer.layer.shadowOpacity = 0.10;
    _composer.layer.shadowRadius = 8;
    _composer.layer.shadowOffset = CGSizeMake(0, 2);
    _composer.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    UIView *container = self.view;
    [container addSubview:_composer];
    [NSLayoutConstraint activateConstraints:@[
        [_composer.leadingAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.leadingAnchor constant:12],
        [_composer.trailingAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.trailingAnchor constant:-12],
        [_composer.bottomAnchor constraintEqualToAnchor:container.keyboardLayoutGuide.topAnchor constant:-6]
    ]];
}

- (void)editingChanged:(NSNotification *)event {
    _done.hidden = [event.name isEqual:UITextViewTextDidEndEditingNotification];
    _placeholder.hidden = !_done.hidden || _editor.text.length > 0;
    _hintHeight.active = !_placeholder.hidden;
}

- (void)closeKeyboard { [_editor resignFirstResponder]; }

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self closeKeyboard];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_composer) {
        // Let a downward drag cross the composer before it reaches the keyboard.
        CGFloat padding = ceil(_composer.bounds.size.height) + 12;
        if (self.view.keyboardLayoutGuide.keyboardDismissPadding != padding)
            self.view.keyboardLayoutGuide.keyboardDismissPadding = padding;
    }
    if (!_art) return;
    CGSize size = self.tableView.bounds.size;
    CGRect bounds = CGRectMake(0, 0, size.width, MIN(310, size.height * 0.5));
    if (self.tableView.tableHeaderView != _art || !CGSizeEqualToSize(_art.bounds.size, bounds.size)) {
        _art.frame = bounds;
        self.tableView.tableHeaderView = _art;
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_art stop];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    // Give the transcript a real viewport. Neither the keyboard nor the composer
    // overlays rows, even during an interactive drag or a navigation transition.
    self.view.backgroundColor = _tableView.backgroundColor;
    _tableView.translatesAutoresizingMaskIntoConstraints = NO;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [self.view addSubview:_tableView];
    if (_draftKey.length) {
        [self installComposer];
        _tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    }
    // Keep transcript and detail rows below the host subtitle. Detail tables
    // retain UIKit's automatic bottom inset and grouped section spacing.
    BOOL protectHeader = _composer || self.navigationItem.titleView != nil;
    if (protectHeader) _tableView.clipsToBounds = YES;
    [NSLayoutConstraint activateConstraints:@[
        [_tableView.topAnchor constraintEqualToAnchor:(protectHeader ? self.view.safeAreaLayoutGuide.topAnchor : self.view.topAnchor)],
        [_tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_tableView.bottomAnchor constraintEqualToAnchor:(_composer ? _composer.topAnchor : self.view.bottomAnchor)
                                               constant:_composer ? -6 : 0]
    ]];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.tableView.cellLayoutMarginsFollowReadableWidth = YES;
    self.tableView.sectionHeaderHeight = 8;
    self.tableView.sectionFooterHeight = 8;
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
}

- (void)setFooter:(NSString *)label {
    _footer = [label copy];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return !_draftKey.length && section + 1 == _groups.count ? _footer : nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return !_draftKey.length && _footer && section + 1 == _groups.count ? UITableViewAutomaticDimension : 6;
}

- (BOOL)addText:(NSString *)label note:(NSString *)note identifier:(NSString *)identifier
        section:(BOOL)section destination:(uint64_t)destination icon:(NSString *)icon style:(uint64_t)style {
    if (!identifier.length || (!label.length && !note.length)) return NO;
    OxiLine *line = [OxiLine new];
    line.icon = icon;
    line.style = style;
    line.label = label;
    line.note = note;
    line.identifier = identifier;
    line.destination = destination;
    if (section || !_groups.count) [_groups addObject:[NSMutableArray array]];
    [_groups.lastObject addObject:line];
    return YES;
}

- (void)setAction:(NSString *)label destination:(uint64_t)destination {
    _action = destination;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:label style:UIBarButtonItemStylePlain target:self action:@selector(activate)];
}

- (void)activate { [self openRoute:_action]; }

- (void)openRoute:(uint64_t)route {
    if (!route || self.navigationController.topViewController != self) return;
    OxiPage *next = [OxiPage pageForRoute:route];
    if (next) [self.navigationController pushViewController:next animated:UIView.areAnimationsEnabled && !UIAccessibilityIsReduceMotionEnabled()];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return _groups.count; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _groups[section].count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    OxiLine *line = _groups[path.section][path.row];
    if (line.style >= 10) return codeLine(line, UIContentSizeCategoryIsAccessibilityCategory(tableView.traitCollection.preferredContentSizeCategory));
    if (line.style == 2) return sentMessage(line);
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"line"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"line"];
        [cell.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    }
    UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
    content.text = line.label;
    content.secondaryText = line.note;
    content.textProperties.numberOfLines = 0;
    content.secondaryTextProperties.numberOfLines = 0;
    content.textProperties.lineBreakMode = NSLineBreakByWordWrapping;
    content.secondaryTextProperties.lineBreakMode = NSLineBreakByWordWrapping;
    content.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    content.secondaryTextProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    BOOL message = line.style == 1;
    if (message) {
        content.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        content.textProperties.color = UIColor.secondaryLabelColor;
        content.secondaryTextProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        content.secondaryTextProperties.color = UIColor.labelColor;
        content.textToSecondaryTextVerticalPadding = 5;
    }
    if (line.style == 1) {
        UIImage *mark = [UIImage imageNamed:@"header.png"];
        if (mark) {
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24, 24)];
            content.image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                CGContextSetInterpolationQuality(ctx.CGContext, kCGInterpolationNone);
                [mark drawInRect:CGRectMake(0, 0, 24, 24)];
            }];
            content.imageProperties.cornerRadius = 5;
        }
    } else if (line.icon.length) {
        content.image = [UIImage systemImageNamed:line.icon];
        content.imageProperties.tintColor = line.style == 3 ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
    }
    if (line.style == 3) content.textProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    cell.backgroundConfiguration = line.style == 1 ? [UIBackgroundConfiguration clearConfiguration]
                                                  : [UIBackgroundConfiguration listGroupedCellConfiguration];
    cell.contentConfiguration = content;
    cell.accessoryType = line.destination ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    cell.selectionStyle = line.destination ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    cell.isAccessibilityElement = YES;
    cell.accessibilityIdentifier = line.identifier;
    cell.accessibilityLabel = line.note.length ? [NSString stringWithFormat:@"%@, %@", line.label, line.note] : line.label;
    if ([line.identifier hasPrefix:@"counts-"]) {
        // Speak signs even with VoiceOver punctuation disabled.
        NSString *counts = [line.label stringByReplacingOccurrencesOfString:@"+" withString:@"Added "];
        cell.accessibilityLabel = [counts stringByReplacingOccurrencesOfString:@"−" withString:@"removed "];
    }
    cell.accessibilityHint = line.destination ? @"Opens details" : nil;
    cell.accessibilityTraits = line.destination ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    return cell;
}

- (NSIndexPath *)tableView:(UITableView *)tableView willSelectRowAtIndexPath:(NSIndexPath *)path {
    return _groups[path.section][path.row].destination ? path : nil;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:NO];
    [self openRoute:_groups[path.section][path.row].destination];
}
@end
