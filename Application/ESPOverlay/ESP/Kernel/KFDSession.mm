#import "KFDSession.h"
#import "RelaxinSession.h"
#import "PDSAdaptation.h"

#include <atomic>
#include <fcntl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

#include "KFDMemory.h"
#include "DSMemory.h"
#include "Protection/ProtectedStrings.h"
#include "../RuntimeOSVersion.h"

extern "C" {
NSString *get_kernelcache_path(void);
bool initialise_kernel_info(const char *kernelPath, bool iOS14);
bool krw_init_landa(void);
bool krw_init_physpuppet(void);
bool krw_init_smith(void);
bool krw_deinit(void);
bool PPLRW_init(void);
bool PPLRW_deinit(void);
int momentarius_exploit_init(void);
int momentarius_exploit_deinit(void);
void libjailbreak_kalloc_pt_init(void);
void jbinfo_initialize_boot_constants(void);
void libjailbreak_translation_init(void);
void libjailbreak_translation_set_page_size(uint64_t pageSize);
void libjailbreak_IOSurface_primitives_init(void);
int libjailbreak_physrw_pte_init(bool receivedHandoff);
}

namespace {
std::atomic<KFDSessionState> gSessionState{KFDSessionStateIdle};
std::atomic_bool gKFDHandleOpen{false};
std::atomic_bool gPhysRWPromoted{false};
std::atomic_bool gDeferredRawKFDClosure{false};
std::atomic_bool gPPLHandleOpen{false};
std::atomic_bool gMomentariusHandleOpen{false};
enum class ActiveReader : uint8_t { None, KFD, Relaxin };
std::atomic<ActiveReader> gActiveReader{ActiveReader::None};

using ExploitInitializer = bool (*)(void);

ExploitInitializer SelectExploit(NSString *name) {
    // Strict mapping only — never default an unknown name to landa.
    if ([name isEqualToString:SJZ_NSSTR("physpuppet")]) return krw_init_physpuppet;
    if ([name isEqualToString:SJZ_NSSTR("smith")]) return krw_init_smith;
    if ([name isEqualToString:SJZ_NSSTR("landa")]) return krw_init_landa;
    return nullptr;
}

void SetState(KFDSessionState state) {
    gSessionState.store(state, std::memory_order_release);
    DSDiagnosticsLog("KFD", "state=%ld", static_cast<long>(state));
}

bool VersionAtMost(NSOperatingSystemVersion version,
                   NSInteger major,
                   NSInteger minor,
                   NSInteger patch) {
    if (version.majorVersion != major) return version.majorVersion < major;
    if (version.minorVersion != minor) return version.minorVersion < minor;
    return version.patchVersion <= patch;
}

bool IsPDS16BootstrapVersion(NSOperatingSystemVersion version) {
    return version.majorVersion == 16 &&
           version.minorVersion == 6 &&
           version.patchVersion <= 1;
}

bool IsMingYunFullInitVersion(NSOperatingSystemVersion version) {
    if (version.majorVersion == 14) return false;
    if (version.majorVersion == 15) return true;
    if (version.majorVersion != 16) return false;
    if (version.minorVersion < 6) return true;
    return version.minorVersion == 6 && version.patchVersion <= 1;
}

const char *RWMethodNameForVersion(NSOperatingSystemVersion version) {
    return version.majorVersion >= 16 ? "sem_open" : "IOSurface";
}

bool SupportsPhysRWPPLPromotion(NSOperatingSystemVersion version) {
    if (version.majorVersion != 15 && version.majorVersion != 16) return false;
    if (version.majorVersion == 15) return VersionAtMost(version, 15, 7, 6);
    return VersionAtMost(version, 16, 5, 1);
}

bool IsMomentariusDevice(void) {
    uint32_t family = 0;
    size_t size = sizeof(family);
    if (sysctlbyname("hw.cpufamily", &family, &size, NULL, 0) != 0) return false;
    return family == 0x07D34B9F || family == 0x462504D2; // A12 or A13
}

bool SupportsMomentariusPPLPromotion(NSOperatingSystemVersion version) {
    return IsPDS16BootstrapVersion(version) && IsMomentariusDevice();
}

void PrepareKernelPrimitives(bool iOS14) {
    DSDiagnosticsLog("KFD", "prepare primitives enter iOS14=%d", iOS14);
    if (!iOS14) jbinfo_initialize_boot_constants();
    const uint64_t pageSize = [KFDSession localKernelPageSize];
    KFDTargetSetPageSize((size_t)pageSize);
    libjailbreak_translation_set_page_size(pageSize);
    libjailbreak_translation_init();
    libjailbreak_IOSurface_primitives_init();
    DSDiagnosticsLog("KFD", "prepare primitives returned pageSize=0x%llx",
                     static_cast<unsigned long long>(pageSize));
}

bool KernelCachePathIsUsable(NSString *path) {
    if (path.length == 0) return false;
    const int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return false;
    struct stat info = {};
    const bool usable = fstat(fd, &info) == 0 && S_ISREG(info.st_mode) &&
                        info.st_size > (1024 * 1024);
    close(fd);
    return usable;
}

NSString *KernelCacheInDirectory(NSString *directory) {
    if (directory.length == 0) return nil;

    NSString *exactPath = [directory stringByAppendingPathComponent:SJZ_NSSTR("kernelcache")];
    if (KernelCachePathIsUsable(exactPath)) return exactPath;

    NSArray<NSString *> *entries = [[NSFileManager defaultManager]
        contentsOfDirectoryAtPath:directory
                            error:NULL];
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
    NSString *prefix = @"com.apple.os.update-";
    NSRange prefixRange = [mountSource rangeOfString:prefix];
    if (prefixRange.location == NSNotFound) return nil;

    const NSUInteger hashStart = NSMaxRange(prefixRange);
    if (hashStart >= mountSource.length) return nil;
    NSRange suffixRange = NSMakeRange(hashStart, mountSource.length - hashStart);
    NSRange atRange = [mountSource rangeOfString:@"@" options:0 range:suffixRange];
    const NSUInteger hashEnd = atRange.location == NSNotFound
        ? mountSource.length : atRange.location;
    if (hashEnd <= hashStart) return nil;
    NSString *hash = [mountSource substringWithRange:NSMakeRange(hashStart,
                                                                  hashEnd - hashStart)];
    return hash.length >= 16 ? hash : nil;
}

NSArray<NSString *> *KernelCacheDirectoriesForBootHash(NSString *bootManifestHash) {
    if (bootManifestHash.length == 0) return @[];
    NSString *prebootRoot = [NSString stringWithFormat:SJZ_NSSTR("/private/preboot/%@"),
                             bootManifestHash];
    return @[
        [prebootRoot stringByAppendingPathComponent:
            SJZ_NSSTR("System/Library/Caches/com.apple.kernelcaches")],
        [prebootRoot stringByAppendingPathComponent:
            SJZ_NSSTR("Cryptexes/OS/System/Library/Caches/com.apple.kernelcaches")]
    ];
}

NSString *ResolveLocalKernelCachePath(void) {
    NSArray<NSString *> *systemDirectories = @[
        SJZ_NSSTR("/System/Library/Caches/com.apple.kernelcaches"),
        SJZ_NSSTR("/private/preboot/Cryptexes/OS/System/Library/Caches/com.apple.kernelcaches")
    ];
    for (NSString *directory in systemDirectories) {
        NSString *path = KernelCacheInDirectory(directory);
        if (path) return path;
    }

    NSOperatingSystemVersion version = SJZCurrentOperatingSystemVersion();
    const bool isPDS16Bootstrap = IsPDS16BootstrapVersion(version);
    if (isPDS16Bootstrap) {
        NSString *legacyPath = get_kernelcache_path();
        if (KernelCachePathIsUsable(legacyPath)) return legacyPath;
    }

    NSString *bootManifestHash = CurrentBootManifestHash();
    if (isPDS16Bootstrap) {
        for (NSString *directory in KernelCacheDirectoriesForBootHash(bootManifestHash)) {
            NSString *path = KernelCacheInDirectory(directory);
            if (path) return path;
        }
    }

    NSArray<NSString *> *prebootEntries = [[[NSFileManager defaultManager]
        contentsOfDirectoryAtPath:SJZ_NSSTR("/private/preboot")
                            error:NULL]
        sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
    for (NSString *entry in prebootEntries) {
        NSString *directory = isPDS16Bootstrap
            ? [KernelCacheDirectoriesForBootHash(entry) firstObject]
            : [NSString stringWithFormat:
                SJZ_NSSTR("/private/preboot/%@/System/Library/Caches/com.apple.kernelcaches"),
                entry];
        NSString *path = KernelCacheInDirectory(directory);
        if (path) return path;
        if (isPDS16Bootstrap) {
            NSString *cryptex = [KernelCacheDirectoriesForBootHash(entry) lastObject];
            path = KernelCacheInDirectory(cryptex);
            if (path) return path;
        }
    }
    return nil;
}
}

@implementation KFDSession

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

+ (NSString *)runtimeProfile {
    NSOperatingSystemVersion version = SJZCurrentOperatingSystemVersion();
    char build[128] = {};
    size_t buildSize = sizeof(build);
    sysctlbyname("kern.osversion", build, &buildSize, NULL, 0);
    NSString *buildString = build[0] ? [NSString stringWithUTF8String:build] : @"unknown";
    return [NSString stringWithFormat:@"iOS %ld.%ld.%ld / %@ / %@",
            (long)version.majorVersion, (long)version.minorVersion,
            (long)version.patchVersion, buildString,
            [self localKernelPageSize] == 0x1000 ? @"4K" : @"16K"];
}

+ (NSString *)localKernelCachePath {
    return ResolveLocalKernelCachePath();
}

+ (BOOL)startWithExploitName:(NSString *)exploitName
                       iOS14:(BOOL)iOS14
          supportsFullPhysRW:(BOOL)supportsFullPhysRW
                    isArm64e:(BOOL)isArm64e
                  kernelPath:(NSString *)kernelPath {
    KFDSessionState current = gSessionState.load(std::memory_order_acquire);
    const NSOperatingSystemVersion startVersion = SJZCurrentOperatingSystemVersion();
    const bool mingyunRoute = IsMingYunFullInitVersion(startVersion);
    DSDiagnosticsLog("KFD",
                     "start requested state=%ld exploit=%s iOS14=%d fullPhysRW=%d arm64e=%d route=%s kernelPath=%s",
                     static_cast<long>(current), exploitName.UTF8String ?: "<nil>",
                     iOS14, supportsFullPhysRW, isArm64e,
                     mingyunRoute ? "mingyun" : "legacy",
                     kernelPath.fileSystemRepresentation ?: "<nil>");
    
    for (;;) {
        if (current == KFDSessionStateReady) {
            KFDTargetSetBackend(gActiveReader.load(std::memory_order_acquire) ==
                                ActiveReader::Relaxin
                                ? KFDMemoryBackendRelaxin
                                : KFDMemoryBackendKFD);
            DSDiagnosticsLog("KFD", "existing ready session reused");
            return YES;
        }
        if (current == KFDSessionStatePreparingKernel ||
            current == KFDSessionStateOpeningPrimitive ||
            current == KFDSessionStatePromotingPrimitive) {
            DSDiagnosticsLog("KFD", "start rejected while another open is active state=%ld",
                             static_cast<long>(current));
            return NO;
        }
        if (gSessionState.compare_exchange_weak(current,
                                                KFDSessionStatePreparingKernel,
                                                std::memory_order_acq_rel)) {
            break;
        }
    }

    gPhysRWPromoted.store(false, std::memory_order_release);
    gDeferredRawKFDClosure.store(false, std::memory_order_release);
    gPPLHandleOpen.store(false, std::memory_order_release);
    gMomentariusHandleOpen.store(false, std::memory_order_release);
    if (kernelPath.length == 0) {
        DSDiagnosticsLog("KFD", "kernel info rejected empty path");
        SetState(KFDSessionStateFailed);
        return NO;
    }
    DSDiagnosticsMarkStep("KFD.before-initialise_kernel_info");
    DSDiagnosticsLog("KFD", "initialise_kernel_info enter");
    const bool kernelInfoReady =
        initialise_kernel_info(kernelPath.fileSystemRepresentation, iOS14);
    DSDiagnosticsLog("KFD", "initialise_kernel_info returned ready=%d", kernelInfoReady);
    if (!kernelInfoReady) {
        DSDiagnosticsMarkStep("KFD.initialise_kernel_info-failed");
        SetState(KFDSessionStateFailed);
        return NO;
    }

    SetState(KFDSessionStateOpeningPrimitive);
    ExploitInitializer initialize = SelectExploit(exploitName);
    DSDiagnosticsLog("KFD", "exploit initializer enter flavor=%s function=%p",
                     exploitName.UTF8String ?: "<nil>",
                     reinterpret_cast<void *>(initialize));
    if (!initialize) {
        DSDiagnosticsLog("KFD", "reject unknown exploit flavor=%s",
                         exploitName.UTF8String ?: "<nil>");
        SetState(KFDSessionStateFailed);
        return NO;
    }
    // Refuse modes the PDS support matrix rejects — prevents wrong PUAF on
    // unsupported SoC/version combinations.
    const PDSKFDFlavor flavor = PDSKFDFlavorFromName(exploitName);
    if (!PDSSupportsKFDFlavor(flavor)) {
        DSDiagnosticsLog("KFD", "reject unsupported PDS flavor=%s summary=%s",
                         exploitName.UTF8String ?: "<nil>",
                         PDSAdaptationSummary().UTF8String ?: "<nil>");
        SetState(KFDSessionStateFailed);
        return NO;
    }
    DSDiagnosticsMarkStep("KFD.before-puaf-exploit");
    const bool exploitReady = initialize();
    DSDiagnosticsLog("KFD", "exploit initializer returned ready=%d", exploitReady);
    DSDiagnosticsMarkStep(exploitReady ? "KFD.after-puaf-ok" : "KFD.after-puaf-fail");
    if (!exploitReady) {
        SetState(KFDSessionStateFailed);
        return NO;
    }

    gKFDHandleOpen.store(true, std::memory_order_release);
    DSDiagnosticsLog("KFD", "raw KFD handle marked open");
    bool pplOpen = false;
    bool momentariusOpen = false;
    PrepareKernelPrimitives(iOS14);

    const NSOperatingSystemVersion version =
        SJZCurrentOperatingSystemVersion();
    const bool usesLegacyPPL = SupportsPhysRWPPLPromotion(version);
    const bool usesMomentarius = SupportsMomentariusPPLPromotion(version);
    const bool shouldPromote = supportsFullPhysRW &&
        (usesLegacyPPL || usesMomentarius);
    DSDiagnosticsLog("KFD",
                     "promotion select legacyPPL=%d momentarius=%d shouldPromote=%d pageSize=0x%llx",
                     usesLegacyPPL, usesMomentarius, shouldPromote,
                     static_cast<unsigned long long>([KFDSession localKernelPageSize]));
    if (shouldPromote) {
        SetState(KFDSessionStatePromotingPrimitive);
        if (usesMomentarius) {
            DSDiagnosticsLog("KFD", "momentarius init enter");
            const int momentariusStatus = isArm64e ? momentarius_exploit_init() : -1;
            DSDiagnosticsLog("KFD", "momentarius init returned status=%d", momentariusStatus);
            if (momentariusStatus != 0) {
                krw_deinit();
                gKFDHandleOpen.store(false, std::memory_order_release);
                SetState(KFDSessionStateFailed);
                return NO;
            }
            momentariusOpen = true;
            gMomentariusHandleOpen.store(true, std::memory_order_release);
        } else if (isArm64e) {
            DSDiagnosticsLog("KFD", "PPLRW_init enter");
            const bool pplReady = PPLRW_init();
            DSDiagnosticsLog("KFD", "PPLRW_init returned ready=%d", pplReady);
            if (!pplReady) {
                krw_deinit();
                gKFDHandleOpen.store(false, std::memory_order_release);
                SetState(KFDSessionStateFailed);
                return NO;
            }
            pplOpen = true;
            gPPLHandleOpen.store(true, std::memory_order_release);
        }

        if (@available(iOS 16.0, *)) {
            DSDiagnosticsLog("KFD", "libjailbreak_kalloc_pt_init enter");
            libjailbreak_kalloc_pt_init();
            DSDiagnosticsLog("KFD", "libjailbreak_kalloc_pt_init returned");
        }

        DSDiagnosticsLog("KFD", "libjailbreak_physrw_pte_init enter");
        const int pteStatus = libjailbreak_physrw_pte_init(false);
        DSDiagnosticsLog("KFD", "libjailbreak_physrw_pte_init returned status=%d", pteStatus);
        if (pteStatus != 0) {
            if (momentariusOpen) {
                momentarius_exploit_deinit();
                gMomentariusHandleOpen.store(false, std::memory_order_release);
            } else if (pplOpen) {
                PPLRW_deinit();
                gPPLHandleOpen.store(false, std::memory_order_release);
            }
            krw_deinit();
            gKFDHandleOpen.store(false, std::memory_order_release);
            SetState(KFDSessionStateFailed);
            return NO;
        }
        gPhysRWPromoted.store(true, std::memory_order_release);

        if (momentariusOpen) {
            const int momentariusStatus = momentarius_exploit_deinit();
            gMomentariusHandleOpen.store(false, std::memory_order_release);
            DSDiagnosticsLog("KFD", "momentarius deinit returned status=%d", momentariusStatus);
            if (momentariusStatus != 0) {
                krw_deinit();
                gKFDHandleOpen.store(false, std::memory_order_release);
                SetState(KFDSessionStateFailed);
                return NO;
            }
        } else if (pplOpen) {
            DSDiagnosticsLog("KFD", "PPLRW_deinit enter");
            const bool pplClosed = PPLRW_deinit();
            gPPLHandleOpen.store(false, std::memory_order_release);
            DSDiagnosticsLog("KFD", "PPLRW_deinit returned closed=%d", pplClosed);
            if (!pplClosed) {
                krw_deinit();
                gKFDHandleOpen.store(false, std::memory_order_release);
                SetState(KFDSessionStateFailed);
                return NO;
            }
        }
        pplOpen = false;
        momentariusOpen = false;

        if (mingyunRoute) {
            gDeferredRawKFDClosure.store(true, std::memory_order_release);
            DSDiagnosticsLog("KFD", "raw KFD close deferred until local proc handoff");
        } else {
            DSDiagnosticsLog("KFD", "krw_deinit enter");
            const bool kfdClosed = krw_deinit();
            DSDiagnosticsLog("KFD", "krw_deinit returned closed=%d", kfdClosed);
            if (!kfdClosed) {
                gKFDHandleOpen.store(false, std::memory_order_release);
                SetState(KFDSessionStateFailed);
                return NO;
            }
            gKFDHandleOpen.store(false, std::memory_order_release);
        }
    }

    if (mingyunRoute && !shouldPromote) {
        // 16.6.x on non-A12/A13 keeps live KFD KRW (no PPL/momentarius stage).
        // Local-proc handoff still self-tests vtophys + phys/kread fallback.
        DSDiagnosticsLog("KFD",
                         "mingyun route continues on live KFD without PPL promotion");
    }

    KFDTargetSetBackend(KFDMemoryBackendKFD);
    gActiveReader.store(ActiveReader::KFD, std::memory_order_release);
    SetState(KFDSessionStateReady);
    DSDiagnosticsLog("KFD", "session ready promoted=%d deferred=%d",
                     gPhysRWPromoted.load(std::memory_order_acquire),
                     gDeferredRawKFDClosure.load(std::memory_order_acquire));
    return YES;
}

+ (BOOL)startAutomaticallyWithExploitName:(NSString *)exploitName
                                     iOS14:(BOOL)iOS14
                        supportsFullPhysRW:(BOOL)supportsFullPhysRW
                                  isArm64e:(BOOL)isArm64e
                                kernelPath:(NSString *)kernelPath {
    NSOperatingSystemVersion version = SJZCurrentOperatingSystemVersion();
    DSDiagnosticsLog("KFD", "automatic start OS=%ld.%ld.%ld requested=%s pds=%s",
                     static_cast<long>(version.majorVersion),
                     static_cast<long>(version.minorVersion),
                     static_cast<long>(version.patchVersion),
                     exploitName.UTF8String ?: "<nil>",
                     PDSAdaptationSummary().UTF8String ?: "<nil>");

    // Relaxin v0.4.5 owns 16.5.1-17.3.1. Never launch a PUAF/KFD flavor in
    // this window; publish only the DS reader on successful engine activation.
    if (PDSIsRelaxinDSVersion()) {
        if ([RelaxinSession startWithKernelPath:kernelPath]) {
            KFDTargetSetBackend(KFDMemoryBackendRelaxin);
            gActiveReader.store(ActiveReader::Relaxin, std::memory_order_release);
            SetState(KFDSessionStateReady);
            DSDiagnosticsLog("KFD", "Relaxin v0.4.5 DS session ready");
            return YES;
        }
        DSDiagnosticsLog("KFD", "Relaxin v0.4.5 DS session failed");
        return NO;
    }

    if (!PDSIsSelector4Version()) {
        DSDiagnosticsLog("KFD", "reject unsupported runtime for selector-4");
        return NO;
    }

    // iOS 14 is supported exclusively through the IOSurface/offline-offset
    // initialization passed by DSSession.  Refusing a mismatched flag avoids
    // accidentally applying 15+ boot constants to the 20.x kernel layout.
    if (version.majorVersion == 14 && !iOS14) {
        DSDiagnosticsLog("KFD", "reject iOS 14 without offline-offset mode");
        return NO;
    }

    // Only PDS-supported flavors, AutoDetect order (Landa -> Physpuppet -> Smith).
    NSArray<NSNumber *> *attempts = PDSResolveKFDFlavorAttempts(exploitName);
    if (attempts.count == 0) {
        DSDiagnosticsLog("KFD", "no PDS-supported KFD flavor for this device/version");
        return NO;
    }

    for (NSNumber *item in attempts) {
        const PDSKFDFlavor flavor = (PDSKFDFlavor)item.integerValue;
        NSString *selected = PDSKFDFlavorName(flavor);
        if (selected.length == 0) continue;
        DSDiagnosticsLog("KFD", "attempt exploit=%s", selected.UTF8String);
        if ([self startWithExploitName:selected
                                  iOS14:iOS14
                     supportsFullPhysRW:supportsFullPhysRW
                               isArm64e:isArm64e
                             kernelPath:kernelPath]) {
            DSDiagnosticsLog("KFD", "selected exploit=%s", selected.UTF8String);
            return YES;
        }
        DSDiagnosticsLog("KFD", "exploit failed flavor=%s; trying next supported",
                         selected.UTF8String);
    }

    DSDiagnosticsLog("KFD", "all PDS-supported KFD flavors failed");
    return NO;
}

+ (void)completeLocalProcHandoff {
    const bool promoted = gPhysRWPromoted.load(std::memory_order_acquire);
    const bool deferred = gDeferredRawKFDClosure.load(std::memory_order_acquire);
    DSDiagnosticsLog("KFD", "complete local proc handoff promoted=%d deferred=%d",
                     promoted, deferred);
    if (!promoted || !deferred) return;

    bool expected = true;
    if (!gKFDHandleOpen.compare_exchange_strong(expected,
                                                false,
                                                std::memory_order_acq_rel)) {
        gDeferredRawKFDClosure.store(false, std::memory_order_release);
        DSDiagnosticsLog("KFD", "deferred raw close skipped because handle was already closed");
        return;
    }

    DSDiagnosticsLog("KFD", "deferred krw_deinit enter");
    const bool closed = krw_deinit();
    DSDiagnosticsLog("KFD", "deferred krw_deinit returned closed=%d", closed);
    if (!closed) {
        gKFDHandleOpen.store(true, std::memory_order_release);
        DSDiagnosticsLog("KFD", "deferred raw close failed; handle restored open");
        return;
    }
    gDeferredRawKFDClosure.store(false, std::memory_order_release);
    DSDiagnosticsLog("KFD", "deferred raw close completed");
}

+ (KFDSessionState)state {
    return gSessionState.load(std::memory_order_acquire);
}

+ (void)shutdown {
    const KFDSessionState state = gSessionState.load(std::memory_order_acquire);
    DSDiagnosticsLog("KFD", "shutdown enter state=%ld", static_cast<long>(state));
    if (state == KFDSessionStateIdle || state == KFDSessionStateClosed) return;
    if (gKFDHandleOpen.exchange(false, std::memory_order_acq_rel)) {
        (void)krw_deinit();
        DSDiagnosticsLog("KFD", "shutdown raw KFD closed");
    }
    if (gPPLHandleOpen.exchange(false, std::memory_order_acq_rel)) {
        PPLRW_deinit();
        DSDiagnosticsLog("KFD", "shutdown closed PPL handle");
    }
    if (gMomentariusHandleOpen.exchange(false, std::memory_order_acq_rel)) {
        momentarius_exploit_deinit();
        DSDiagnosticsLog("KFD", "shutdown closed momentarius handle");
    }
    if (gActiveReader.exchange(ActiveReader::None, std::memory_order_acq_rel) ==
        ActiveReader::Relaxin) {
        [RelaxinSession shutdown];
    }
    gPhysRWPromoted.store(false, std::memory_order_release);
    gDeferredRawKFDClosure.store(false, std::memory_order_release);
    SetState(KFDSessionStateClosed);
    DSDiagnosticsLog("KFD", "shutdown complete");
}

@end
