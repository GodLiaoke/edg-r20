#import <Foundation/Foundation.h>

FOUNDATION_EXPORT mach_port_t SBSSpringBoardServerPort(void);
FOUNDATION_EXPORT void SBSetSystemVolumeHUDEnabled(mach_port_t springBoardPort, const char *audioCategory, Boolean enabled);
FOUNDATION_EXPORT void SBGetScreenLockStatus(mach_port_t port, BOOL *lockStatus, BOOL *passcodeEnabled);
// FOUNDATION_EXPORT void SBSOpenNewsstand(); // 废弃
FOUNDATION_EXPORT void SBSSuspendFrontmostApplication(); // 挂起当前最前端的应用（相当于按 Home 键）
CFStringRef SBSCopyStatusBarOperatorName(); // 获取状态栏运营商名称（如 "中国移动"）
CFStringRef SBSCopyBundlePathForDisplayIdentifier(CFStringRef displayIdentifier); // 根据 ​Bundle ID​ 获取应用的 .app 目录路径。
CFStringRef SBSCopyExecutablePathForDisplayIdentifier(CFStringRef displayIdentifier); // 根据 ​Bundle ID​ 获取应用的可执行文件路径。
CFDataRef SBSCopyIconImagePNGDataForDisplayIdentifier(CFStringRef displayIdentifier); // 获取应用的 ​图标 PNG 数据
CFStringRef SBSCopyNowPlayingAppBundleIdentifier(); // 获取当前正在播放音频/视频的应用的 ​Bundle ID​（如音乐或视频应用

CFSetRef SBSCopyDisplayIdentifiers();   // 获取所有正在运行的 App 的 ​Bundle ID​ 集合
CFStringRef SBSCopyLocalizedApplicationNameForDisplayIdentifier(CFStringRef identifier);    // 根据 ​Bundle ID​ 获取应用的本地化名称（如 "Safari"）

CFStringRef SBSCopyDisplayIdentifierForProcessID(pid_t PID);    // 根据 ​进程 ID (PID)​​ 获取对应的 ​Bundle ID
CFDictionaryRef SBSCopyInfoForApplicationWithProcessID(pid_t PID);  // 根据 ​PID​ 获取应用的详细信息（Bundle ID、路径等

CFArrayRef SBSCopyDisplayIdentifiersForProcessID(pid_t PID);    // 根据 ​PID​ 获取所有关联的 ​Bundle ID​（某些应用可能有多个 Bundle ID）
BOOL SBSProcessIDForDisplayIdentifier(CFStringRef identifier, pid_t *pid);  // 根据 ​Bundle ID​ 获取对应的 ​进程 ID (PID)

// The following need com.apple.backboardd.launchapplications entitlement
int SBSLaunchApplicationWithIdentifier(CFStringRef identifier, Boolean suspended);  // 启动指定 Bundle ID 的应用（需 com.apple.backboardd.launchapplications 权限
int SBSLaunchApplicationWithIdentifierAndLaunchOptions(CFStringRef identifier, CFDictionaryRef launchOptions, BOOL suspended);  // 带选项启动应用（更高级的控制）。
CFStringRef SBSApplicationLaunchingErrorString(int error);  // 调试启动失败的原因。将 SBSLaunchApplicationWithIdentifier 的错误码转换为可读字符串

// int SBSOpenSensitiveURLAndUnlock(CFURLRef url, char flags); // need com.apple.springboard.opensensitiveurl entitlement

FOUNDATION_EXPORT void SBFrontmostApplicationDisplayIdentifier(mach_port_t port, char *result);
FOUNDATION_EXPORT NSString *SBSCopyFrontmostApplicationDisplayIdentifier(void); // 获取当前最前端（活跃）应用的 ​Bundle ID

FOUNDATION_EXPORT void SBSUndimScreen(void);

// 启动指定 Bundle ID 的应用
FOUNDATION_EXPORT int SBSLaunchApplicationWithIdentifierAndURLAndLaunchOptions(NSString *bundleIdentifier, NSURL *url, NSDictionary *appOptions, NSDictionary *launchOptions, BOOL suspended);
FOUNDATION_EXPORT int SBSLaunchApplicationWithIdentifierAndLaunchOptions(NSString *bundleIdentifier, NSDictionary *appOptions, NSDictionary *launchOptions, BOOL suspended);
FOUNDATION_EXPORT bool SBSOpenSensitiveURLAndUnlock(CFURLRef url, char flags);  // 打开敏感 URL（如 tel://、facetime://），并解锁设备（需 com.apple.springboard.opensensitiveurl 权限）

FOUNDATION_EXPORT NSString *const SBSApplicationLaunchOptionUnlockDeviceKey;
