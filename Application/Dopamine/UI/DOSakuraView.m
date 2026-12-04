#import "DOSakuraView.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

static UIColor *SKColor(CGFloat r, CGFloat g, CGFloat b) {
    return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1];
}

// EDG identity: black + silver, with EDG blue (#0053A0) as the only accent.
// Reference: EDG Blue #0053A0 / Silver #C0C0C0 / White / Black.
static UIColor *SKEDGSilver(void) { return SKColor(192, 192, 192); }
static UIColor *SKEDGInk(void)    { return SKColor(236, 238, 242); }
static UIColor *SKEDGMuted(void)  { return SKColor(138, 143, 152); }
static UIColor *SKEDGDanger(void) { return SKColor(226, 68, 82); }

// The EDG wordmark is angular: nested rotated squares carrying a silver chevron.
static void SKEDGMark(CGContextRef ctx, CGPoint center, CGFloat radius, CGFloat angle, CGFloat alpha) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, center.x, center.y);
    CGContextRotateCTM(ctx, angle);
    CGContextSetAlpha(ctx, alpha);

    UIBezierPath *outer = [UIBezierPath bezierPath];
    [outer moveToPoint:CGPointMake(0, -radius)];
    [outer addLineToPoint:CGPointMake(radius, 0)];
    [outer addLineToPoint:CGPointMake(0, radius)];
    [outer addLineToPoint:CGPointMake(-radius, 0)];
    [outer closePath];
    [SKColor(0, 83, 160) setFill];
    [outer fill];
    [SKEDGSilver() setStroke];
    outer.lineWidth = MAX(1.0, radius * 0.035);
    [outer stroke];

    UIBezierPath *inner = [UIBezierPath bezierPath];
    [inner moveToPoint:CGPointMake(0, -radius * 0.60)];
    [inner addLineToPoint:CGPointMake(radius * 0.60, 0)];
    [inner addLineToPoint:CGPointMake(0, radius * 0.60)];
    [inner addLineToPoint:CGPointMake(-radius * 0.60, 0)];
    [inner closePath];
    [[SKEDGInk() colorWithAlphaComponent:0.14] setFill];
    [inner fill];

    UIBezierPath *chevron = [UIBezierPath bezierPath];
    [chevron moveToPoint:CGPointMake(-radius * 0.38, radius * 0.17)];
    [chevron addLineToPoint:CGPointMake(0, -radius * 0.28)];
    [chevron addLineToPoint:CGPointMake(radius * 0.38, radius * 0.17)];
    chevron.lineWidth = MAX(1.6, radius * 0.150);
    chevron.lineJoinStyle = kCGLineJoinMiter;
    [SKEDGInk() setStroke];
    [chevron stroke];

    CGContextRestoreGState(ctx);
}

@interface SKBackdrop : UIView
@end

@implementation SKBackdrop

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[(id)SKColor(10, 11, 14).CGColor,
                        (id)SKColor(20, 22, 28).CGColor,
                        (id)SKColor(6, 7, 10).CGColor];
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, gradient, CGPointZero,
                                CGPointMake(rect.size.width, rect.size.height), 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);

    // Silver hairlines: angular EDG grid, kept away from the text column.
    [[SKEDGSilver() colorWithAlphaComponent:0.10] setStroke];
    for (int i = 1; i <= 4; i++) {
        CGFloat y = rect.size.height * 0.06 * i;
        UIBezierPath *line = [UIBezierPath bezierPath];
        [line moveToPoint:CGPointMake(rect.size.width * 0.55, y)];
        [line addLineToPoint:CGPointMake(rect.size.width, y - rect.size.width * 0.16)];
        line.lineWidth = 0.6;
        [line stroke];
    }

    // One EDG-blue wedge anchors the composition.
    UIBezierPath *wedge = [UIBezierPath bezierPath];
    [wedge moveToPoint:CGPointMake(rect.size.width, rect.size.height)];
    [wedge addLineToPoint:CGPointMake(rect.size.width, rect.size.height - 190)];
    [wedge addLineToPoint:CGPointMake(rect.size.width - 190, rect.size.height)];
    [wedge closePath];
    [[SKColor(0, 83, 160) colorWithAlphaComponent:0.16] setFill];
    [wedge fill];

    SKEDGMark(ctx, CGPointMake(rect.size.width - 54, 118), 26, 0.18, 0.75);
    SKEDGMark(ctx, CGPointMake(rect.size.width - 108, 158), 13, -0.30, 0.42);
    SKEDGMark(ctx, CGPointMake(24, rect.size.height - 176), 44, 0.22, 0.14);
}

@end

@interface SKEmblem : UIView
@end

@implementation SKEmblem

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat diameter = MIN(rect.size.width, rect.size.height) - 16;
    CGPoint c = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGRect circle = CGRectMake(c.x - diameter / 2, c.y - diameter / 2, diameter, diameter);

    [SKColor(14, 16, 20) setFill];
    [[UIBezierPath bezierPathWithOvalInRect:circle] fill];
    UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:circle];
    [[SKEDGSilver() colorWithAlphaComponent:0.35] setStroke];
    ring.lineWidth = 1;
    [ring stroke];

    // Metronome ticks: silver, longer every sixth step.
    for (int i = 0; i < 24; i++) {
        CGFloat a = i * M_PI * 2 / 24;
        CGFloat r0 = diameter * 0.5;
        CGFloat r1 = r0 + (i % 6 == 0 ? 7 : 3);
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, c.x, c.y);
        CGContextRotateCTM(ctx, a);
        [[SKEDGSilver() colorWithAlphaComponent:(i % 6 == 0 ? 0.50 : 0.20)] setFill];
        [[UIBezierPath bezierPathWithRect:CGRectMake(-0.5, -r1, 1, r1 - r0)] fill];
        CGContextRestoreGState(ctx);
    }

    SKEDGMark(ctx, c, diameter * 0.30, 0, 1);
}

@end

@interface DOSakuraView ()
@property(nonatomic, readwrite) UILabel *headline;
@property(nonatomic, readwrite) UILabel *statusLabel;
@property(nonatomic, readwrite) UILabel *badge;
@property(nonatomic, readwrite) UILabel *announcementLabel;
@property(nonatomic, readwrite) UIButton *primaryButton;
@property(nonatomic, readwrite) UIButton *secondaryButton;
@property(nonatomic, readwrite) UITextView *logView;
@property(nonatomic, readwrite) UIActivityIndicatorView *activity;
@end

@implementation DOSakuraView

+ (UIColor *)accentColor { return SKColor(0, 83, 160); }

- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[UIFont systemFontOfSize:size weight:weight] maximumPointSize:size * 1.4];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SKEDGInk();
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    return label;
}

- (UIButton *)button:(NSString *)title primary:(BOOL)primary {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = primary ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.tintedButtonConfiguration;
    config.title = title;
    config.baseBackgroundColor = primary ? self.class.accentColor : SKColor(28, 31, 38);
    config.baseForegroundColor = primary ? UIColor.whiteColor : SKEDGSilver();
    config.background.cornerRadius = 8;
    config.contentInsets = NSDirectionalEdgeInsetsMake(18, 22, 18, 22);
    button.configuration = config;
    button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:58].active = YES;
    return button;
}

- (instancetype)initWithPage:(DOSakuraPage)page {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.backgroundColor = SKColor(8, 9, 12);
    self.tintColor = self.class.accentColor;

    SKBackdrop *backdrop = [SKBackdrop new];
    backdrop.backgroundColor = UIColor.clearColor;
    backdrop.userInteractionEnabled = NO;
    backdrop.contentMode = UIViewContentModeRedraw;
    backdrop.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:backdrop];

    // Angular EDG wordmark instead of the previous floral brand mark.
    UILabel *brand = [self label:@"EDG" size:22 weight:UIFontWeightHeavy];
    brand.textAlignment = NSTextAlignmentLeft;
    brand.textColor = SKEDGInk();
    brand.accessibilityIdentifier = @"edg.brand";
    brand.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:brand];

    NSString *badge = page == DOSakuraPageWelcome ? @"●  待启动" :
        (page == DOSakuraPageJailbreak ? @"●  准备中" :
        (page == DOSakuraPageSecurity ? @"●  扫描中" : @"●  已就绪"));
    self.badge = [self label:badge size:11 weight:UIFontWeightMedium];
    self.badge.textColor = SKEDGSilver();
    self.badge.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:self.badge];

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.showsVerticalScrollIndicator = NO;
    [self addSubview:scroll];
    UIView *content = [UIView new];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:content];
    UIStackView *stack = [UIStackView new];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 16;
    [content addSubview:stack];

    SKEmblem *emblem = [SKEmblem new];
    emblem.backgroundColor = UIColor.clearColor;
    emblem.isAccessibilityElement = NO;
    emblem.translatesAutoresizingMaskIntoConstraints = NO;
    [emblem.heightAnchor constraintEqualToConstant:page == DOSakuraPageWelcome ? 180 : 125].active = YES;
    [stack addArrangedSubview:emblem];
    [stack setCustomSpacing:32 afterView:emblem];

    NSString *headline = page == DOSakuraPageJailbreak ? @"正在初始化" :
        (page == DOSakuraPageSecurity ? @"安全扫描" : @"悬浮控制");
    self.headline = [self label:headline size:26 weight:UIFontWeightSemibold];
    self.headline.hidden = page == DOSakuraPageWelcome;
    [stack addArrangedSubview:self.headline];
    [stack setCustomSpacing:24 afterView:self.headline];

    self.primaryButton = [self button:page == DOSakuraPageWelcome ? @"启动程序" : @"打开悬浮" primary:YES];
    self.primaryButton.accessibilityIdentifier = @"sakura.primary";
    self.primaryButton.hidden = page == DOSakuraPageJailbreak || page == DOSakuraPageSecurity;
    [stack addArrangedSubview:self.primaryButton];
    self.secondaryButton = [self button:@"隐藏悬浮" primary:NO];
    self.secondaryButton.accessibilityIdentifier = @"sakura.secondary";
    self.secondaryButton.hidden = page != DOSakuraPageOverlay;
    [stack addArrangedSubview:self.secondaryButton];

    self.activity = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.activity.color = self.class.accentColor;
    self.activity.hidesWhenStopped = YES;
    self.activity.hidden = YES;
    [stack addArrangedSubview:self.activity];

    NSString *status = page == DOSakuraPageWelcome ? @"" :
        (page == DOSakuraPageJailbreak ? @"正在检查设备…" :
        (page == DOSakuraPageSecurity ? @"正在检查运行环境…" : @"悬浮尚未开启"));
    self.statusLabel = [self label:status size:12 weight:UIFontWeightRegular];
    self.statusLabel.textColor = SKEDGMuted();
    self.statusLabel.hidden = page == DOSakuraPageWelcome;
    self.statusLabel.accessibilityIdentifier = @"sakura.status";
    self.statusLabel.accessibilityTraits |= UIAccessibilityTraitUpdatesFrequently;
    [stack addArrangedSubview:self.statusLabel];

    self.logView = [UITextView new];
    self.logView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.logView.textColor = SKColor(200, 205, 212);
    self.logView.backgroundColor = UIColor.clearColor;
    self.logView.editable = NO;
    self.logView.textContainerInset = UIEdgeInsetsZero;
    self.logView.hidden = page != DOSakuraPageSecurity;
    self.logView.translatesAutoresizingMaskIntoConstraints = NO;
    NSLayoutConstraint *logHeight = [self.logView.heightAnchor constraintEqualToConstant:112];
    logHeight.priority = 999;
    logHeight.active = YES;
    [stack addArrangedSubview:self.logView];

    NSLayoutConstraint *contentHeight = [content.heightAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.heightAnchor];
    contentHeight.priority = UILayoutPriorityDefaultLow;
    NSLayoutConstraint *width = [stack.widthAnchor constraintEqualToAnchor:content.widthAnchor constant:-48];
    width.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [backdrop.leadingAnchor constraintEqualToAnchor:self.leadingAnchor], [backdrop.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [backdrop.topAnchor constraintEqualToAnchor:self.topAnchor], [backdrop.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [brand.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:28],
        [brand.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:18],
        [self.badge.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-28],
        [self.badge.centerYAnchor constraintEqualToAnchor:brand.centerYAnchor],
        [self.badge.leadingAnchor constraintGreaterThanOrEqualToAnchor:brand.trailingAnchor constant:12],
        [scroll.topAnchor constraintEqualToAnchor:brand.bottomAnchor constant:12],
        [scroll.bottomAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.bottomAnchor constant:-24],
        [scroll.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor],
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
        [content.heightAnchor constraintGreaterThanOrEqualToAnchor:scroll.frameLayoutGuide.heightAnchor], contentHeight,
        [stack.centerXAnchor constraintEqualToAnchor:content.centerXAnchor], [stack.centerYAnchor constraintEqualToAnchor:content.centerYAnchor],
        [stack.topAnchor constraintGreaterThanOrEqualToAnchor:content.topAnchor constant:14],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:content.bottomAnchor constant:-14],
        width, [stack.widthAnchor constraintLessThanOrEqualToConstant:430],
    ]];
    return self;
}

- (void)setAnnouncement:(nullable NSString *)text {
    if (!text.length) {
        self.announcementLabel.hidden = YES;
        self.announcementLabel.text = nil;
        return;
    }
    if (!self.announcementLabel) {
        UILabel *label = [self label:text size:12 weight:UIFontWeightMedium];
        label.numberOfLines = 0;
        label.textColor = [UIColor colorWithRed:0.98 green:0.85 blue:0.35 alpha:1.0];
        label.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
        label.layer.cornerRadius = 8;
        label.layer.masksToBounds = YES;
        label.textAlignment = NSTextAlignmentLeft;
        label.accessibilityIdentifier = @"edg.announcement";
        self.announcementLabel = label;

        UIView *host = self.statusLabel.superview;
        if ([host isKindOfClass:UIStackView.class]) {
            UIStackView *stack = (UIStackView *)host;
            NSUInteger idx = [stack.arrangedSubviews indexOfObject:self.statusLabel];
            if (idx == NSNotFound) idx = 0;
            [stack insertArrangedSubview:label atIndex:idx];
        } else if (host) {
            [host addSubview:label];
        }
    } else {
        self.announcementLabel.text = text;
        self.announcementLabel.hidden = NO;
    }
}

- (void)setStatus:(NSString *)text error:(BOOL)error {
    self.statusLabel.text = text;
    self.statusLabel.hidden = text.length == 0;
    self.statusLabel.textColor = error ? SKEDGDanger() : SKEDGMuted();
}

- (void)setBusy:(BOOL)busy {
    self.activity.hidden = !busy;
    if (busy) [self.activity startAnimating]; else [self.activity stopAnimating];
    self.primaryButton.enabled = !busy;
}

@end
