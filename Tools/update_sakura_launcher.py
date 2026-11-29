from pathlib import Path
root=Path(__file__).resolve().parents[1]/'Application/ESPOverlay'
p=root/'Sources/LauncherViewController.mm';s=p.read_text()
s=s.replace('#import "SDAuthClient.h"','#import "DOSakuraView.h"').replace('#import "SDAuthProtectedCore.h"\n','')
a=s.index('// The grant/device/parent-PID');b=s.index('struct LauncherRuntimeStateSlot',a);s=s[:a]+s[b:]
s='\n'.join(l for l in s.split('\n') if 'kRuntimeAuthReadyState' not in l)
s=s.replace('static int SpawnHUD(NSString *grant, NSString *deviceID, pid_t *outPID)', 'static int SpawnHUD(pid_t *outPID)')
a=s.index('    if (path.length == 0 || grant.length');b=s.index('    posix_spawnattr_t attr;',a)
s=s[:a]+'''    if (path.length == 0) return EINVAL;
    const std::string parentPIDPrefix = "SAKURA_HUD_PARENT_PID=";
'''+s[b:]
s=s.replace('''        if (entry.rfind(grantPrefix, 0) == 0 ||
            entry.rfind(devicePrefix, 0) == 0 ||
            entry.rfind(parentPIDPrefix, 0) == 0)''','''        if (entry.rfind(parentPIDPrefix, 0) == 0)''')
s=s.replace('''    environmentStorage.emplace_back(
        grantPrefix + grant.UTF8String);
    environmentStorage.emplace_back(
        devicePrefix + deviceID.UTF8String);
''','')
a=s.index('@interface LauncherViewController ()');b=s.index('- (void)refreshStatus {',a)
s=s[:a]+'''@interface LauncherViewController ()
@property(nonatomic) DOSakuraView *page;
@property(nonatomic) UILabel *statusLabel;
@property(nonatomic) UIButton *startButton;
@property(nonatomic) UIButton *stopButton;
@property(nonatomic) NSTimer *statusTimer;
@property(nonatomic) BOOL launchPending;
@property(nonatomic) pid_t launchPID;
@property(nonatomic, copy) NSString *statusOverride;
@end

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
    __weak typeof(self) weakSelf = self;
    self.statusTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        [weakSelf refreshStatus];
    }];
    [self refreshStatus];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self.statusTimer invalidate];
    self.statusTimer = nil;
}
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleDarkContent; }

'''+s[b:]
a=s.index('    if (!SDAuthClient.sharedClient.isLauncherAuthorized)');b=s.index('    const pid_t pid = RuntimePID();',a);s=s[:a]+s[b:]
a=s.index('- (void)startPressed {');b=s.index('    const pid_t existingPID = RuntimePID();',a)
s=s[:a]+'''- (void)startPressed {
    if (self.launchPending) return;
    if (![[DOEnvironmentManager sharedManager] refreshJailbreakState]) {
        self.statusOverride = @"当前越狱环境已失效，请重新打开应用检查。";
        [self refreshStatus];
        return;
    }
    self.statusOverride = nil;
    self.launchPending = YES;
    self.launchPID = -1;
    [self beginHUDLaunch];
}

- (void)beginHUDLaunch {
'''+s[b:]
s='\n'.join(l for l in s.split('\n') if 'self.pendingHUDGrant' not in l and 'self.pendingHUDDeviceID' not in l)
s=s.replace('const int result = SpawnHUD(grant, deviceID, &child);','const int result = SpawnHUD(&child);')
s=s.replace('HUD 二次校验完成，正在恢复常驻会话','正在恢复悬浮窗口').replace('HUD 授权完成，正在启动','正在打开悬浮')
s=s.replace('[UIColor colorWithRed:0.30 green:0.92 blue:0.62 alpha:1.0]', '[DOSakuraView accentColor]').replace('[UIColor colorWithRed:0.40 green:0.76 blue:0.98 alpha:1.0]', '[DOSakuraView accentColor]').replace('[UIColor colorWithWhite:0.68 alpha:1.0]', '[UIColor colorWithRed:.52 green:.37 blue:.44 alpha:1]')
s=s.replace('UIColor.systemOrangeColor','[DOSakuraView accentColor]').replace('UIColor.systemGreenColor','[DOSakuraView accentColor]').replace('[UIColor colorWithRed:0.96 green:0.66 blue:0.22 alpha:1.0]','[DOSakuraView accentColor]')
s=s.replace('@"● HUD 已显示 · DS 已就绪 · PID %d", pid','@"悬浮已开启 · 运行正常"').replace('@"● HUD 已暂停 · DS 会话常驻 · PID %d", pid','@"悬浮已隐藏 · 可随时恢复"')
s=s.replace('''    [self.startButton setTitle:ready ? @"打开目标" :
                               (backendReady ? @"恢复悬浮并打开目标" : @"启动悬浮并打开目标")''','''    [self.startButton setTitle:ready ? @"打开游戏" :
                               (backendReady ? @"恢复悬浮" : @"打开悬浮")''')
s=s.replace('    self.stopButton.enabled = pid > 1;', '    self.stopButton.enabled = pid > 1;\n    [self.page setBusy:self.launchPending];')
# Opening the overlay should keep its controls visible. Launch the game only on a second, explicit tap.
s=s.replace('''    self.statusOverride = nil;
    self.launchPending = YES;
    self.launchPID = -1;
    [self beginHUDLaunch];''','''    self.statusOverride = nil;
    if (RuntimeReady()) {
        self.launchPID = RuntimePID();
        [self openTargetAfterHUDReady];
        return;
    }
    self.launchPending = YES;
    self.launchPID = -1;
    [self beginHUDLaunch];''')
a=s.index('    if (RuntimeReady()) {',s.index('- (void)waitForRuntimeReadyWithPID:'));b=s.index('    if (attempt >= kRuntimeReadyPollLimit)',a)
s=s[:a]+'''    if (RuntimeReady()) {
        self.launchPending = NO;
        [self refreshStatus];
        return;
    }
'''+s[b:]
# A target-launch error must remain visible even when the HUD is already healthy.
s=s.replace('''    if (ready) {
        self.statusOverride = nil;''','''    if (self.statusOverride.length && !self.launchPending) {
        [self.page setStatus:self.statusOverride error:YES];
    } else if (ready) {''')
p.write_text(s)
# Remove imported licensing from every compiled HUD consumer.
for rel in ['ESP/HUD/DrawGameView.mm','ESP/HUD/HUDDelegate.mm','ESP/DrawESP.mm']:
 p=root/rel;s=p.read_text();s='\n'.join(l for l in s.split('\n') if '#import' not in l or 'SDAuthClient.h' not in l)
 s=s.replace('SDAuthHUDGateIsOpen()', 'DSMemoryIsReady()')
 s='\n'.join(l for l in s.split('\n') if 'static const char *kHUDAuthReadyState' not in l)
 s=s.replace('        HUDGetRuntimeState(kHUDAuthReadyState) != 1 ||\n','').replace(' || HUDGetRuntimeState(kHUDAuthReadyState) != 1','')
 if rel.endswith('HUDDelegate.mm') and '#import "../Kernel/DSMemory.h"' not in s: s='#import "../Kernel/DSMemory.h"\n'+s
 p.write_text(s)
p=root/'Sources/main.mm';s=p.read_text().replace('#import "SDAuthClient.h"\n','')
a=s.index('    if (!SDAuthAuthorizeHUDFromEnvironmentBlocking())');b=s.index('    NSString *kernelPath',a)
s=s[:a]+'''    NSString *parentText = NSProcessInfo.processInfo.environment[@"SAKURA_HUD_PARENT_PID"];
    const pid_t expectedParent = (pid_t)parentText.intValue;
    StartHUDParentWatchdog(expectedParent > 1 ? expectedParent : getppid());
'''+s[b:]
s='\n'.join(l for l in s.split('\n') if 'kRuntimeAuthReadyState' not in l and 'SDAuthCloseHUDGate' not in l and 'SDAuthStartHUDHeartbeat' not in l)
p.write_text(s)
print('SAKURA launcher and compiled HUD licensing removal updated')
