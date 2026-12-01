#import "DOMainViewController.h"
#import "DOSakuraView.h"
#import "DOSakuraResume.h"
#import "DOUIManager.h"
#import "DOEnvironmentManager.h"
#import "DOJailbreaker.h"
#import "DOPreferenceManager.h"
#import "LauncherViewController.h"

static BOOL SKJailbreakInProgress = NO;
BOOL DOSakuraJailbreakInProgress(void) { return SKJailbreakInProgress; }

@interface DOSakuraProgressController : UIViewController <DOLogViewProtocol>
@property(nonatomic) DOSakuraView *page;
@property(nonatomic) DOJailbreaker *jailbreaker;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL completed;
@end

@implementation DOMainViewController
- (void)loadView {
    DOSakuraView *page = [[DOSakuraView alloc] initWithPage:DOSakuraPageWelcome];
    self.view = page;
    [page.primaryButton addTarget:self action:@selector(startPressed) forControlEvents:UIControlEventTouchUpInside];
    DOEnvironmentManager *environment = DOEnvironmentManager.sharedManager;
    if (!environment.isSupported) {
        page.primaryButton.enabled = NO;
        [page setStatus:[NSString stringWithFormat:@"当前设备不在支持范围内\n%@", environment.versionSupportString] error:YES];
        page.badge.text = @"●  暂未支持";
    } else if (environment.isJailbrokenWithOtherJailbreak) {
        page.primaryButton.enabled = NO;
        [page setStatus:@"检测到其他越狱环境，请重启设备后再启动。" error:YES];
    }
}
- (void)startPressed {
    if ([[DOEnvironmentManager sharedManager] refreshJailbreakState]) {
        [self.navigationController setViewControllers:@[[LauncherViewController new]] animated:YES];
        return;
    }
    [self.navigationController pushViewController:[DOSakuraProgressController new] animated:YES];
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleDarkContent; }
@end

@implementation DOSakuraProgressController
- (void)loadView {
    self.page = [[DOSakuraView alloc] initWithPage:DOSakuraPageJailbreak];
    self.view = self.page;
    [self.page.secondaryButton addTarget:self action:@selector(closePressed) forControlEvents:UIControlEventTouchUpInside];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.started) return;
    self.started = YES;
    SKJailbreakInProgress = YES;
    [self.page setBusy:YES];
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    DOUIManager *ui = DOUIManager.sharedInstance;
    ui.logView = self;
    static dispatch_once_t logCapture;
    dispatch_once(&logCapture, ^{ [ui startLogCapture]; });
    [ui resetPackageManagers];
    [DOPreferenceManager.sharedManager setPreferenceValue:@NO forKey:@"removeJailbreakEnabled"];
    self.jailbreaker = [DOJailbreaker new];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if ([self.jailbreaker contiguousMappingWorkaroundNeeded]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self.page setBusy:NO];
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"需要刷新系统界面"
                    message:DOLocalizedString(@"Respring_Required_Message") preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
                    [self finishWithError:@"准备已暂停，可返回首页重新启动。"];
                }]];
                [alert addAction:[UIAlertAction actionWithTitle:@"刷新并继续" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    [self.page setBusy:YES];
                    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                        [self.jailbreaker applyContiguousMappingWorkaround];
                    });
                }]];
                [self presentViewController:alert animated:YES completion:nil];
            });
            return;
        }
        NSError *error = nil;
        BOOL didRemove = NO, showLogs = YES;
        [self.jailbreaker runWithError:&error didRemoveJailbreak:&didRemove showLogs:&showLogs];
        if (error || didRemove) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self finishWithError:error.localizedDescription ?: @"越狱环境已移除，请重启设备。"];
            });
            return;
        }
        [ui completeJailbreak];
        NSError *resumeError = nil;
        BOOL resumePrepared = DOSakuraPrepareResume(&resumeError);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.completed = YES;
            self.page.headline.text = @"越狱完成";
            self.page.badge.text = @"●  越狱完成";
            [self.page setStatus:resumePrepared ? @"正在刷新系统…" : @"刷新后请重新打开 EDG" error:NO];
            if (resumeError) [self showLog:resumeError.localizedDescription];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                // Preserve upstream finalization; the userspace reboot terminates this UI.
                [self.jailbreaker finalize];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self finishWithError:@"系统环境刷新未完成。请重启设备后重新启动程序。"];
                });
            });
        });
    });
}
- (void)showLog:(NSString *)log {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *text = [self.page.logView.text stringByAppendingFormat:@"%@%@", self.page.logView.text.length ? @"\n" : @"", log];
        if (text.length > 16000) text = [text substringFromIndex:text.length - 16000];
        self.page.logView.text = text;
        if (text.length) [self.page.logView scrollRangeToVisible:NSMakeRange(text.length - 1, 1)];
        if (!self.completed) [self.page setStatus:log error:NO];
    });
}
- (void)updateLog:(NSString *)log { [self showLog:log]; }
- (void)didComplete {
    dispatch_async(dispatch_get_main_queue(), ^{ self.page.badge.text = @"●  正在完成"; });
}
- (void)finishWithError:(NSString *)message {
    SKJailbreakInProgress = NO;
    UIApplication.sharedApplication.idleTimerDisabled = NO;
    [self.page setBusy:NO];
    self.page.headline.text = @"启动未完成";
    self.page.badge.text = @"●  等待处理";
    [self.page setStatus:message error:YES];
    self.page.logView.hidden = self.page.logView.text.length == 0;
    self.page.secondaryButton.hidden = NO;
    [self.page.secondaryButton setTitle:@"返回首页" forState:UIControlStateNormal];
    if (DOUIManager.sharedInstance.logView == self) DOUIManager.sharedInstance.logView = nil;
}
- (void)closePressed { [self.navigationController popViewControllerAnimated:YES]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isMovingFromParentViewController) {
        UIApplication.sharedApplication.idleTimerDisabled = NO;
        if (DOUIManager.sharedInstance.logView == self) DOUIManager.sharedInstance.logView = nil;
    }
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleDarkContent; }
@end
