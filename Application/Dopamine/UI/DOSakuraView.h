#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, DOSakuraPage) {
    DOSakuraPageWelcome, DOSakuraPageJailbreak, DOSakuraPageOverlay,
    DOSakuraPageSecurity
};

NS_ASSUME_NONNULL_BEGIN
@interface DOSakuraView : UIView
@property(nonatomic, readonly) UILabel *headline;
@property(nonatomic, readonly) UILabel *statusLabel;
@property(nonatomic, readonly) UILabel *badge;
@property(nonatomic, readonly) UIButton *primaryButton;
@property(nonatomic, readonly) UIButton *secondaryButton;
@property(nonatomic, readonly) UITextView *logView;
@property(nonatomic, readonly) UIActivityIndicatorView *activity;
- (instancetype)initWithPage:(DOSakuraPage)page;
@property(nonatomic, readonly) UILabel *announcementLabel;
- (void)setAnnouncement:(nullable NSString *)text;
- (void)setStatus:(NSString *)text error:(BOOL)error;
- (void)setBusy:(BOOL)busy;
+ (UIColor *)accentColor;
@end
NS_ASSUME_NONNULL_END
