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

@implementation OxiPage {
    NSMutableArray<NSMutableArray<OxiLine *> *> *_groups;
    uint64_t _action;
    OxiArtwork *_art;
    NSString *_footer;
}

+ (instancetype)pageForRoute:(uint64_t)route {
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

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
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
    return section + 1 == _groups.count ? _footer : nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return _footer && section + 1 == _groups.count ? UITableViewAutomaticDimension : 6;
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
    BOOL message = line.style == 1 || line.style == 2;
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
    cell.accessibilityIdentifier = line.identifier;
    cell.accessibilityLabel = line.note.length ? [NSString stringWithFormat:@"%@, %@", line.label, line.note] : line.label;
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
