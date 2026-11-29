#import "DOSakuraView.h"
#import <QuartzCore/QuartzCore.h>

static UIColor *SKColor(CGFloat r, CGFloat g, CGFloat b) {
    return [UIColor colorWithRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:1];
}

// Five notched petals, drawn as vectors at every device scale.
static void SKFlower(CGContextRef ctx, CGPoint center, CGFloat radius, CGFloat angle, CGFloat alpha) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, center.x, center.y);
    CGContextRotateCTM(ctx, angle);
    CGContextSetAlpha(ctx, alpha);
    for (int i = 0; i < 5; i++) {
        CGContextSaveGState(ctx);
        CGContextRotateCTM(ctx, i * M_PI * 2 / 5);
        UIBezierPath *petal = [UIBezierPath bezierPath];
        [petal moveToPoint:CGPointZero];
        [petal addCurveToPoint:CGPointMake(-radius * .15, -radius)
                controlPoint1:CGPointMake(-radius * .72, -radius * .42)
                controlPoint2:CGPointMake(-radius * .52, -radius * 1.12)];
        [petal addLineToPoint:CGPointMake(0, -radius * .83)];
        [petal addLineToPoint:CGPointMake(radius * .15, -radius)];
        [petal addCurveToPoint:CGPointZero
                controlPoint1:CGPointMake(radius * .52, -radius * 1.12)
                controlPoint2:CGPointMake(radius * .72, -radius * .42)];
        [SKColor(249, 177 + i * 4, 198 + i * 3) setFill];
        [petal fill];
        [SKColor(232, 140, 172) setStroke];
        petal.lineWidth = .7;
        [petal stroke];
        CGContextRestoreGState(ctx);
    }
    [SKColor(255, 244, 225) setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-radius * .14, -radius * .14, radius * .28, radius * .28)] fill];
    [SKColor(194, 110, 142) setFill];
    for (int i = 0; i < 5; i++) {
        CGFloat a = i * M_PI * 2 / 5;
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(cos(a) * radius * .20 - 1.5, sin(a) * radius * .20 - 1.5, 3, 3)] fill];
    }
    CGContextRestoreGState(ctx);
}

@interface SKBackdrop : UIView
@end
@implementation SKBackdrop
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[(id)SKColor(255, 247, 250).CGColor, (id)SKColor(252, 230, 239).CGColor, (id)SKColor(255, 249, 246).CGColor];
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(rect.size.width, rect.size.height), 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
    // A quiet branch in the upper corner; scattered petals leave text unobstructed.
    UIBezierPath *branch = [UIBezierPath bezierPath];
    [branch moveToPoint:CGPointMake(rect.size.width + 10, 145)];
    [branch addCurveToPoint:CGPointMake(rect.size.width - 90, 215)
             controlPoint1:CGPointMake(rect.size.width - 60, 150)
             controlPoint2:CGPointMake(rect.size.width - 28, 200)];
    [SKColor(222, 174, 190) setStroke];
    branch.lineWidth = 1.5;
    [branch stroke];
    SKFlower(ctx, CGPointMake(rect.size.width - 28, 171), 19, .4, .65);
    SKFlower(ctx, CGPointMake(rect.size.width - 69, 201), 14, -.2, .50);
    SKFlower(ctx, CGPointMake(12, rect.size.height - 155), 40, .4, .24);
    for (int i = 0; i < 12; i++) {
        CGFloat x = ((i * 83 + 19) % 367) / 367.0 * rect.size.width;
        CGFloat y = ((i * 151 + 51) % 827) / 827.0 * rect.size.height;
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, x, y);
        CGContextRotateCTM(ctx, i * .71);
        [[SKColor(230, 160, 185) colorWithAlphaComponent:.22] setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2, -5, 4, 10)] fill];
        CGContextRestoreGState(ctx);
    }
}
@end

@interface SKBlossom : UIView
@end
@implementation SKBlossom
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat diameter = MIN(rect.size.width, rect.size.height) - 16;
    CGPoint c = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGRect circle = CGRectMake(c.x - diameter/2, c.y - diameter/2, diameter, diameter);
    [[UIColor.whiteColor colorWithAlphaComponent:.65] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:circle] fill];
    [[SKColor(224, 157, 183) colorWithAlphaComponent:.32] setStroke];
    UIBezierPath *orbit = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(circle, -7, -7)];
    orbit.lineWidth = 1;
    [orbit stroke];
    SKFlower(ctx, c, diameter * .32, -.15, 1);
    SKFlower(ctx, CGPointMake(c.x + diameter * .36, c.y - diameter * .30), diameter * .09, .3, 1);
    [SKColor(212, 131, 163) setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - diameter * .46, c.y + diameter * .20, 5, 5)] fill];
}
@end

@interface DOSakuraView ()
@property(nonatomic, readwrite) UILabel *headline;
@property(nonatomic, readwrite) UILabel *statusLabel;
@property(nonatomic, readwrite) UILabel *badge;
@property(nonatomic, readwrite) UIButton *primaryButton;
@property(nonatomic, readwrite) UIButton *secondaryButton;
@property(nonatomic, readwrite) UITextView *logView;
@property(nonatomic, readwrite) UIActivityIndicatorView *activity;
@end

@implementation DOSakuraView
+ (UIColor *)accentColor { return SKColor(183, 65, 114); }

- (UILabel *)label:(NSString *)text size:(CGFloat)size weight:(UIFontWeight)weight {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[UIFont systemFontOfSize:size weight:weight] maximumPointSize:size * 1.4];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = SKColor(87, 49, 67);
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    return label;
}

- (UIButton *)button:(NSString *)title primary:(BOOL)primary {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *config = primary ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.tintedButtonConfiguration;
    config.title = title;
    config.baseBackgroundColor = primary ? self.class.accentColor : SKColor(244, 209, 224);
    config.baseForegroundColor = primary ? UIColor.whiteColor : self.class.accentColor;
    config.background.cornerRadius = 22;
    config.contentInsets = NSDirectionalEdgeInsetsMake(18, 22, 18, 22);
    button.configuration = config;
    button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:58].active = YES;
    return button;
}

- (instancetype)initWithPage:(DOSakuraPage)page {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    self.backgroundColor = SKColor(255, 247, 250);
    self.tintColor = self.class.accentColor;
    SKBackdrop *backdrop = [SKBackdrop new];
    backdrop.backgroundColor = UIColor.clearColor;
    backdrop.userInteractionEnabled = NO;
    backdrop.contentMode = UIViewContentModeRedraw;
    backdrop.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:backdrop];

    UILabel *brand = [self label:@"樱" size:22 weight:UIFontWeightSemibold];
    brand.textAlignment = NSTextAlignmentLeft;
    brand.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:brand];
    NSString *badge = page == DOSakuraPageWelcome ? @"●  待启动" :
        (page == DOSakuraPageJailbreak ? @"●  准备中" :
        (page == DOSakuraPageSecurity ? @"●  扫描中" : @"●  已越狱"));
    self.badge = [self label:badge size:11 weight:UIFontWeightMedium];
    self.badge.textColor = self.class.accentColor;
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

    SKBlossom *blossom = [SKBlossom new];
    blossom.backgroundColor = UIColor.clearColor;
    blossom.isAccessibilityElement = NO;
    blossom.translatesAutoresizingMaskIntoConstraints = NO;
    [blossom.heightAnchor constraintEqualToConstant:page == DOSakuraPageWelcome ? 180 : 125].active = YES;
    [stack addArrangedSubview:blossom];
    [stack setCustomSpacing:32 afterView:blossom];
    NSString *headline = page == DOSakuraPageJailbreak ? @"正在越狱" :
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
    self.statusLabel.textColor = SKColor(133, 95, 111);
    self.statusLabel.hidden = page == DOSakuraPageWelcome;
    self.statusLabel.accessibilityIdentifier = @"sakura.status";
    self.statusLabel.accessibilityTraits |= UIAccessibilityTraitUpdatesFrequently;
    [stack addArrangedSubview:self.statusLabel];
    self.logView = [UITextView new];
    self.logView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.logView.textColor = SKColor(107, 69, 87);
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
- (void)setStatus:(NSString *)text error:(BOOL)error {
    self.statusLabel.text = text;
    self.statusLabel.hidden = text.length == 0;
    self.statusLabel.textColor = error ? SKColor(167, 40, 74) : SKColor(133, 95, 111);
}
- (void)setBusy:(BOOL)busy {
    self.activity.hidden = !busy;
    if (busy) [self.activity startAnimating]; else [self.activity stopAnimating];
    self.primaryButton.enabled = !busy;
}
@end
