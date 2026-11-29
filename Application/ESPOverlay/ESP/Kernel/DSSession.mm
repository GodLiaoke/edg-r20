#import "DSSession.h"

#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <sys/mount.h>
#import <sys/stat.h>
#import <sys/sysctl.h>
#import <unistd.h>

#include <atomic>
#include <cerrno>
#include <mach/machine.h>

#include "DSMemory.h"
#include "KFDMemory.h"
#include "KFDSession.h"
#include "PDSAdaptation.h"
#include "PDSSelector5.h"
#include "../RuntimeOSVersion.h"
#include "Protection/ProtectedStrings.h"
#include "External/include/libgrabkernel2/libgrabkernel2.h"

namespace {
std::atomic<DSSessionState> gSessionState{DSSessionStateIdle};
void *gChomaHandle = nullptr;
void *gXPFHandle = nullptr;
void *gJailbreakHandle = nullptr;
void *gEngineHandle = nullptr;
id gKernelAccess = nil;

bool IsRelaxinDSVersion(NSOperatingSystemVersion version) {
    (void)version;
    return PDSIsRelaxinDSVersion();
}

bool IsKernelCacheRouteVersion(NSOperatingSystemVersion version) {
    (void)version;
    return PDSIsSelector4Version();
}

bool IsIOS14Runtime(NSOperatingSystemVersion version) {
    return version.majorVersion == 14;
}

// Always "auto" — KFDSession resolves only PDS-supported flavors in
// Landa -> Physpuppet -> Smith order. No hard-coded non-PDS fallbacks.
NSString *ReportKFDFlavor(void) {
    return SJZ_NSSTR("auto");
}

bool CurrentCPUIsArm64e(cpu_subtype_t *subtypeOut) {
    cpu_subtype_t subtype = 0;
    size_t subtypeSize = sizeof(subtype);
    if (sysctlbyname("hw.cpusubtype", &subtype, &subtypeSize, NULL, 0) != 0) {
        if (subtypeOut) *subtypeOut = 0;
        return false;
    }
    if (subtypeOut) *subtypeOut = subtype;
    return (subtype & ~CPU_SUBTYPE_MASK) == CPU_SUBTYPE_ARM64E;
}

NSString *BundledLibraryPath(NSString *name) {
    return [NSBundle.mainBundle pathForResource:name ofType:SJZ_NSSTR("dylib")];
}

void *OpenBundledLibrary(NSString *name) {
    NSString *path = BundledLibraryPath(name);
    if (path.length == 0) {
        
        return nullptr;
    }
    struct stat info = {};
    const int statStatus = stat(path.fileSystemRepresentation, &info);
    
    dlerror();
    // Keep runtime-loaded XPF symbols discoverable by patchfind.c while
    // avoiding an eager LC_LOAD_DYLIB dependency in the main executable.
    void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
    const char *detail = handle ? nullptr : dlerror();
    
    return handle;
}

void SuppressBundledEngineDiagnostics(void *handle) {
#if defined(SJZ_DISABLE_RUNTIME_DIAGNOSTICS) && \
    SJZ_DISABLE_RUNTIME_DIAGNOSTICS != 0
    if (!handle) return;
    using SuppressDiagnosticsFn = void (*)(bool);
    auto suppress = reinterpret_cast<SuppressDiagnosticsFn>(
        dlsym(handle, SJZ_CSTR("physrw_diagnostics_set_suppressed")));
    if (suppress) suppress(true);
#else
    (void)handle;
#endif
}

void SuppressBundledJailbreakDiagnostics(void *handle) {
#if defined(SJZ_DISABLE_RUNTIME_DIAGNOSTICS) && \
    SJZ_DISABLE_RUNTIME_DIAGNOSTICS != 0
    if (!handle) return;

    // libjailbreak exposes these two one-byte gates. Disable them immediately
    // after dlopen, before DSMemoryBind can exercise any library entrypoint.
    // The packaged no-log binary also neutralizes the common JBDLogV sink so
    // this remains safe if a future library build ignores either gate.
    auto debugEnabled = reinterpret_cast<bool *>(
        dlsym(handle, SJZ_CSTR("debugLogsEnabled")));
    auto errorEnabled = reinterpret_cast<bool *>(
        dlsym(handle, SJZ_CSTR("errorLogsEnabled")));
    if (debugEnabled) *debugEnabled = false;
    if (errorEnabled) *errorEnabled = false;
#else
    (void)handle;
#endif
}

void CloseLibraries(void) {
    
    if (gEngineHandle) {
        
        const int status = dlclose(gEngineHandle);
        
        gEngineHandle = nullptr;
    }
    if (gJailbreakHandle) {
        
        const int status = dlclose(gJailbreakHandle);
        
        gJailbreakHandle = nullptr;
    }
    if (gXPFHandle) {
        
        const int status = dlclose(gXPFHandle);
        
        gXPFHandle = nullptr;
    }
    if (gChomaHandle) {
        
        const int status = dlclose(gChomaHandle);
        
        gChomaHandle = nullptr;
    }
    
}

void FinalizeKernelAccess(id access) {
    if (!access) return;
    SEL selector = sel_registerName(SJZ_CSTR("finalizeAccess"));
    if ([access respondsToSelector:selector]) {
        ((int (*)(id, SEL))objc_msgSend)(access, selector);
    }
}

bool LoadLegacyXPFSupport(void) {
    // selector-4 (iOS 14.0–16.5.0) must use the original KFD-compatible XPF.
    // RelaxinLibXPF is a newer Relaxin-specific build (min iOS 16.5) and has
    // different patchfinders; loading it here makes iOS 16.2 fail before KFD
    // reaches its PUAF primitive.  Keep exactly one XPF image global at once:
    // patchfind.c resolves its API with RTLD_DEFAULT.
    if (gChomaHandle) {
        DSDiagnosticsLog("DS-session", "legacy XPF refused while Relaxin Choma is loaded");
        return false;
    }
    if (!gXPFHandle) {
        gXPFHandle = OpenBundledLibrary(SJZ_NSSTR("libxpf"));
    }
    if (!gXPFHandle) {
        CloseLibraries();
        return false;
    }
    DSDiagnosticsLog("DS-session", "XPF selected=libxpf route=selector4-kfd");
    return true;
}

bool LoadRelaxinXPFSupport(void) {
    // RelaxinEngine has explicit dependencies on this XPF/Choma pair.  Do not
    // substitute libxpf in this route: both images export the same symbols and
    // RTLD_GLOBAL symbol interposition would select whichever was opened first.
    if (gXPFHandle && !gChomaHandle) {
        DSDiagnosticsLog("DS-session", "Relaxin XPF refused while legacy libxpf is loaded");
        return false;
    }
    if (!gChomaHandle) {
        gChomaHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinLibChoma"));
    }
    if (!gXPFHandle) {
        gXPFHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinLibXPF"));
    }
    if (!gChomaHandle || !gXPFHandle) {
        CloseLibraries();
        return false;
    }
    DSDiagnosticsLog("DS-session", "XPF selected=RelaxinLibXPF route=relaxin");
    return true;
}

bool LoadDSPayload(void) {
    // These Mach-O names are retained because the bundled payloads reference
    // them in their load commands; the source-side API is now DS-only.
    if (!LoadRelaxinXPFSupport()) return false;
    gJailbreakHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinLibJailbreak"));
    if (!gJailbreakHandle) {
        CloseLibraries();
        return false;
    }

    SuppressBundledJailbreakDiagnostics(gJailbreakHandle);
    const bool bound = DSMemoryBind(gJailbreakHandle);
    
    
    return bound;
}

bool KernelCachePathIsUsable(NSString *path) {
    if (path.length == 0 || access(path.fileSystemRepresentation, R_OK) != 0) {
        return false;
    }
    struct stat info = {};
    if (stat(path.fileSystemRepresentation, &info) != 0 ||
        !S_ISREG(info.st_mode)) return false;
    // The active 16.6.x cache can be IMG4/compressed and therefore does not
    // expose a Mach-O magic at offset zero. RLXKernelAccess owns format parsing.
    return info.st_size > (1024 * 1024);
}

NSString *KernelCacheInDirectory(NSString *directory) {
    if (directory.length == 0) return nil;
    NSString *exactPath = [directory stringByAppendingPathComponent:SJZ_NSSTR("kernelcache")];
    if (KernelCachePathIsUsable(exactPath)) return exactPath;
    NSArray<NSString *> *entries = [[NSFileManager defaultManager]
        contentsOfDirectoryAtPath:directory error:NULL];
    entries = [entries sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    for (NSString *entry in entries) {
        if (![entry hasPrefix:SJZ_NSSTR("kernelcache")]) continue;
        NSString *candidate = [directory stringByAppendingPathComponent:entry];
        if (KernelCachePathIsUsable(candidate)) return candidate;
    }
    return nil;
}

NSString *CurrentBootManifestHash(void) {
    struct statfs rootFileSystem = {};
    if (statfs("/", &rootFileSystem) != 0) return nil;
    NSString *mountSource = [NSString stringWithUTF8String:rootFileSystem.f_mntfromname];
    NSString *prefix = SJZ_NSSTR("com.apple.os.update-");
    NSRange prefixRange = [mountSource rangeOfString:prefix];
    if (prefixRange.location == NSNotFound) return nil;
    const NSUInteger hashStart = NSMaxRange(prefixRange);
    if (hashStart >= mountSource.length) return nil;
    NSRange suffixRange = NSMakeRange(hashStart, mountSource.length - hashStart);
    NSRange atRange = [mountSource rangeOfString:SJZ_NSSTR("@") options:0 range:suffixRange];
    const NSUInteger hashEnd = atRange.location == NSNotFound
        ? mountSource.length : atRange.location;
    if (hashEnd <= hashStart) return nil;
    NSString *hash = [mountSource substringWithRange:NSMakeRange(hashStart,
                                                                  hashEnd - hashStart)];
    return hash.length >= 16 ? hash : nil;
}

NSString *ResolveLocalKernelCachePath(void) {
    NSString *bootManifestHash = CurrentBootManifestHash();
    if (bootManifestHash.length > 0) {
        NSArray<NSString *> *directories = @[
            [NSString stringWithFormat:
                SJZ_NSSTR("/private/preboot/%@/System/Library/Caches/com.apple.kernelcaches"),
                bootManifestHash],
            [NSString stringWithFormat:
                SJZ_NSSTR("/private/preboot/%@/Cryptexes/OS/System/Library/Caches/com.apple.kernelcaches"),
                bootManifestHash]
        ];
        for (NSString *directory in directories) {
            NSString *path = KernelCacheInDirectory(directory);
            if (path) {
                DSDiagnosticsLog("DS-session",
                                 "kernelcache active-preboot manifest=%s path=%s",
                                 bootManifestHash.UTF8String ?: "<nil>",
                                 path.fileSystemRepresentation ?: "<nil>");
                return path;
            }
        }
    }

    // Never pick an arbitrary sibling preboot volume: it may belong to a
    // previous OTA snapshot and fails Relaxin's firmware-manifest validation.
    // A kernelcache exposed from the live system volume is the only fallback
    // when the root mount source does not reveal a manifest hash.
    NSArray<NSString *> *liveSystemDirectories = @[
        SJZ_NSSTR("/System/Library/Caches/com.apple.kernelcaches"),
        SJZ_NSSTR("/private/preboot/Cryptexes/OS/System/Library/Caches/com.apple.kernelcaches")
    ];
    for (NSString *directory in liveSystemDirectories) {
        NSString *path = KernelCacheInDirectory(directory);
        if (path) {
            DSDiagnosticsLog("DS-session",
                             "kernelcache live-system manifest=%s path=%s",
                             bootManifestHash.UTF8String ?: "<unavailable>",
                             path.fileSystemRepresentation ?: "<nil>");
            return path;
        }
    }
    DSDiagnosticsLog("DS-session", "kernelcache unresolved active-manifest=%s",
                     bootManifestHash.UTF8String ?: "<unavailable>");
    return nil;
}

bool BuildKernelAccess(NSString *kernelPath) {
    
    gEngineHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinEngine"));
    if (!gEngineHandle) {
        return false;
    }
    SuppressBundledEngineDiagnostics(gEngineHandle);
    Class accessClass = objc_getClass(SJZ_CSTR("RLXKernelAccess"));
    if (!accessClass) {
        
        return false;
    }
    id allocated = ((id (*)(id, SEL))objc_msgSend)(accessClass,
                                                    sel_registerName(SJZ_CSTR("alloc")));
    id access = ((id (*)(id, SEL, id))objc_msgSend)(
        allocated, sel_registerName(SJZ_CSTR("initWithKernelcachePath:")), kernelPath);
    if (!access) {
        
        return false;
    }
    const int buildStatus = ((int (*)(id, SEL))objc_msgSend)(
        access, sel_registerName(SJZ_CSTR("build")));
    const BOOL active = ((BOOL (*)(id, SEL))objc_msgSend)(
        access, sel_registerName(SJZ_CSTR("isActive")));
    
    if (buildStatus != 0 || !active) {
        FinalizeKernelAccess(access);
        return false;
    }
    if (!DSMemoryActivate()) {
        
        FinalizeKernelAccess(access);
        return false;
    }
    gKernelAccess = access;
    return true;
}
}

@implementation DSSession

+ (BOOL)usesPureTrollForCurrentOS {
    return IsRelaxinDSVersion(SJZCurrentOperatingSystemVersion());
}

+ (BOOL)usesDSForCurrentOS {
    return IsRelaxinDSVersion(SJZCurrentOperatingSystemVersion());
}

+ (BOOL)requiresKernelCacheForCurrentOS {
    // 14.0-16.5.0: legacy KFD/XPF needs kernelcache.
    // 16.5.1-17.3.1: Relaxin v0.4.5 RLXKernelAccess also needs the active
    // boot-volume kernelcache.
    const NSOperatingSystemVersion version =
        SJZCurrentOperatingSystemVersion();
    return IsKernelCacheRouteVersion(version) || IsRelaxinDSVersion(version);
}

+ (BOOL)startWithKernelPath:(NSString *)kernelPath {
    DSSessionState current = gSessionState.load(std::memory_order_acquire);
    const NSOperatingSystemVersion requestedVersion =
        SJZCurrentOperatingSystemVersion();
    DSDiagnosticsBegin("DSSession.start");
    DSDiagnosticsMarkStep("DSSession.start-enter");
    // Keep the first log free of heavy helpers so a crash in runtimeProfile
    // cannot look like "died before any DS-session line".
    DSDiagnosticsLog("DS-session",
                     "start requested state=%ld OS=%ld.%ld.%ld relaxinDS=%d kernelRoute=%d path=%s",
                     static_cast<long>(current),
                     static_cast<long>(requestedVersion.majorVersion),
                     static_cast<long>(requestedVersion.minorVersion),
                     static_cast<long>(requestedVersion.patchVersion),
                     IsRelaxinDSVersion(requestedVersion) ? 1 : 0,
                     IsKernelCacheRouteVersion(requestedVersion) ? 1 : 0,
                     kernelPath.length > 0
                         ? (kernelPath.fileSystemRepresentation ?: "<bad>")
                         : "<empty>");
    DSDiagnosticsMarkStep("DSSession.start-state-claim");
    for (;;) {
        if (current == DSSessionStateReady) {
            DSDiagnosticsLog("DS-session", "existing ready session reused");
            return YES;
        }
        if (current == DSSessionStateOpening) {
            DSDiagnosticsLog("DS-session", "start rejected while another open is active");
            return NO;
        }
        if (gSessionState.compare_exchange_weak(current, DSSessionStateOpening,
                                                std::memory_order_acq_rel)) break;
    }
    

    const NSOperatingSystemVersion version =
        SJZCurrentOperatingSystemVersion();
    PDSSetActiveBackend(PDSBackendNone);
    DSDiagnosticsLog("DS-session",
                     "profile %s",
                     [self runtimeProfile].UTF8String ?: "<nil>");

    // Legacy dual backend (PDS sample): selector-5 XPC may still be used on
    // the pre-16.5.1 route. Relaxin v0.4.5 owns 16.5.1-17.3.1 completely;
    // do not probe raw XPC there before loading the DS engine.
    NSString *selector5Summary = nil;
    BOOL selector5Available = NO;
    // iOS 14 is a selector-4-only runtime.  The selector-5 XPC probe was
    // introduced for later jailbreak services and can touch unavailable
    // private APIs on 14.x, so go straight to the offline-offset KFD path.
    if (!PDSIsRelaxinDSVersion() && !IsIOS14Runtime(version)) {
        DSDiagnosticsMarkStep("DSSession.before-selector5-probe");
        @try {
            selector5Summary = PDSSelector5ProbeSummary();
        } @catch (NSException *exception) {
            DSDiagnosticsLog("DS-session",
                             "selector-5 probe exception %s",
                             exception.reason.UTF8String ?: "?");
            selector5Summary = SJZ_NSSTR("probe-exception");
        }
        DSDiagnosticsLog("DS-session",
                         "selector-5 probe %s",
                         selector5Summary.UTF8String ?: "");
        @try {
            selector5Available = PDSSelector5ServiceAvailable();
        } @catch (NSException *exception) {
            DSDiagnosticsLog("DS-session",
                             "selector-5 available exception %s",
                             exception.reason.UTF8String ?: "?");
            selector5Available = NO;
        }
    }
    if (selector5Available) {
        DSDiagnosticsMarkStep("DSSession.selector5-available");
        if (!LoadDSPayload()) {
            DSDiagnosticsLog("DS-session",
                             "selector-5 service present but payload load failed");
        } else {
            DSMemorySetPageSize([self localKernelPageSize]);
            DSDiagnosticsLog("DS-session", "selector-5 XPC bootstrap enter");
            if (PDSSelector5TryInitialize()) {
                DSDiagnosticsLog(
                    "DS-session",
                    "selector-5 ready memoryReady=%d localProc=%d KFDBackend=%d s5=%d",
                    DSMemoryIsReady(), DSMemoryUsingLocalProcBackend(),
                    DSMemoryUsingKFDBackend(), DSMemoryUsingSelector5Backend());
                gSessionState.store(DSSessionStateReady, std::memory_order_release);
                return YES;
            }
            DSDiagnosticsLog("DS-session",
                             "selector-5 failed; will try selector-4 if available");
            DSMemoryUnbind();
            CloseLibraries();
        }
    } else {
        const char *selector5SkipReason =
            PDSIsRelaxinDSVersion()
                ? "selector-5 skipped (Relaxin DS owns this runtime)"
                : (IsIOS14Runtime(version)
                       ? "selector-5 skipped (iOS 14 selector-4 owns runtime)"
                       : "selector-5 skipped (no jb XPC service)");
        DSDiagnosticsLog("DS-session", "%s", selector5SkipReason);
    }

    if (IsKernelCacheRouteVersion(version)) {
        // selector-4: libkfd + XPF + libjailbreak physrw, then local-proc reader.
        // iOS 14 is an IOSurface/offline-offset bootstrap and has no 15+ PPL
        // promotion or Relaxin dependency.
        if (kernelPath.length == 0 || !KernelCachePathIsUsable(kernelPath)) {
            struct stat info = {};
            const int statStatus = kernelPath.length > 0
                ? stat(kernelPath.fileSystemRepresentation, &info) : -1;
            DSDiagnosticsLog("DS-session",
                             "kernelcache rejected path=%s stat=%d errno=%d size=%lld",
                             kernelPath.fileSystemRepresentation ?: "<empty>",
                             statStatus, errno,
                             static_cast<long long>(info.st_size));
            
            gSessionState.store(DSSessionStateFailed, std::memory_order_release);
            return NO;
        }
        // The DS reader API is kept above it so the renderer has one contract.
        cpu_subtype_t subtype = 0;
        size_t subtypeSize = sizeof(subtype);
        sysctlbyname("hw.cpusubtype", &subtype, &subtypeSize, NULL, 0);
        uint32_t family = 0;
        size_t familySize = sizeof(family);
        sysctlbyname("hw.cpufamily", &family, &familySize, NULL, 0);
        const BOOL arm64e = (subtype & ~CPU_SUBTYPE_MASK) == CPU_SUBTYPE_ARM64E;
        const BOOL isA8 = family == 0x2C91A47E;
        const BOOL isA12OrA13 = family == 0x07D34B9F || family == 0x462504D2;
        const BOOL isIOS14 = IsIOS14Runtime(version);
        const BOOL atLeast15_2 = version.majorVersion > 15 ||
            (version.majorVersion == 15 && version.minorVersion >= 2);
        const BOOL atMost16_5_1 = version.majorVersion == 15 ||
            (version.majorVersion == 16 &&
             (version.minorVersion < 5 ||
              (version.minorVersion == 5 && version.patchVersion <= 1)));
        const BOOL supportsLegacyFullPhysRW = !isIOS14 && atMost16_5_1 &&
            ((!arm64e && version.majorVersion >= 15) ||
             (arm64e && atLeast15_2));
        const BOOL usesMomentariusPPL = arm64e && isA12OrA13 &&
            version.majorVersion == 16 && version.minorVersion == 6 &&
            version.patchVersion <= 1;
        const BOOL supportsFullPhysRW = supportsLegacyFullPhysRW ||
            usesMomentariusPPL;
        struct stat kernelInfo = {};
        const int kernelStat = stat(kernelPath.fileSystemRepresentation, &kernelInfo);
        if (PDSResolveKFDFlavorAttempts(nil).count == 0) {
            DSDiagnosticsLog("DS-session",
                             "abort: no PDS-supported KFD flavor (%s)",
                             PDSAdaptationSummary().UTF8String ?: "<nil>");
            gSessionState.store(DSSessionStateFailed, std::memory_order_release);
            return NO;
        }
        NSString *flavor = ReportKFDFlavor();
        if (isIOS14) {
            // The iOS 14 patchfinder consumes only its audited hard-coded
            // layout table.  Do not dlopen the iOS-15 XPF image here: this
            // route does not consume its symbols and its original minOS load
            // command would otherwise reject the HUD child before KFD starts.
            DSDiagnosticsMarkStep("DSSession.ios14-offline-offsets");
            DSDiagnosticsLog("DS-session",
                             "iOS 14 selector-4 uses offline offsets; XPF skipped");
        } else {
            DSDiagnosticsMarkStep("DSSession.selector4-load-xpf");
            if (!LoadLegacyXPFSupport()) {
                DSDiagnosticsLog("DS-session",
                                 "selector-4 failed: legacy libxpf runtime load failed");
                gSessionState.store(DSSessionStateFailed,
                                    std::memory_order_release);
                return NO;
            }
        }
        DSDiagnosticsMarkStep("DSSession.before-KFD-bootstrap");
        DSDiagnosticsLog(
            "DS-session",
            "KFD bootstrap enter flavor=%s pds=%s iOS14=%d subtype=0x%x family=0x%x arm64e=%d A8=%d fullPhysRW=%d legacyPPL=%d momentarius=%d pageSize=0x%lx kernelStat=%d kernelSize=%lld",
            flavor.UTF8String ?: "<nil>",
            PDSAdaptationSummary().UTF8String ?: "<nil>",
            isIOS14, subtype, family, arm64e, isA8,
            supportsFullPhysRW && !isA8, supportsLegacyFullPhysRW,
            usesMomentariusPPL, static_cast<unsigned long>([self localKernelPageSize]),
            kernelStat, static_cast<long long>(kernelInfo.st_size));
        const BOOL ready = [KFDSession startAutomaticallyWithExploitName:flavor
                                                                      iOS14:isIOS14
                                                         supportsFullPhysRW:(supportsFullPhysRW && !isA8)
                                                                   isArm64e:arm64e
                                                                 kernelPath:kernelPath];
        DSDiagnosticsMarkStep(ready ? "DSSession.after-KFD-ok" : "DSSession.after-KFD-fail");
        DSDiagnosticsLog("DS-session", "KFD bootstrap returned ready=%d state=%ld",
                         ready, static_cast<long>([KFDSession state]));
        bool procReady = false;
        if (ready) {
            DSMemorySetPageSize([self localKernelPageSize]);
            // PDS-style unified reader: after selector-4 init, only the
            // page-chunked VA->PA->phys (or kread fallback) local-proc path
            // is published to ESP. Raw KFD is not left as the game reader.
            DSDiagnosticsLog("DS-session", "local proc handoff enter after KFD success");
            procReady = DSMemoryTryProcHandoff();
            DSDiagnosticsLog("DS-session",
                             "local proc handoff returned ready=%d memoryReady=%d KFDBackend=%d localProc=%d",
                             procReady, DSMemoryIsReady(), DSMemoryUsingKFDBackend(),
                             DSMemoryUsingLocalProcBackend());
            if (procReady) {
                [KFDSession completeLocalProcHandoff];
                CloseLibraries();
                DSDiagnosticsLog("DS-session", "local proc handoff cleanup complete");
            }
            if (!procReady) {
                CloseLibraries();
                DSDiagnosticsLog("DS-session", "local proc handoff failed; KFD shutdown enter");
                [KFDSession shutdown];
                DSDiagnosticsLog("DS-session", "local proc handoff failure cleanup complete");
                gSessionState.store(DSSessionStateFailed,
                                    std::memory_order_release);
                return NO;
            }
        } else {
            CloseLibraries();
            gSessionState.store(DSSessionStateFailed, std::memory_order_release);
            return NO;
        }
        // Ready only when both KFD bootstrap and local-proc reader are live.
        if (!ready || !procReady || !DSMemoryUsingLocalProcBackend()) {
            DSDiagnosticsLog("DS-session",
                             "abort inconsistent reader state ready=%d proc=%d localProc=%d",
                             ready, procReady, DSMemoryUsingLocalProcBackend());
            [KFDSession shutdown];
            DSMemoryUnbind();
            gSessionState.store(DSSessionStateFailed, std::memory_order_release);
            return NO;
        }
        PDSSetActiveBackend(PDSBackendSelector4KFD);
        DSDiagnosticsLog("DS-session",
                         "route result backend=%s iOS14=%d kfdReady=%d procReady=%d memoryReady=%d KFDBackend=%d localProc=%d KFDState=%ld",
                         PDSBackendName(PDSBackendSelector4KFD).UTF8String,
                         isIOS14, ready, procReady, DSMemoryIsReady(), DSMemoryUsingKFDBackend(),
                         DSMemoryUsingLocalProcBackend(),
                         static_cast<long>([KFDSession state]));
        gSessionState.store(DSSessionStateReady, std::memory_order_release);
        return YES;
    }

    if (!PDSIsRelaxinDSVersion()) {
        DSDiagnosticsLog("DS-session", "unsupported runtime version after dual-route selection");
        gSessionState.store(DSSessionStateFailed, std::memory_order_release);
        return NO;
    }

    // RelaxinEngine is intentionally distributed as arm64e only. Check this
    // before resolving/downloading a kernelcache so an A11-class device gets a
    // deterministic rejected session instead of failing inside dlopen/build.
    cpu_subtype_t relaxinSubtype = 0;
    const BOOL relaxinArm64e = CurrentCPUIsArm64e(&relaxinSubtype);
    if (!relaxinArm64e) {
        DSDiagnosticsLog("DS-session",
                         "Relaxin-DS unsupported cpu subtype=0x%x (engine=arm64e)",
                         relaxinSubtype);
        gSessionState.store(DSSessionStateFailed, std::memory_order_release);
        return NO;
    }

    // 16.5.1-17.3.1 Relaxin / 巨魔: primary path is bundled DS
    // (RelaxinEngine + RLXKernelAccess) under TrollStore. This is intentionally
    // the only initialization path in this version window.
    const NSUInteger pageSize = [self localKernelPageSize];
    DSMemorySetPageSize(pageSize);
    DSDiagnosticsMarkStep("DSSession.relaxin-ds-begin");
    DSDiagnosticsLog("DS-session",
                     "Relaxin-DS route begin pageSize=0x%lx profile=%s path=%s",
                     static_cast<unsigned long>(pageSize),
                     [self runtimeProfile].UTF8String ?: "<nil>",
                     kernelPath.fileSystemRepresentation ?: "<empty>");

    // Drop any half-open selector-5 bind before starting DS/Relaxin.
    DSMemoryUnbind();
    CloseLibraries();

    // Relaxin profiles are tied to the currently booted firmware. Resolve that
    // exact preboot volume first even when the parent supplied a readable
    // Documents/bundle cache, which may survive an OTA and describe another
    // snapshot. The supplied path remains a bounded compatibility fallback.
    NSString *resolvedKernel = ResolveLocalKernelCachePath();
    const char *kernelSource = "active-boot";
    if (resolvedKernel.length == 0 || !KernelCachePathIsUsable(resolvedKernel)) {
        resolvedKernel = KernelCachePathIsUsable(kernelPath) ? kernelPath : nil;
        kernelSource = "external-fallback";
    }
    if (resolvedKernel.length == 0 || !KernelCachePathIsUsable(resolvedKernel)) {
        DSDiagnosticsMarkStep("DSSession.relaxin-prepare-kernel");
        resolvedKernel = [self prepareKernelCachePath];
        kernelSource = "prepared-fallback";
        DSDiagnosticsLog("DS-session",
                         "Relaxin DS kernel resolve source=%s path=%s usable=%d",
                         kernelSource,
                         resolvedKernel.fileSystemRepresentation ?: "<nil>",
                         KernelCachePathIsUsable(resolvedKernel) ? 1 : 0);
    }
    if (resolvedKernel.length == 0 || !KernelCachePathIsUsable(resolvedKernel)) {
        DSDiagnosticsLog("DS-session",
                         "Relaxin-DS failed: no readable kernelcache");
        gSessionState.store(DSSessionStateFailed, std::memory_order_release);
        return NO;
    }

    const BOOL arm64e = relaxinArm64e;

    // KFDSession auto on the Relaxin window routes to RelaxinSession, not landa.
    DSDiagnosticsMarkStep("DSSession.relaxin-bootstrap");
    DSDiagnosticsLog("DS-session",
                     "Relaxin DS bootstrap enter source=%s kernel=%s arm64e=%d",
                     kernelSource,
                     resolvedKernel.fileSystemRepresentation ?: "<nil>",
                     arm64e ? 1 : 0);
    BOOL relaxinReady = NO;
    @try {
        relaxinReady = [KFDSession startAutomaticallyWithExploitName:SJZ_NSSTR("auto")
                                                                iOS14:NO
                                                   supportsFullPhysRW:NO
                                                             isArm64e:arm64e
                                                           kernelPath:resolvedKernel];
    } @catch (NSException *exception) {
        DSDiagnosticsLog("DS-session",
                         "Relaxin DS exception %s",
                         exception.reason.UTF8String ?: "?");
        relaxinReady = NO;
    }

    if (relaxinReady) {
        // Publish ESP reads through KFDTarget → RelaxinMemory (DS primitives).
        DSMemoryUseKFDBackend(true);
        DSDiagnosticsLog(
            "DS-session",
            "Relaxin-DS ready backend=relaxin-ds memoryReady=%d kfdBackend=%d relaxin=%d",
            DSMemoryIsReady() ? 1 : 0,
            DSMemoryUsingKFDBackend() ? 1 : 0,
            KFDTargetGetBackend() == KFDMemoryBackendRelaxin ? 1 : 0);
        if (!DSMemoryIsReady()) {
            DSDiagnosticsLog("DS-session",
                             "Relaxin-DS ready flag mismatch; shutting down");
            [KFDSession shutdown];
            DSMemoryUseKFDBackend(false);
            gSessionState.store(DSSessionStateFailed, std::memory_order_release);
            return NO;
        }
        PDSSetActiveBackend(PDSBackendRelaxinDS);
        gSessionState.store(DSSessionStateReady, std::memory_order_release);
        return YES;
    }

    DSDiagnosticsLog(
        "DS-session",
        "Relaxin-DS failed: bundled DS/Relaxin did not activate (kernel=%s).",
        resolvedKernel.fileSystemRepresentation ?: "<nil>");
    [KFDSession shutdown];
    DSMemoryUseKFDBackend(false);
    gSessionState.store(DSSessionStateFailed, std::memory_order_release);
    return NO;
}

+ (NSUInteger)localKernelPageSize {
    uint64_t pageSize = 0;
    size_t size = sizeof(pageSize);
    if (sysctlbyname("hw.pagesize", &pageSize, &size, NULL, 0) != 0 ||
        (pageSize != 0x1000 && pageSize != 0x4000)) {
        pageSize = (uint64_t)getpagesize();
    }
    return (pageSize == 0x1000 || pageSize == 0x4000)
        ? (NSUInteger)pageSize : (NSUInteger)0x4000;
}

+ (nullable NSString *)localKernelCachePath {
    return ResolveLocalKernelCachePath();
}

+ (nullable NSString *)prepareKernelCachePath {
    NSString *localPath = ResolveLocalKernelCachePath();
    if (KernelCachePathIsUsable(localPath)) return localPath;

    NSString *documents = NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (documents.length == 0) return nil;
    NSString *cachePath = [documents stringByAppendingPathComponent:SJZ_NSSTR("kernelcache")];
    if (KernelCachePathIsUsable(cachePath)) return cachePath;

    [[NSFileManager defaultManager] removeItemAtPath:cachePath error:NULL];
    
    if (grab_kernelcache(cachePath) && KernelCachePathIsUsable(cachePath)) {
        return cachePath;
    }
    
    return nil;
}

+ (NSString *)runtimeProfile {
    NSOperatingSystemVersion version = SJZCurrentOperatingSystemVersion();
    char build[128] = {};
    size_t buildSize = sizeof(build);
    sysctlbyname("kern.osversion", build, &buildSize, NULL, 0);
    NSString *buildString = build[0] ? [NSString stringWithUTF8String:build] : SJZ_NSSTR("unknown");
    NSString *route = nil;
    switch (PDSActiveBackend()) {
        case PDSBackendSelector5XPC:
            route = SJZ_NSSTR("PDS-selector5-xpc-sysinfo");
            break;
        case PDSBackendRelaxinDS:
            route = SJZ_NSSTR("Relaxin-v0.4.5-ds");
            break;
        case PDSBackendSelector4KFD:
            route = SJZ_NSSTR("PDS-selector4-kfd-xpf-localproc");
            break;
        case PDSBackendNone:
        default:
            route = [self usesPureTrollForCurrentOS]
                ? SJZ_NSSTR("Relaxin-DS(pending)")
                : SJZ_NSSTR("selector4/5 dual(pending)");
            break;
    }
    return [NSString stringWithFormat:SJZ_NSSTR("iOS %ld.%ld.%ld / %@ / %@ / %@"),
            (long)version.majorVersion, (long)version.minorVersion,
            (long)version.patchVersion, buildString, route,
            [self localKernelPageSize] == 0x1000 ? SJZ_NSSTR("4K") : SJZ_NSSTR("16K")];
}

+ (DSSessionState)state {
    return gSessionState.load(std::memory_order_acquire);
}

+ (void)shutdown {
    const DSSessionState state = gSessionState.exchange(DSSessionStateClosed,
                                                        std::memory_order_acq_rel);
    DSDiagnosticsLog("DS-session", "shutdown enter state=%ld", static_cast<long>(state));
    if (state == DSSessionStateIdle || state == DSSessionStateClosed) return;
    const NSOperatingSystemVersion version =
        SJZCurrentOperatingSystemVersion();
    if (IsKernelCacheRouteVersion(version)) {
        DSMemoryUnbind();
        CloseLibraries();
        [KFDSession shutdown];
        DSDiagnosticsLog("DS-session", "shutdown complete via kernel route");
        return;
    }
    if (IsRelaxinDSVersion(version) ||
        PDSActiveBackend() == PDSBackendRelaxinDS) {
        [KFDSession shutdown];
        DSMemoryUseKFDBackend(false);
    }
    DSMemoryUnbind();
    if (gKernelAccess) {
        FinalizeKernelAccess(gKernelAccess);
        gKernelAccess = nil;
    }
    CloseLibraries();
    DSDiagnosticsLog("DS-session", "shutdown complete via Relaxin DS route");
}

@end
