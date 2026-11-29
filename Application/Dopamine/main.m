//
//  main.m
//  Dopamine
//
//  Created by Lars Fröder on 23.09.23.
//

#import <UIKit/UIKit.h>
#import "DOAppDelegate.h"
#import "DOSakuraResume.h"
extern int ESPHUDMain(void);
#import <libroothider/log.h>

#import "DOEnvironmentManager.h"
#import <libjailbreak/info.h>
#import <libjailbreak/jbclient_xpc.h>

// ---------------------------------------------------------------------------
// Availability runtime shim (Linux cross-compile only).
//
// clang lowers every `@available(iOS X, *)` / `__builtin_available` check into a
// call to __isPlatformVersionAtLeast().  On Apple targets the implementation is
// supplied by libclang_rt / libSystem; when the Mach-O is produced by a Linux
// clang + ld64.lld link it is left undefined, so dyld aborts the process during
// prepare() with:
//     symbol not found in flat namespace '___isPlatformVersionAtLeast'
// The check is answered from kern.osproductversion instead.
// ---------------------------------------------------------------------------
#include <stdint.h>
#include <stdio.h>
#include <sys/sysctl.h>

int __isPlatformVersionAtLeast(uint32_t platform, uint32_t major,
                               uint32_t minor, uint32_t subminor) {
    enum { kPlatformIOS = 2 };
    if (platform != kPlatformIOS) return 0;

    static int runningMajor = -1;
    static int runningMinor = 0;
    static int runningPatch = 0;
    if (runningMajor < 0) {
        char version[32] = {0};
        size_t length = sizeof(version);
        if (sysctlbyname("kern.osproductversion", version, &length, NULL, 0) != 0 ||
            sscanf(version, "%d.%d.%d", &runningMajor, &runningMinor, &runningPatch) < 1) {
            runningMajor = 0;
            runningMinor = 0;
            runningPatch = 0;
        }
    }
    if ((int)major != runningMajor) return runningMajor > (int)major;
    if ((int)minor != runningMinor) return runningMinor > (int)minor;
    return runningPatch >= (int)subminor;
}
// Same class of problem as __isPlatformVersionAtLeast above: clang emits calls
// to __chkstk_darwin() when a frame is larger than one page.  Apple ships it
// inside libclang_rt.ios.a, which every app links statically; the Linux hosted
// link leaves it undefined and dyld aborts while preparing EDGRuntime.  The
// kernel grows the main thread stack on demand at the guard page, so a no-op is
// safe for the frame sizes this app allocates.
void __chkstk_darwin(void) {}

// ---------------------------------------------------------------------------

int main(int argc, char * argv[]) {
    if (argc == 3 && !strcmp(argv[1], "--sakura-resume")) return DOSakuraResumeMain(argv[2]);
    if (argc > 1 && !strcmp(argv[1], "--esp-hud")) return ESPHUDMain();
    if (argc >= 3) {
        if (!strcmp(argv[1], "trollstore")) {
            if (!strcmp(argv[2], "delete-bootstrap")) {
                [[DOEnvironmentManager sharedManager] deleteBootstrap];
            }
/*
            else if (!strcmp(argv[2], "hide-jailbreak")) {
                [[DOEnvironmentManager sharedManager] setJailbreakHidden:YES];
            }
*/
            return 0;
        }
    }
    
    if (argc >= 2) {
        // Legacy, called by Dopamine 1.x before initiating a jbupdate
        // As updating from 1.x to 2.x is unsupported, just initiate a device reboot
        if (!strcmp(argv[1], "prepare_jbupdate")) {
            [[DOEnvironmentManager sharedManager] reboot];
            return 0;
        }
    }
    
// Make Dopamine's <Documents> directory visible in the Files app.
NSString* documentsPath = [@(getenv("HOME")) stringByAppendingPathComponent:@"Documents"];
[@"" writeToFile:[documentsPath stringByAppendingPathComponent:@".keep"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
#ifdef ENABLE_LOGS
if(@available(iOS 17.0.1, *)) {
    JBLogSetLogDir([documentsPath stringByAppendingPathComponent:@"logs"].fileSystemRepresentation);
}
#endif
    
    if ([DOEnvironmentManager sharedManager].isJailbroken) {
        setenv("PATH", "/sbin:/bin:/usr/sbin:/usr/bin:/rootfs/sbin:/rootfs/bin:/rootfs/usr/sbin:/rootfs/usr/bin", 1);
        setenv("TERM", "xterm-256color", 1);
    }
    
    NSString * appDelegateClassName;
    @autoreleasepool {
        // Setup code that might create autoreleased objects goes here.
        appDelegateClassName = NSStringFromClass([DOAppDelegate class]);
    }
    return UIApplicationMain(argc, argv, nil, appDelegateClassName);
}
