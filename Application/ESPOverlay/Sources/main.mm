#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <unistd.h>
#import <objc/runtime.h>
#import <signal.h>
#import <errno.h>
#import <sys/wait.h>
#import <pthread.h>


#import "HUDMainApplication.h"
#import "HUDDelegate.h"
#import "UIApplication+Private.h"
#import "BackboardServices.h"
#import "HUDTouchBridge.h"
#import "SDAuthClient.h"
#import "ESP/Kernel/DSMemory.h"
#import "ESP/Kernel/DSSession.h"
#include "ESP/ESPDiagnostics.h"
#include "ESP/DeltaForceOffsets.h"

static const char *kRuntimeBuildState = "com.cb.esponly.runtime.build";
static const char *kRuntimePIDState = "com.cb.esponly.runtime.pid";
static const char *kRuntimeReadyState = "com.cb.esponly.runtime.ready";
static const char *kRuntimeDSReadyState = "com.cb.esponly.runtime.ds-ready";
static const char *kRuntimeRenderReadyState = "com.cb.esponly.runtime.render-ready";
// kRuntimeStop is a terminal emergency/parent-exit signal only.  Normal HUD
// lifecycle is deliberately window visibility based, matching the original
// DS System process: hide/show never tears down the DS/KFD backend.
static const char *kRuntimeStop = "com.cb.esponly.runtime.stop";
static const char *kHUDShow = "com.cz.esp.runtime.show";
static const char *kHUDVisibleState = "com.cz.esp.runtime.visible-state";

struct RuntimeNotifyStateSlot {
    const char *name;
    int token;
};

static RuntimeNotifyStateSlot gRuntimeNotifyStateSlots[] = {
    {kRuntimeBuildState, NOTIFY_TOKEN_INVALID},
    {kRuntimePIDState, NOTIFY_TOKEN_INVALID},
    {kRuntimeReadyState, NOTIFY_TOKEN_INVALID},
    {kRuntimeDSReadyState, NOTIFY_TOKEN_INVALID},
    {kRuntimeRenderReadyState, NOTIFY_TOKEN_INVALID},
    {kHUDVisibleState, NOTIFY_TOKEN_INVALID},
};

static int PersistentNotifyStateToken(const char *name) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        for (RuntimeNotifyStateSlot &slot : gRuntimeNotifyStateSlots) {
            int token = NOTIFY_TOKEN_INVALID;
            if (notify_register_check(slot.name, &token) == NOTIFY_STATUS_OK) {
                slot.token = token;
            }
        }
    });
    for (const RuntimeNotifyStateSlot &slot : gRuntimeNotifyStateSlots) {
        if (strcmp(slot.name, name) == 0) return slot.token;
    }
    return NOTIFY_TOKEN_INVALID;
}

static int SetNotifyState(const char *name, uint64_t state) {
    const int token = PersistentNotifyStateToken(name);
    if (token == NOTIFY_TOKEN_INVALID) return NOTIFY_STATUS_FAILED;
    const int setStatus = notify_set_state(token, state);
    const int postStatus = notify_post(name);
    return setStatus == NOTIFY_STATUS_OK ? postStatus : setStatus;
}

static void StartHUDParentWatchdog(pid_t expectedParent) {
    if (expectedParent <= 1) return;
    pthread_t thread = 0;
    const int result = pthread_create(&thread, NULL, [](void *arg) -> void * {
        const pid_t parent = (pid_t)(intptr_t)arg;
        for (;;) {
            if (getppid() != parent || (kill(parent, 0) != 0 && errno == ESRCH)) {
                // The launcher is gone; a PUAF/KFD child must not remain alive
                // with an open primitive or stale notify state.
                SetNotifyState(kRuntimeBuildState, 0);
                SetNotifyState(kRuntimePIDState, 0);
                SetNotifyState(kRuntimeReadyState, 0);
                SetNotifyState(kRuntimeDSReadyState, 0);
                SetNotifyState(kRuntimeRenderReadyState, 0);
                SetNotifyState(kHUDVisibleState, 0);
                _exit(72);
            }
            sleep(1);
        }
        return NULL;
    }, (void *)(intptr_t)expectedParent);
    if (result == 0) pthread_detach(thread);
}

static int RunHUDPlugin(void) {
    DSDiagnosticsLog("build", "%s dump=%s hud-pid=%d parent=%d", espdiagnostics::Build,
                     DFMOffsets::DumpSHA256, getpid(), getppid());
    SetNotifyState(kRuntimeBuildState, espdiagnostics::BuildToken());
    SetNotifyState(kRuntimePIDState, (uint64_t)getpid());
    SetNotifyState(kRuntimeReadyState, 0);
    SetNotifyState(kRuntimeDSReadyState, 0);
    SetNotifyState(kRuntimeRenderReadyState, 0);
    SetNotifyState(kHUDVisibleState, 0);
    NSString *parentText = NSProcessInfo.processInfo.environment[@"SAKURA_HUD_PARENT_PID"];
    const pid_t expectedParent = (pid_t)parentText.intValue;
    StartHUDParentWatchdog(expectedParent > 1 ? expectedParent : getppid());
    NSString *kernelPath = [DSSession localKernelCachePath];
    if (kernelPath.length == 0 && [DSSession requiresKernelCacheForCurrentOS]) {
        kernelPath = [DSSession prepareKernelCachePath];
    }
    if (![DSSession startWithKernelPath:kernelPath ?: @""]) {
        SetNotifyState(kRuntimeBuildState, 0);
        SetNotifyState(kRuntimePIDState, 0);
        return 70;
    }
    
    // Poll for DSMemory readiness (100-500ms typical; timeout after 5 sec to avoid hang)
    const int kDSMemoryReadyTimeoutMs = 5000;
    const int kDSMemoryReadyPollMs = 100;
    for (int elapsed = 0; elapsed < kDSMemoryReadyTimeoutMs; elapsed += kDSMemoryReadyPollMs) {
        if (DSMemoryIsReady()) break;
        usleep(kDSMemoryReadyPollMs * 1000);
    }
    if (!DSMemoryIsReady()) {
        DSDiagnosticsLog("error", "DSMemory did not become ready after %dms", kDSMemoryReadyTimeoutMs);
        SetNotifyState(kRuntimeBuildState, 0);
        SetNotifyState(kRuntimePIDState, 0);
        [DSSession shutdown];
        return 70;
    }
    SetNotifyState(kRuntimeDSReadyState, 1);

    // Offsets are server-issued and handed over by the launcher through the
    // spawn environment.  Without them the HUD must not draw at all.
    if (!SDAuthApplyOffsetsFromEnvironment()) {
        DSDiagnosticsLog("error", "no server-issued offset table; refusing to draw");
        SetNotifyState(kRuntimeBuildState, 0);
        SetNotifyState(kRuntimePIDState, 0);
        SetNotifyState(kRuntimeDSReadyState, 0);
        [DSSession shutdown];
        return 71;
    }

    __block int stopToken = NOTIFY_TOKEN_INVALID;
    notify_register_dispatch(kRuntimeStop,
                             &stopToken,
                             dispatch_get_main_queue(),
                             ^(int token) {
        (void)token;
        SetNotifyState(kRuntimeReadyState, 0);
        SetNotifyState(kRuntimeDSReadyState, 0);
        SetNotifyState(kRuntimeRenderReadyState, 0);
        SetNotifyState(kHUDVisibleState, 0);
        HUDTouchBridgeStop();
        [DSSession shutdown];
        SetNotifyState(kRuntimeBuildState, 0);
        SetNotifyState(kRuntimePIDState, 0);
        if (stopToken != NOTIFY_TOKEN_INVALID) notify_cancel(stopToken);
        _exit(0);
    });
    [UIScreen initialize];
    CFRunLoopGetCurrent();
    GSInitialize();
    BKSDisplayServicesStart();
    UIApplicationInitialize();
    Class appClass = objc_getClass("HUDMainApplication") ?: UIApplication.class;
    UIApplicationInstantiateSingleton(appClass);
    id delegate = [[HUDMainApplicationDelegate alloc] init];
    UIApplication.sharedApplication.delegate = delegate;
    [UIApplication.sharedApplication _accessibilityInit];
    HUDTouchBridgeStart();
    if (@available(iOS 14.0, *)) {
        GSEventInitialize(0);
        GSEventPushRunLoopMode(kCFRunLoopDefaultMode);
    }
    [UIApplication.sharedApplication __completeAndRunAsPlugin];
    notify_post(kHUDShow);

    // Plugin completion only dispatches UIApplication launch callbacks on this
    // runtime; it does not own the long-lived main loop. Keep re-entering after
    // transient mode changes. Intentional stop exits from the notify handler.
    for (;;) {
        const SInt32 result =
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 60.0, false);
        if (result == kCFRunLoopRunFinished || result == kCFRunLoopRunStopped) {
            usleep(50000);
        }
    }
}

extern "C" int ESPHUDMain(void) {
    @autoreleasepool { return RunHUDPlugin(); }
}
