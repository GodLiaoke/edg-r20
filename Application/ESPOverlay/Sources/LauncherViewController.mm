#import "LauncherViewController.h"
#import "EDGv4AppState.h"
#import "JFHostLite.h"
#import "DrawESP.h"

#import "DOEnvironmentManager.h"
#import "SDAuthClient.h"
#import "../../Dopamine/Jailbreak/DOSakuraBootstrapPolicy.h"

#import <Foundation/Foundation.h>
#import <notify.h>
#import <spawn.h>
#import <signal.h>
#import <errno.h>
#import <sys/wait.h>
#import <unistd.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#include <string>
#include <utility>
#include <vector>

#import "LSApplicationWorkspace.h"
#import "DOSakuraView.h"

extern "C" char **environ;
extern "C" int posix_spawnattr_set_persona_np(const posix_spawnattr_t *,
                                               uid_t,
                                               uint32_t);
extern "C" int posix_spawnattr_set_persona_uid_np(const posix_spawnattr_t *,
                                                   uid_t);
extern "C" int posix_spawnattr_set_persona_gid_np(const posix_spawnattr_t *,
                                                   uid_t);

#include "ESP/ESPDiagnostics.h"
#include "ESP/Kernel/DSMemory.h"
static const char *kRuntimeBuildState = "com.df.runtime.node.build";
static const char *kRuntimePIDState = "com.df.runtime.node.pid";
static const char *kRuntimeReadyState = "com.df.runtime.node.ready";
static const char *kRuntimeDSReadyState = "com.df.runtime.node.ds-ready";
static const char *kRuntimeRenderReadyState = "com.df.runtime.node.render-ready";
// A normal user stop only hides the already-hosted HUD.  kRuntimeStop remains
// available for an unrecoverable startup/parent termination path and is never
// used to implement the regular Start/Stop UI action.
static const char *kRuntimeStop = "com.df.runtime.node.stop";
static const char *kHUDShow = "com.df.runtime.surface.show";
static const char *kHUDHide = "com.df.runtime.surface.hide";
static const char *kHUDVisibleState = "com.df.runtime.surface.visible-state";
static const uint32_t kPersonaOverride = 1;
static const NSInteger kRuntimeReadyPollLimit = 150;

struct LauncherRuntimeStateSlot {
    const char *name;
    int token;
};

static LauncherRuntimeStateSlot gLauncherRuntimeStateSlots[] = {
    {kRuntimeBuildState, NOTIFY_TOKEN_INVALID},
    {kRuntimePIDState, NOTIFY_TOKEN_INVALID},
    {kRuntimeReadyState, NOTIFY_TOKEN_INVALID},
    {kRuntimeDSReadyState, NOTIFY_TOKEN_INVALID},
    {kRuntimeRenderReadyState, NOTIFY_TOKEN_INVALID},
    {kHUDVisibleState, NOTIFY_TOKEN_INVALID},
};

static int LauncherRuntimeStateToken(const char *name) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        for (LauncherRuntimeStateSlot &slot : gLauncherRuntimeStateSlots) {
            int token = NOTIFY_TOKEN_INVALID;
            if (notify_register_check(slot.name, &token) == NOTIFY_STATUS_OK) {
                slot.token = token;
            }
        }
    });
    for (const LauncherRuntimeStateSlot &slot : gLauncherRuntimeStateSlots) {
        if (strcmp(slot.name, name) == 0) return slot.token;
    }
    return NOTIFY_TOKEN_INVALID;
}

static BOOL RuntimePIDIsAlive(pid_t pid) {
    return pid > 1 && (kill(pid, 0) == 0 || errno == EPERM);
}

static BOOL ReapSpawnedChildIfExited(pid_t pid, NSString **outDescription) {
    if (pid <= 1) return NO;
    int status = 0;
    const pid_t result = waitpid(pid, &status, WNOHANG);
    if (result != pid) return NO;

    NSString *description = @"unknown";
    if (WIFEXITED(status)) {
        description = [NSString stringWithFormat:@"exit=%d", WEXITSTATUS(status)];
    } else if (WIFSIGNALED(status)) {
        description = [NSString stringWithFormat:@"signal=%d", WTERMSIG(status)];
    } else if (WIFSTOPPED(status)) {
        description = [NSString stringWithFormat:@"stopped=%d", WSTOPSIG(status)];
    }
    if (outDescription) *outDescription = description;
    return YES;
}

// A HUD child can be blocked inside the selector-4 PUAF race before it has a
// main run loop, so posting kRuntimeStop is not sufficient.  Reap it directly
// after a bounded startup wait; this also prevents the next Start action from
// inheriting a stale KFD/landa attempt.
static void TerminateRuntimeChild(pid_t pid) {
    if (pid <= 1 || !RuntimePIDIsAlive(pid)) return;
    (void)kill(pid, SIGTERM);
    for (int i = 0; i < 12; ++i) {
        int status = 0;
        const pid_t result = waitpid(pid, &status, WNOHANG);
        if (result == pid || !RuntimePIDIsAlive(pid)) return;
        usleep(50000);
    }
    if (RuntimePIDIsAlive(pid)) (void)kill(pid, SIGKILL);
    for (int i = 0; i < 20; ++i) {
        int status = 0;
        const pid_t result = waitpid(pid, &status, WNOHANG);
        if (result == pid || !RuntimePIDIsAlive(pid)) return;
        usleep(25000);
    }
    (void)waitpid(pid, NULL, WNOHANG);
}

static uint64_t RuntimeState(const char *name) {
    uint64_t state = 0;
    const int token = LauncherRuntimeStateToken(name);
    if (token == NOTIFY_TOKEN_INVALID) return 0;
    notify_get_state(token, &state);
    return state;
}

static void RetireRuntimeChild(pid_t pid) {
    [[DOEnvironmentManager sharedManager] runAsRoot:^{
        [[DOEnvironmentManager sharedManager] runUnsandboxed:^{
            if (geteuid() == 0) TerminateRuntimeChild(pid);
        }];
    }];
}

static pid_t RuntimePublishedPID(void) {
    const uint64_t state = RuntimeState(kRuntimePIDState);
    return state > 1 && state <= INT32_MAX ? (pid_t)state : -1;
}

static void SetRuntimeState(const char *name, uint64_t state) {
    const int token = LauncherRuntimeStateToken(name);
    if (token == NOTIFY_TOKEN_INVALID) return;
    notify_set_state(token, state);
    notify_post(name);
}

static void ResetRuntimeStates(void) {
    SetRuntimeState(kRuntimeBuildState, 0);
    SetRuntimeState(kRuntimePIDState, 0);
    SetRuntimeState(kRuntimeReadyState, 0);
    SetRuntimeState(kRuntimeDSReadyState, 0);
    SetRuntimeState(kRuntimeRenderReadyState, 0);
    SetRuntimeState(kHUDVisibleState, 0);
}

static pid_t RuntimePID(void) {
    const pid_t pid = RuntimePublishedPID();
    return RuntimePIDIsAlive(pid) ? pid : -1;
}

static BOOL RuntimeReady(void) {
    return espdiagnostics::BuildMatches(RuntimeState(kRuntimeBuildState)) &&
           RuntimeState(kRuntimeReadyState) == 1 &&
           RuntimeState(kRuntimeDSReadyState) == 1 &&
           RuntimeState(kHUDVisibleState) == 1 &&
           RuntimeState(kRuntimeRenderReadyState) == 1 &&
           RuntimePID() > 1;
}

// Unlike RuntimeReady(), this stays true while the HUD is intentionally
// hidden.  DS keeps its primitive/session resident at that point and only
// toggles the hosted windows back on for the next launch action.
static BOOL RuntimeBackendReady(void) {
    return espdiagnostics::BuildMatches(RuntimeState(kRuntimeBuildState)) &&
           RuntimeState(kRuntimeDSReadyState) == 1 &&
           RuntimePID() > 1;
}

static NSString *ExecutablePath(void) {
    uint32_t size = 0;
    _NSGetExecutablePath(NULL, &size);
    NSMutableData *storage = [NSMutableData dataWithLength:size + 1];
    if (_NSGetExecutablePath((char *)storage.mutableBytes, &size) != 0) return nil;
    return [NSString stringWithUTF8String:(char *)storage.bytes];
}

static int SpawnHUD(pid_t *outPID) {
    NSString *path = ExecutablePath();
    if (path.length == 0) return EINVAL;
    const std::string parentPIDPrefix = "SAKURA_HUD_PARENT_PID=";
    posix_spawnattr_t attr;
    const int initStatus = posix_spawnattr_init(&attr);
    if (initStatus != 0) return initStatus;
    int attrStatus = posix_spawnattr_set_persona_np(&attr, 99, kPersonaOverride);
    if (!attrStatus) attrStatus = posix_spawnattr_set_persona_uid_np(&attr, 0);
    if (!attrStatus) attrStatus = posix_spawnattr_set_persona_gid_np(&attr, 0);
    if (!attrStatus) attrStatus = posix_spawnattr_setpgroup(&attr, 0);
    if (!attrStatus) attrStatus = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP);
    if (attrStatus) { posix_spawnattr_destroy(&attr); return attrStatus; }
    const char *argv[] = {
        path.fileSystemRepresentation,
        "--esp-hud",
        NULL,
    };
    std::vector<std::string> environmentStorage;
    for (char **cursor = environ; cursor && *cursor; ++cursor) {
        std::string entry(*cursor);
        if (entry.rfind(parentPIDPrefix, 0) == 0) {
            continue;
        }
        environmentStorage.emplace_back(std::move(entry));
    }
    environmentStorage.emplace_back(
        parentPIDPrefix + std::to_string((int)getpid()));
    // Hand the server-issued offset table to the HUD child in its environment:
    // the child keeps it in memory only and never needs a launcher ticket.
    NSString *offsetsJSON = SDAuthCurrentOffsetTableJSON();
    if (offsetsJSON.length > 0) {
        environmentStorage.emplace_back(
            std::string(SDAuthOffsetsEnvironmentKey.UTF8String) + "=" +
            std::string(offsetsJSON.UTF8String));
    }
    std::vector<char *> childEnvironment;
    childEnvironment.reserve(environmentStorage.size() + 1);
    for (std::string &entry : environmentStorage) {
        childEnvironment.push_back(entry.data());
    }
    childEnvironment.push_back(nullptr);
    char **environmentPointer = childEnvironment.data();
    const char *executable = path.fileSystemRepresentation;
    char *const *argumentPointer = (char *const *)argv;
    __block pid_t child = -1;
    __block int result = EPERM;
    [[DOEnvironmentManager sharedManager] runAsRoot:^{
      [[DOEnvironmentManager sharedManager] runUnsandboxed:^{
        if (geteuid() != 0) return;
        result = posix_spawn(&child,
                                   executable,
                                   NULL,
                                   &attr,
                                   argumentPointer,
                                   environmentPointer);
      }];
    }];
    posix_spawnattr_destroy(&attr);
    if (outPID) *outPID = result == 0 ? child : -1;
    return result;
}

@interface LauncherViewController ()
@property(nonatomic) DOSakuraView *page;
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic) UIButton *startButton;
@property(nonatomic) UIButton *stopButton;
@property(nonatomic) NSTimer *statusTimer;
@property(nonatomic) BOOL launchPending;
@property(nonatomic) pid_t launchPID;
@property(nonatomic, copy) NSString *statusOverride;
- (void)promptActivation;
- (void)activateWithCode:(NSString *)code;
- (void)fetchOffsetsThenStart;
@end

static NSTimer *sInProcessTimer = nil;

@implementation LauncherViewController
- (void)loadView {
    self.page = [[DOSakuraView alloc] initWithPage:DOSakuraPageOverlay];
    self.view = self.page;
    self.statusLabel = self.page.statusLabel;
    self.startButton = self.page.primaryButton;
    self.stopButton = self.page.secondaryButton;
    [self.startButton addTarget:self action:@selector(startPressed) forControlEvents:UIControlEventTouchUpInside];
    [self.stopButton addTarget:self action:@selector(stopPressed) forControlEvents:UIControlEventTouchUpInside];
    [self refreshStatus];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.statusTimer invalidate];
    __weak LauncherViewController *weakSelf = self;
    self.statusTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        [weakSelf refreshStatus];
    }];
    [self refreshStatus];
    [self refreshServerState];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.statusTimer invalidate];
    self.statusTimer = nil;
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleDarkContent; }

- (void)refreshStatus {
    const pid_t pid = RuntimePID();
    const BOOL ready = RuntimeReady();
    const BOOL backendReady = RuntimeBackendReady();
    if (self.statusOverride.length && !self.launchPending) {
        [self.page setStatus:self.statusOverride error:YES];
    } else if (ready) {
        self.statusLabel.text = @"悬浮已开启";
        self.statusLabel.textColor = [DOSakuraView accentColor];
    } else if (backendReady) {
        self.statusOverride = nil;
        self.statusLabel.text = @"悬浮已隐藏 · 可随时恢复";
        self.statusLabel.textColor = [DOSakuraView accentColor];
    } else if (self.statusOverride.length > 0 && !self.launchPending) {
        self.statusLabel.text = self.statusOverride;
        self.statusLabel.textColor = UIColor.systemRedColor;
    } else if (self.launchPending) {
        self.statusLabel.text = @"● 悬浮启动中";
        self.statusLabel.textColor = [DOSakuraView accentColor];
    } else if (pid > 1 && !espdiagnostics::BuildMatches(RuntimeState(kRuntimeBuildState))) {
        self.statusLabel.text = @"悬浮版本待更新";
        self.statusLabel.textColor = [DOSakuraView accentColor];
    } else if (pid > 1) {
        self.statusLabel.text = [NSString stringWithFormat:
            @"● 启动中 · DS:%@ 窗口:%@ 渲染:%@",
            RuntimeState(kRuntimeDSReadyState) == 1 ? @"完成" : @"等待",
            RuntimeState(kHUDVisibleState) == 1 ? @"完成" : @"等待",
            RuntimeState(kRuntimeRenderReadyState) == 1 ? @"完成" : @"等待"];
        self.statusLabel.textColor = [DOSakuraView accentColor];
    } else {
        self.statusLabel.text = @"○ 悬浮未启动";
        self.statusLabel.textColor = [UIColor colorWithRed:.52 green:.37 blue:.44 alpha:1];
    }
    [self.startButton setTitle:ready ? @"打开游戏" :
                               (backendReady ? @"恢复悬浮" : @"打开悬浮")
                       forState:UIControlStateNormal];
    [self.page setBusy:self.launchPending];
    self.startButton.enabled = !self.launchPending;
    self.startButton.alpha = self.startButton.enabled ? 1.0 : 0.55;
    self.stopButton.enabled = pid > 1;
    self.stopButton.alpha = self.stopButton.enabled ? 1.0 : 0.55;
}

- (void)openTargetAfterHUDReady {
    if (!RuntimeReady() || RuntimePID() != self.launchPID) {
        self.launchPending = NO;
        self.statusOverride = @"HUD 就绪状态已失效，未打开目标";
        [self refreshStatus];
        return;
    }
    Class workspaceClass = objc_getClass("LSApplicationWorkspace");
    SEL defaultSelector = @selector(defaultWorkspace);
    SEL openSelector = @selector(openApplicationWithBundleID:);
    id workspace = nil;
    if (workspaceClass && [workspaceClass respondsToSelector:defaultSelector]) {
        id (*defaultWorkspace)(id, SEL) =
            (id (*)(id, SEL))[workspaceClass methodForSelector:defaultSelector];
        workspace = defaultWorkspace(workspaceClass, defaultSelector);
    }
    BOOL opened = NO;
    if (workspace && [workspace respondsToSelector:openSelector]) {
        BOOL (*openApplication)(id, SEL, NSString *) =
            (BOOL (*)(id, SEL, NSString *))[workspace methodForSelector:openSelector];
        opened = openApplication(workspace,
                                 openSelector,
                                 SKTargetBundleIdentifier());
    }
    self.launchPending = NO;
    if (!opened) {
        self.statusOverride = @"HUD 已就绪，但目标打开失败";
    }
    [self refreshStatus];
}

- (void)waitForRuntimeReadyWithPID:(pid_t)pid attempt:(NSInteger)attempt {
    if (!self.launchPending || self.launchPID != pid) return;
    NSString *exitDescription = nil;
    if (ReapSpawnedChildIfExited(pid, &exitDescription)) {
        ResetRuntimeStates();
        self.launchPending = NO;
        self.statusOverride = [NSString stringWithFormat:@"HUD 子进程已退出(%@)",
                                                        exitDescription];
        self.launchPID = -1;
        [self refreshStatus];
        return;
    }
    const pid_t publishedPID = RuntimePID();
    if (publishedPID != pid && !RuntimePIDIsAlive(pid)) {
        self.launchPending = NO;
        self.statusOverride = @"HUD 子进程已退出";
        [self refreshStatus];
        return;
    }
    if (RuntimeReady()) {
        self.launchPending = NO;
        [self refreshStatus];
        return;
    }
    if (attempt >= kRuntimeReadyPollLimit) {
        // Do not leave a child stuck before UIKit/Metal ready.  If the backend
        // did come up but only the visibility bit was lost, preserve it and
        // issue one final show notification instead of tearing down DS.
        if (RuntimeBackendReady()) {
            notify_post(kHUDShow);
            self.launchPending = NO;
            self.statusOverride = @"HUD 后台已就绪，正在恢复显示";
            [self refreshStatus];
            return;
        }
        RetireRuntimeChild(pid);
        ResetRuntimeStates();
        self.launchPending = NO;
        self.statusOverride = @"HUD 就绪超时";
        self.launchPID = -1;
        [self refreshStatus];
        return;
    }
    if ((attempt % 5) == 0) notify_post(kHUDShow);
    [self refreshStatus];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC),
                   dispatch_get_main_queue(), ^{
        [self waitForRuntimeReadyWithPID:pid attempt:attempt + 1];
    });
}

// Card activation flow.  The launcher stays inert until the license service
// returns a signed activation envelope; the code itself is never persisted in
// plain text (SDAuthClient stores it in the keychain).
- (void)promptActivation {
    SDAuthClient *auth = SDAuthClient.sharedClient;
    NSString *message = auth.licenseStatusText.length
        ? auth.licenseStatusText : @"请输入卡密以激活";
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:@"EDG 授权"
                         message:message
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"卡密";
        field.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"激活"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *code = alert.textFields.firstObject.text ?: @"";
        [weakSelf activateWithCode:code];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)activateWithCode:(NSString *)code {
    NSString *trimmed = [code stringByTrimmingCharactersInSet:
                         NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) {
        self.statusOverride = @"请输入卡密";
        [self refreshStatus];
        return;
    }
    self.statusOverride = @"正在校验卡密…";
    [self refreshStatus];
    __weak typeof(self) weakSelf = self;
    [SDAuthClient.sharedClient activateLicenseCode:trimmed
                                        completion:^(BOOL success, NSString *message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            LauncherViewController *self = weakSelf;
            if (!self) return;
            if (success) {
                self.statusOverride = nil;
                [self refreshStatus];
                [self startPressed];
            } else {
                self.statusOverride = message.length ? message : @"激活失败";
                [self refreshStatus];
            }
        });
    }];
}

// The offset table is server-issued: without it nothing may be drawn, so the
// launcher fetches it right before the first spawn and keeps it in memory only.
- (void)fetchOffsetsThenStart {
    self.statusOverride = @"正在获取坐标表…";
    [self refreshStatus];
    __weak typeof(self) weakSelf = self;
    [SDAuthClient.sharedClient fetchOffsetsWithVariant:@"default"
                                            completion:^(BOOL success, NSUInteger bytes, NSString *message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            LauncherViewController *self = weakSelf;
            if (!self) return;
            if (!success) {
                self.statusOverride = message.length ? message : @"坐标表获取失败";
                [self refreshStatus];
                return;
            }
            self.statusOverride = nil;
            [self startPressed];
        });
    }];
}


#pragma mark - 服务端运维态（公告 / 维护 / 强制更新）

- (void)refreshServerState {
    __weak LauncherViewController *weakSelf = self;
    [[EDGv4AppState sharedState] refreshWithCompletion:^(BOOL ok, NSError *error) {
        LauncherViewController *me = weakSelf;
        if (!me) return;
        if (!ok) {
            if (!me.launchPending) {
                me.statusOverride = [NSString stringWithFormat:@"运维态获取失败：%@",
                                     error.localizedDescription ?: @"网络异常"];
                [me refreshStatus];
            }
            return;
        }
        [me applyAnnouncementBanner];
        [me refreshStatus];
    }];
}

- (void)applyAnnouncementBanner {
    NSString *text = [EDGv4AppState sharedState].announcement;
    if (!text.length) {
        [self.page setAnnouncement:nil];
        return;
    }
    NSString *prefix = [EDGv4AppState sharedState].announcementIsPinned ? @"【置顶】" : @"";
    [self.page setAnnouncement:[prefix stringByAppendingString:text]];
}

- (void)presentBlockingAlert:(NSString *)reason {
    if (self.presentedViewController) return;

    EDGUpdateUrgency urgency = [EDGv4AppState sharedState].urgency;
    NSString *url = [EDGv4AppState sharedState].updateURL;
    BOOL wantsUpdate = (urgency == EDGUpdateUrgencyForced ||
                        urgency == EDGUpdateUrgencyBlocked) && url.length;

    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:(wantsUpdate ? @"需要更新" : @"暂时不可用")
                         message:reason
                  preferredStyle:UIAlertControllerStyleAlert];

    if (wantsUpdate) {
        [alert addAction:[UIAlertAction actionWithTitle:@"去更新"
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction *a) {
            NSURL *u = [NSURL URLWithString:url];
            if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)startPressed {
    if (self.launchPending) return;
    // License gate: nothing is spawned (no KFD, no overlay, no offsets) until a
    // card has been validated against the license service.
    if (!SDAuthClient.sharedClient.isLauncherAuthorized) {
        [self promptActivation];
        return;
    }
    if (![SDAuthClient offsetsApplied]) {
        [self fetchOffsetsThenStart];
        return;
    }
    // 运维闸门：维护 / 熔断 / 强制更新 / 低于 min_build，统一由服务端下发决定。
    NSString *blocking = [[EDGv4AppState sharedState] blockingReason];
    if (blocking.length) {
        self.statusOverride = blocking;
        [self refreshStatus];
        [self presentBlockingAlert:blocking];
        return;
    }
    if (![[DOEnvironmentManager sharedManager] refreshJailbreakState]) {
        self.statusOverride = @"当前越狱环境已失效，请重新打开应用检查。";
        [self refreshStatus];
        return;
    }
    DOEnvironmentManager *environment = DOEnvironmentManager.sharedManager;
    NSError *configurationError = [environment applySakuraDefaults] ?: [environment updateBootLogo];
    if (configurationError) {
        self.statusOverride = [NSString stringWithFormat:@"初始化配置失败：%@", configurationError.localizedDescription];
        [self refreshStatus];
        return;
    }
    self.statusOverride = nil;
    if (RuntimeReady()) {
        self.launchPID = RuntimePID();
        [self openTargetAfterHUDReady];
        return;
    }
    self.launchPending = YES;
    self.launchPID = -1;
    [self beginHUDLaunch];
}

- (void)beginHUDLaunch {
    const pid_t existingPID = RuntimePID();
    if (existingPID > 1 && !espdiagnostics::BuildMatches(RuntimeState(kRuntimeBuildState))) {
        DSDiagnosticsLog("lifecycle", "replacing HUD pid=%d published_build=%llu expected_build=%llu",
            existingPID,(unsigned long long)RuntimeState(kRuntimeBuildState),
            (unsigned long long)espdiagnostics::BuildToken());
    }

    // Reuse the initialized backend while toggling the existing HUD windows.
    if (existingPID > 1 && RuntimeBackendReady()) {
        self.launchPID = existingPID;
        self.statusLabel.text = @"正在恢复悬浮窗口";
        self.statusLabel.textColor = [DOSakuraView accentColor];
        notify_post(kHUDShow);
        [self waitForRuntimeReadyWithPID:existingPID attempt:0];
        [self refreshStatus];
        return;
    }

    // A partially initialized/stale child has no reusable backend.  Retire it
    // once before creating a replacement; normal Stop never reaches here.
    self.launchPID = -1;
    self.statusLabel.text = existingPID > 1 ? @"正在清理未就绪悬浮进程" : @"正在打开悬浮";
    self.statusLabel.textColor = [DOSakuraView accentColor];
    if (existingPID > 1) {
        notify_post(kRuntimeStop);
        // notify handlers run on the HUD main queue.  A child blocked in KFD
        // never services that queue, so force-reap it before spawning again.
        RetireRuntimeChild(existingPID);
        if (RuntimePIDIsAlive(existingPID)) {
            self.launchPending = NO;
            self.statusOverride = @"旧悬浮仍在退出，请稍后再启动";
            [self refreshStatus];
            return;
        }
        ResetRuntimeStates();
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (existingPID > 1 ? 350 : 0) * NSEC_PER_MSEC),
                   dispatch_get_main_queue(), ^{
        [self spawnHUDRuntime];
    });
    [self refreshStatus];
}


#pragma mark - 免越狱：本进程渲染

- (void)beginInProcessRender {
    self.statusOverride = nil;
    [self.page setStatus:@"正在建立宿主图层…" error:NO];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        const BOOL memReady = DSMemoryActivate();
        NSString *why = memReady ? nil : @"内核读写通道未就绪";

        BOOL attached = NO;
        if (memReady) {
            attached = DSTargetAttach("DeltaForceClient");
            if (!attached) why = @"未找到 DeltaForceClient（请先启动游戏）";
        }

        __block BOOL hostReady = NO;
        if (attached) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                hostReady = jfHostPrepare();
            });
            if (!hostReady) why = @"宿主图层建立失败";
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            self.launchPending = NO;
            if (!memReady || !attached || !hostReady) {
                self.statusOverride = why ?: @"启动失败";
                [self refreshStatus];
                return;
            }
            self.statusOverride = nil;
            [self.page setStatus:@"绘制已启动" error:NO];
            [self startInProcessDrawLoop];
            [self refreshStatus];
        });
    });
}

- (void)startInProcessDrawLoop {
    if (sInProcessTimer) return;
    __weak LauncherViewController *weakSelf = self;
    sInProcessTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 15.0
                                                      repeats:YES
                                                        block:^(NSTimer *t) {
        LauncherViewController *me = weakSelf;
        if (!me) { [t invalidate]; sInProcessTimer = nil; return; }
        if (!jfHostReady()) { [t invalidate]; sInProcessTimer = nil; return; }
        [[ReadGame shareInstance] DrawGame];
    }];
}

- (void)stopInProcessRender {
    [sInProcessTimer invalidate];
    sInProcessTimer = nil;
    jfHostClearOnce();
    DSTargetReset();
}

- (void)spawnHUDRuntime {
    if (!self.launchPending || self.launchPID > 1) return;
    ResetRuntimeStates();

    // 免越狱模式下 posix_spawn 会被沙盒拒绝。这时不 fork，
    // 直接在本进程里建 SpringBoard 托管的图层来画。
    if (geteuid() != 0) {
        [self beginInProcessRender];
        return;
    }

    pid_t child = -1;
    const int result = SpawnHUD(&child);
    if (result != 0) {
        self.launchPending = NO;
        self.launchPID = -1;
        self.statusOverride = [NSString stringWithFormat:@"启动失败 · posix_spawn=%d", result];
        [self refreshStatus];
        return;
    }
    self.launchPending = YES;
    self.launchPID = child;
    self.statusLabel.text = [NSString stringWithFormat:@"悬浮启动中 · PID %d", child];
    self.statusLabel.textColor = [DOSakuraView accentColor];
    [self waitForRuntimeReadyWithPID:child attempt:0];
}

- (void)stopPressed {
    [self stopInProcessRender];
    const pid_t persistentPID = RuntimePID();
    self.launchPending = NO;
    self.launchPID = persistentPID;
    self.statusOverride = nil;
    // 关闭绘制立即卸载服务端下发的偏移表：只驻内存，关闭即清除。
    [SDAuthClient.sharedClient clearOffsets];
    // DS-style normal stop: keep the established DS/KFD session and the HUD
    // process alive, then hide only the hosted drawing window.  This avoids a
    // fresh exploit/translation/physrw bootstrap on every Start press.
    notify_post(kHUDHide);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC),
                   dispatch_get_main_queue(), ^{
        [self refreshStatus];
    });
}

- (void)dealloc {
    [self.statusTimer invalidate];
}

@end
