#import "DOSakuraResume.h"
#import "DOEnvironmentManager.h"
#import <libjailbreak/libjailbreak.h>
#import <objc/runtime.h>
#import <notify.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <unistd.h>

static const char *SKResumeReady = "com.cb.esponly.sakura.resume-ready";
static NSString *SKResumePath(void) { return JBROOT_PATH(@"/Library/LaunchDaemons/com.cb.esponly.sakura.resume.plist"); }
static NSString *SKBootIdentifier(void) {
    struct timeval boot = {0};
    size_t size = sizeof(boot);
    if (sysctlbyname("kern.boottime", &boot, &size, NULL, 0) != 0) return nil;
    return [NSString stringWithFormat:@"%lld.%d", (long long)boot.tv_sec, (int)boot.tv_usec];
}
BOOL DOSakuraPrepareResume(NSError **error) {
    NSString *boot = SKBootIdentifier();
    NSString *executable = NSBundle.mainBundle.executablePath;
    if (!boot || !executable.length) {
        if (error) *error = [NSError errorWithDomain:@"SakuraResume" code:1 userInfo:@{NSLocalizedDescriptionKey:@"未取得自动返回所需的启动信息"}];
        return NO;
    }
    __block BOOL success = NO;
    __block NSError *failure = nil;
    [[DOEnvironmentManager sharedManager] runAsRoot:^{
        [[DOEnvironmentManager sharedManager] runUnsandboxed:^{
            NSString *path = SKResumePath();
            if (!path || geteuid() != 0) return;
            NSDictionary *job = @{
                @"Label": @"com.cb.esponly.sakura.resume",
                @"ProgramArguments": @[executable, @"--sakura-resume", boot],
                @"RunAtLoad": @YES,
                @"KeepAlive": @NO,
                @"ProcessType": @"Interactive",
                @"UserName": @"root"
            };
            NSData *data = [NSPropertyListSerialization dataWithPropertyList:job format:NSPropertyListXMLFormat_v1_0 options:0 error:&failure];
            if (!data) return;
            if (![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&failure]) return;
            success = [data writeToFile:path options:NSDataWritingAtomic error:&failure];
            if (success) {
                success = chmod(path.fileSystemRepresentation, 0644) == 0 && chown(path.fileSystemRepresentation, 0, 0) == 0;
                if (!success) unlink(path.fileSystemRepresentation);
            }
        }];
    }];
    if (!success && error) *error = failure ?: [NSError errorWithDomain:@"SakuraResume" code:2 userInfo:@{NSLocalizedDescriptionKey:@"自动返回任务未能保存；系统刷新后请手动打开应用"}];
    return success;
}
void DOSakuraAcknowledgeResume(void) {
    static int token = NOTIFY_TOKEN_INVALID;
    if (token == NOTIFY_TOKEN_INVALID) notify_register_check(SKResumeReady, &token);
    if (token != NOTIFY_TOKEN_INVALID) { notify_set_state(token, 1); notify_post(SKResumeReady); }
}
int DOSakuraResumeMain(const char *expectedBoot) {
    @autoreleasepool {
        // One-shot, same-boot handoff only. Remove on entry even if opening fails.
        NSString *path = SKResumePath();
        if (path) unlink(path.fileSystemRepresentation);
        NSString *expected = expectedBoot ? [NSString stringWithUTF8String:expectedBoot] : nil;
        if (!expected || ![expected isEqualToString:SKBootIdentifier()]) return 2;
        if (![[DOEnvironmentManager sharedManager] refreshJailbreakState]) return 3;
        int token = NOTIFY_TOKEN_INVALID;
        notify_register_check(SKResumeReady, &token);
        if (token != NOTIFY_TOKEN_INVALID) notify_set_state(token, 0);
        NSString *bundleID = NSBundle.mainBundle.bundleIdentifier;
        int result = 4;
        // SpringBoard and LaunchServices recover asynchronously after userspace reboot.
        // Acknowledge actual scene creation; a successful open request alone isn't proof.
        for (int attempt = 0; attempt < 60; attempt++) {
            uint64_t shown = 0;
            if (token != NOTIFY_TOKEN_INVALID) notify_get_state(token, &shown);
            if (shown == 1) { result = 0; break; }
            if (attempt >= 2 && attempt % 5 == 2) {
                Class cls = objc_getClass("LSApplicationWorkspace");
                SEL shared = NSSelectorFromString(@"defaultWorkspace");
                SEL open = NSSelectorFromString(@"openApplicationWithBundleID:");
                if ([cls respondsToSelector:shared]) {
                    id workspace = ((id (*)(id, SEL))[cls methodForSelector:shared])(cls, shared);
                    if ([workspace respondsToSelector:open]) {
                        ((BOOL (*)(id, SEL, NSString *))[workspace methodForSelector:open])(workspace, open, bundleID);
                    }
                }
            }
            sleep(2);
        }
        if (token != NOTIFY_TOKEN_INVALID) notify_cancel(token);
        return result;
    }
}
