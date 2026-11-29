#import <UIKit/UIKit.h>
#import "DOSakuraView.h"
#import "DOSakuraRoute.h"
#include <assert.h>
@interface SKPreviewController : UIViewController
@end
@implementation SKPreviewController
- (void)loadView {
    NSString *mode = NSProcessInfo.processInfo.environment[@"SAKURA_PREVIEW_PAGE"] ?: @"0";
    DOSakuraPage page = (DOSakuraPage)mode.integerValue;
    DOSakuraView *view = [[DOSakuraView alloc] initWithPage:page];
    self.view = view;
    if (page == DOSakuraPageJailbreak) {
        [view setBusy:YES];
        view.badge.text = @"●  准备中";
        [view setStatus:@"正在准备环境…" error:NO];
        view.logView.text = @"界面预览 · 以下为示例日志\n检查设备支持状态\n准备运行环境\n等待下一阶段";
    }
}
@end
@interface SKPreviewDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic) UIWindow *window;
@end
static void ValidateLayout(UIView *view) {
    assert(!view.hasAmbiguousLayout);
    for (UIView *child in view.subviews) ValidateLayout(child);
}
static void RunLayoutTests(void) {
    CGSize sizes[] = { {320,568}, {375,667}, {402,874}, {768,1024}, {1024,768} };
    for (int page = 0; page < 3; page++) {
        for (int i = 0; i < 5; i++) {
            DOSakuraView *view = [[DOSakuraView alloc] initWithPage:(DOSakuraPage)page];
            view.frame = (CGRect){CGPointZero, sizes[i]};
            [view setNeedsLayout]; [view layoutIfNeeded];
            ValidateLayout(view);
            if (page != DOSakuraPageJailbreak) {
                CGRect button = [view.primaryButton convertRect:view.primaryButton.bounds toView:view];
                assert(button.size.height >= 44 && button.size.width >= 44);
                assert(CGRectGetMinX(button) >= 0 && CGRectGetMaxX(button) <= sizes[i].width);
                assert(CGRectGetMaxY(button) <= sizes[i].height);
            }
            assert(view.logView.hidden);
        }
    }
    NSString *result = @"LAYOUT PASS: 15 page/size combinations; unambiguous layout; primary buttons >=44pt and onscreen\n";
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/layout-result.txt"];
    [result writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
@implementation SKPreviewDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    RunLayoutTests();
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [SKPreviewController new];
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc,char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(SKPreviewDelegate.class)); }
}
