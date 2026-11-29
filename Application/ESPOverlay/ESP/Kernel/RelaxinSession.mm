#import "RelaxinSession.h"

#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

#include <atomic>
#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <string>
#include <sys/file.h>
#include <sys/stat.h>
#include <thread>
#include <unistd.h>
#include <vector>

#include "DSMemory.h"
#include "KFDMemory.h"
#include "RelaxinMemory.h"
#include "../RuntimeOSVersion.h"
#include "Protection/ProtectedStrings.h"

namespace {
std::atomic<RelaxinSessionState> gSessionState{RelaxinSessionStateIdle};
void *gChomaHandle = nullptr;
void *gXPFHandle = nullptr;
void *gJailbreakHandle = nullptr;
void *gEngineHandle = nullptr;
id gKernelAccess = nil;
std::atomic<uint64_t> gStageLogMonitorGeneration{0};

class RelaxinBuildLock final {
public:
    RelaxinBuildLock() = default;
    RelaxinBuildLock(const RelaxinBuildLock &) = delete;
    RelaxinBuildLock &operator=(const RelaxinBuildLock &) = delete;

    ~RelaxinBuildLock() {
        if (descriptor_ < 0) return;
        const auto heldMilliseconds =
            std::chrono::duration_cast<std::chrono::milliseconds>(
                std::chrono::steady_clock::now() - acquiredAt_).count();
        DSDiagnosticsLog("Relaxin",
                         "build lock release path=%s fd=%d outcome=%s heldMs=%lld",
                         path_.c_str(),
                         descriptor_,
                         outcome_.c_str(),
                         static_cast<long long>(heldMilliseconds));
        DSDiagnosticsMarkStep("Relaxin.build-lock-release");
        (void)flock(descriptor_, LOCK_UN);
        close(descriptor_);
        descriptor_ = -1;
    }

    bool Acquire(NSString *kernelPath) {
        path_ = SJZ_CSTR("/var/tmp/RelaxinDSBuild.lock");
        DSDiagnosticsMarkStep("Relaxin.build-lock-acquire-enter");
        DSDiagnosticsLog("Relaxin",
                         "build lock acquire path=%s pid=%d ppid=%d kernel=%s",
                         path_.c_str(),
                         getpid(),
                         getppid(),
                         kernelPath.fileSystemRepresentation ?: "<nil>");

        const int descriptor = open(path_.c_str(),
                                    O_CREAT | O_RDWR | O_CLOEXEC,
                                    0644);
        if (descriptor < 0) {
            const int openError = errno;
            DSDiagnosticsLog("Relaxin",
                             "build lock open failed path=%s errno=%d error=%s",
                             path_.c_str(),
                             openError,
                             strerror(openError));
            DSDiagnosticsMarkStep("Relaxin.build-lock-open-fail");
            return false;
        }

        if (flock(descriptor, LOCK_EX | LOCK_NB) != 0) {
            const int lockError = errno;
            char holder[1024] = {};
            const ssize_t holderLength = pread(descriptor,
                                               holder,
                                               sizeof(holder) - 1,
                                               0);
            if (holderLength > 0) {
                holder[holderLength] = '\0';
                for (ssize_t index = 0; index < holderLength; ++index) {
                    if (holder[index] == '\n' || holder[index] == '\r') {
                        holder[index] = ' ';
                    }
                }
            }
            DSDiagnosticsLog("Relaxin",
                             "build lock busy path=%s errno=%d error=%s holder=%s",
                             path_.c_str(),
                             lockError,
                             strerror(lockError),
                             holderLength > 0 ? holder : "<unavailable>");
            DSDiagnosticsMarkStep("Relaxin.build-lock-busy");
            close(descriptor);
            return false;
        }

        descriptor_ = descriptor;
        acquiredAt_ = std::chrono::steady_clock::now();
        outcome_ = "early-fail";

        char metadata[1024] = {};
        const int metadataLength = snprintf(
            metadata,
            sizeof(metadata),
            "pid=%d ppid=%d startedUnix=%lld kernel=%s\n",
            getpid(),
            getppid(),
            static_cast<long long>(time(nullptr)),
            kernelPath.fileSystemRepresentation ?: "<nil>");
        if (metadataLength > 0) {
            const size_t writeLength = static_cast<size_t>(metadataLength) < sizeof(metadata)
                ? static_cast<size_t>(metadataLength)
                : sizeof(metadata) - 1;
            (void)ftruncate(descriptor_, 0);
            (void)pwrite(descriptor_, metadata, writeLength, 0);
            (void)fsync(descriptor_);
        }

        struct stat lockInfo = {};
        const int statResult = fstat(descriptor_, &lockInfo);
        DSDiagnosticsLog("Relaxin",
                         "build lock acquired path=%s fd=%d dev=%llu inode=%llu stat=%d",
                         path_.c_str(),
                         descriptor_,
                         statResult == 0
                             ? static_cast<unsigned long long>(lockInfo.st_dev) : 0,
                         statResult == 0
                             ? static_cast<unsigned long long>(lockInfo.st_ino) : 0,
                         statResult);
        DSDiagnosticsMarkStep("Relaxin.build-lock-acquired");
        return true;
    }

    void SetOutcome(const char *outcome) {
        outcome_ = outcome ? outcome : "<null>";
    }

private:
    int descriptor_ = -1;
    std::string path_;
    std::string outcome_ = "not-acquired";
    std::chrono::steady_clock::time_point acquiredAt_{};
};

using RelaxinEngineLogHandlerFn =
    void (*)(int level, const char *component, const char *message);
using RelaxinEngineSetLogHandlerFn = void (*)(RelaxinEngineLogHandlerFn handler);
using RelaxinEngineSetDiagnosticsSuppressedFn = void (*)(bool suppressed);

void RelaxinEngineLogHandler(int level,
                             const char *component,
                             const char *message) {
    DSDiagnosticsLog("RelaxinEngine",
                     "level=%d component=%s message=%s",
                     level,
                     component ? component : "<null>",
                     message ? message : "<null>");
}

bool InstallRelaxinEngineLogHandler(void *handle) {
    if (!handle) return false;
    auto setter = reinterpret_cast<RelaxinEngineSetLogHandlerFn>(
        dlsym(handle, SJZ_CSTR("rlx_engine_set_log_handler")));
    DSDiagnosticsLog("Relaxin",
                     "engine log handler symbol ready=%d",
                     setter ? 1 : 0);
    if (!setter) {
        DSDiagnosticsMarkStep("Relaxin.engine-log-handler-symbol-fail");
        return false;
    }
    DSDiagnosticsMarkStep("Relaxin.engine-log-handler-symbol-ok");
    setter(RelaxinEngineLogHandler);
    DSDiagnosticsMarkStep("Relaxin.engine-log-handler-installed");
    return true;
}

void ConfigureRelaxinEngineDiagnostics(void *handle) {
    if (!handle) return;
    auto setter = reinterpret_cast<RelaxinEngineSetDiagnosticsSuppressedFn>(
        dlsym(handle, SJZ_CSTR("physrw_diagnostics_set_suppressed")));
    if (!setter) {
        DSDiagnosticsMarkStep("Relaxin.engine-diagnostics-symbol-fail");
        return;
    }
    DSDiagnosticsMarkStep("Relaxin.engine-diagnostics-symbol-ok");
#if defined(SJZ_DISABLE_RUNTIME_DIAGNOSTICS) && \
    SJZ_DISABLE_RUNTIME_DIAGNOSTICS != 0
    setter(true);
#else
    // The diagnostic IPA must retain Rocket/physrw stage heartbeats.
    setter(false);
    DSDiagnosticsMarkStep("Relaxin.engine-diagnostics-enabled");
#endif
}

struct RelaxinStageLogCursor {
    std::string path;
    off_t offset = 0;
    dev_t device = 0;
    ino_t inode = 0;
    bool discovered = false;
    bool openFailureLogged = false;
    std::string pending;
};

void AppendUniqueStageLogPath(std::vector<std::string> &paths,
                              const char *path) {
    if (!path || !path[0]) return;
    for (const std::string &existing : paths) {
        if (existing == path) return;
    }
    paths.emplace_back(path);
}

std::vector<RelaxinStageLogCursor> MakeRelaxinStageLogCursors(void) {
    std::vector<std::string> paths;
    const char *environmentHome = getenv("HOME");
    if (environmentHome && environmentHome[0]) {
        AppendUniqueStageLogPath(
            paths,
            (std::string(environmentHome) + "/Documents/physrw-stage.log").c_str());
    }

    NSString *foundationPath =
        [NSHomeDirectory() stringByAppendingPathComponent:
            SJZ_NSSTR("Documents/physrw-stage.log")];
    AppendUniqueStageLogPath(paths, foundationPath.fileSystemRepresentation);
    AppendUniqueStageLogPath(paths, "/var/mobile/Documents/physrw-stage.log");
    AppendUniqueStageLogPath(paths, "/var/root/Documents/physrw-stage.log");
    AppendUniqueStageLogPath(paths, "/var/tmp/physrw-stage.log");
    AppendUniqueStageLogPath(paths, "/tmp/physrw-stage.log");

    std::vector<RelaxinStageLogCursor> cursors;
    cursors.reserve(paths.size());
    for (const std::string &path : paths) {
        RelaxinStageLogCursor cursor;
        cursor.path = path;
        struct stat info = {};
        if (stat(path.c_str(), &info) == 0 && S_ISREG(info.st_mode)) {
            // Ignore historical sessions but preserve all bytes appended after
            // this synchronous baseline and before RLXKernelAccess build.
            cursor.offset = info.st_size;
            cursor.device = info.st_dev;
            cursor.inode = info.st_ino;
            cursor.discovered = true;
            DSDiagnosticsLog("RelaxinStage",
                             "baseline path=%s size=%lld",
                             path.c_str(),
                             static_cast<long long>(cursor.offset));
        }
        cursors.emplace_back(std::move(cursor));
    }
    DSDiagnosticsLog("RelaxinStage", "monitor candidates=%zu", cursors.size());
    return cursors;
}

void EmitRelaxinStageLines(RelaxinStageLogCursor &cursor) {
    for (;;) {
        const size_t newline = cursor.pending.find('\n');
        if (newline == std::string::npos) break;
        std::string line = cursor.pending.substr(0, newline);
        cursor.pending.erase(0, newline + 1);
        if (!line.empty() && line.back() == '\r') line.pop_back();
        DSDiagnosticsLog("RelaxinStage",
                         "path=%s line=%s",
                         cursor.path.c_str(),
                         line.empty() ? "<empty>" : line.c_str());
    }
    if (cursor.pending.size() > 2048) {
        DSDiagnosticsLog("RelaxinStage",
                         "path=%s partial=%.*s",
                         cursor.path.c_str(),
                         2048,
                         cursor.pending.c_str());
        cursor.pending.erase(0, 2048);
    }
}

void DrainRelaxinStageLog(RelaxinStageLogCursor &cursor) {
    const int descriptor = open(cursor.path.c_str(), O_RDONLY | O_CLOEXEC);
    if (descriptor < 0) {
        if (errno != ENOENT && !cursor.openFailureLogged) {
            DSDiagnosticsLog("RelaxinStage",
                             "open failed path=%s errno=%d error=%s",
                             cursor.path.c_str(), errno, strerror(errno));
            cursor.openFailureLogged = true;
        }
        return;
    }

    struct stat info = {};
    if (fstat(descriptor, &info) != 0 || !S_ISREG(info.st_mode)) {
        close(descriptor);
        return;
    }

    if (!cursor.discovered || cursor.device != info.st_dev ||
        cursor.inode != info.st_ino || info.st_size < cursor.offset) {
        cursor.offset = 0;
        cursor.device = info.st_dev;
        cursor.inode = info.st_ino;
        cursor.pending.clear();
        cursor.discovered = true;
        DSDiagnosticsLog("RelaxinStage",
                         "discovered-or-reset path=%s size=%lld",
                         cursor.path.c_str(),
                         static_cast<long long>(info.st_size));
    }
    cursor.openFailureLogged = false;

    char buffer[1024] = {};
    for (;;) {
        const ssize_t count = pread(descriptor,
                                    buffer,
                                    sizeof(buffer),
                                    cursor.offset);
        if (count <= 0) break;
        cursor.offset += count;
        cursor.pending.append(buffer, static_cast<size_t>(count));
        EmitRelaxinStageLines(cursor);
    }
    close(descriptor);
}

void StartRelaxinStageLogMonitor(void) {
    std::vector<RelaxinStageLogCursor> cursors = MakeRelaxinStageLogCursors();
    const uint64_t generation =
        gStageLogMonitorGeneration.fetch_add(1, std::memory_order_acq_rel) + 1;
    std::thread([generation, cursors = std::move(cursors)]() mutable {
        DSDiagnosticsMarkStep("Relaxin.stage-monitor-thread-enter");
        while (gStageLogMonitorGeneration.load(std::memory_order_acquire) ==
               generation) {
            for (RelaxinStageLogCursor &cursor : cursors) {
                DrainRelaxinStageLog(cursor);
            }
            std::this_thread::sleep_for(std::chrono::milliseconds(50));
        }
        // Capture bytes written immediately before build returned and the stop
        // generation changed, rather than waiting for another polling period.
        for (RelaxinStageLogCursor &cursor : cursors) {
            DrainRelaxinStageLog(cursor);
            if (!cursor.pending.empty()) {
                DSDiagnosticsLog("RelaxinStage",
                                 "path=%s final-partial=%s",
                                 cursor.path.c_str(),
                                 cursor.pending.c_str());
                cursor.pending.clear();
            }
        }
        DSDiagnosticsMarkStep("Relaxin.stage-monitor-thread-exit");
    }).detach();
    DSDiagnosticsMarkStep("Relaxin.stage-monitor-started");
}

void StopRelaxinStageLogMonitor(void) {
    gStageLogMonitorGeneration.fetch_add(1, std::memory_order_acq_rel);
    DSDiagnosticsMarkStep("Relaxin.stage-monitor-stop-requested");
}

NSString *BundledLibraryPath(NSString *name) {
    return [NSBundle.mainBundle pathForResource:name ofType:SJZ_NSSTR("dylib")];
}

void *OpenBundledLibrary(NSString *name) {
    NSString *path = BundledLibraryPath(name);
    if (path.length == 0) {
        DSDiagnosticsLog("Relaxin", "bundled library path missing name=%s",
                         name.UTF8String ?: "<nil>");
        return nullptr;
    }

    DSDiagnosticsLog("Relaxin", "dlopen enter name=%s path=%s",
                     name.UTF8String ?: "<nil>",
                     path.fileSystemRepresentation ?: "<nil>");
    dlerror();
    void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
    const char *error = handle ? nullptr : dlerror();
    DSDiagnosticsLog("Relaxin", "dlopen returned name=%s ready=%d error=%s",
                     name.UTF8String ?: "<nil>",
                     handle ? 1 : 0,
                     error ?: "<none>");
    return handle;
}

void SuppressBundledJailbreakDiagnostics(void *handle) {
#if defined(SJZ_DISABLE_RUNTIME_DIAGNOSTICS) && \
    SJZ_DISABLE_RUNTIME_DIAGNOSTICS != 0
    if (!handle) return;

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
        dlclose(gEngineHandle);
        gEngineHandle = nullptr;
    }
    if (gJailbreakHandle) {
        dlclose(gJailbreakHandle);
        gJailbreakHandle = nullptr;
    }
    if (gXPFHandle) {
        dlclose(gXPFHandle);
        gXPFHandle = nullptr;
    }
    if (gChomaHandle) {
        dlclose(gChomaHandle);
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

id ObjectValueForSelector(id object, const char *selectorName) {
    if (!object || !selectorName) return nil;
    SEL selector = sel_registerName(selectorName);
    if (![object respondsToSelector:selector]) return nil;
    @try {
        return ((id (*)(id, SEL))objc_msgSend)(object, selector);
    } @catch (NSException *exception) {
        DSDiagnosticsLog("Relaxin",
                         "diagnostic selector=%s exception=%s",
                         selectorName,
                         exception.reason.UTF8String ?: "?");
        return nil;
    }
}

NSString *StringValueForSelector(id object, const char *selectorName) {
    id value = ObjectValueForSelector(object, selectorName);
    if (!value) return nil;
    if ([value isKindOfClass:NSString.class]) return (NSString *)value;
    @try {
        return [value description];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

NSInteger IntegerValueForSelector(id object,
                                  const char *selectorName,
                                  NSInteger fallback) {
    if (!object || !selectorName) return fallback;
    SEL selector = sel_registerName(selectorName);
    if (![object respondsToSelector:selector]) return fallback;
    @try {
        return ((NSInteger (*)(id, SEL))objc_msgSend)(object, selector);
    } @catch (NSException *exception) {
        DSDiagnosticsLog("Relaxin",
                         "diagnostic selector=%s exception=%s",
                         selectorName,
                         exception.reason.UTF8String ?: "?");
        return fallback;
    }
}

int IntValueForSelector(id object, const char *selectorName, int fallback) {
    if (!object || !selectorName) return fallback;
    SEL selector = sel_registerName(selectorName);
    if (![object respondsToSelector:selector]) return fallback;
    @try {
        return ((int (*)(id, SEL))objc_msgSend)(object, selector);
    } @catch (NSException *exception) {
        DSDiagnosticsLog("Relaxin",
                         "diagnostic selector=%s exception=%s",
                         selectorName,
                         exception.reason.UTF8String ?: "?");
        return fallback;
    }
}

void LogRelaxinOffsetProfile(id access) {
    id profile = ObjectValueForSelector(access, SJZ_CSTR("offsetProfile"));
    if (!profile) {
        DSDiagnosticsLog("Relaxin", "offset profile=<nil>");
        return;
    }

    NSString *deviceIdentifier =
        StringValueForSelector(profile, SJZ_CSTR("deviceIdentifier"));
    NSString *osBuild = StringValueForSelector(profile, SJZ_CSTR("osBuild"));
    NSString *kernelcacheDigest =
        StringValueForSelector(profile, SJZ_CSTR("kernelcacheDigest"));
    NSString *osVersion = StringValueForSelector(profile, SJZ_CSTR("osVersion"));
    NSString *xnuBuild = StringValueForSelector(profile, SJZ_CSTR("xnuBuild"));
    DSDiagnosticsLog("Relaxin",
                     "offset profile device=%s osBuild=%s digest=%s osVersion=%s xnuBuild=%s",
                     deviceIdentifier.UTF8String ?: "<nil>",
                     osBuild.UTF8String ?: "<nil>",
                     kernelcacheDigest.UTF8String ?: "<nil>",
                     osVersion.UTF8String ?: "<nil>",
                     xnuBuild.UTF8String ?: "<nil>");
}

void LogRelaxinBuildFailure(id access) {
    id failure = ObjectValueForSelector(access, SJZ_CSTR("buildFailure"));
    if (!failure) {
        DSDiagnosticsLog("Relaxin", "buildFailure=<nil>");
        return;
    }

    const NSInteger kind =
        IntegerValueForSelector(failure, SJZ_CSTR("kind"), NSIntegerMin);
    const int status =
        IntValueForSelector(failure, SJZ_CSTR("status"), INT_MIN);
    NSString *description =
        StringValueForSelector(failure, SJZ_CSTR("failureDescription"));
    NSString *reason =
        StringValueForSelector(failure, SJZ_CSTR("failureReason"));
    NSString *recovery =
        StringValueForSelector(failure, SJZ_CSTR("recoverySuggestion"));
    DSDiagnosticsLog("Relaxin",
                     "build failure kind=%lld status=%d description=%s",
                     static_cast<long long>(kind),
                     status,
                     description.UTF8String ?: "<nil>");
    DSDiagnosticsLog("Relaxin",
                     "build failure reason=%s recovery=%s",
                     reason.UTF8String ?: "<nil>",
                     recovery.UTF8String ?: "<nil>");

    id diagnostic = ObjectValueForSelector(failure, SJZ_CSTR("diagnostic"));
    NSString *rendered =
        StringValueForSelector(diagnostic, SJZ_CSTR("renderedValue"));
    if (rendered.length == 0) {
        rendered = StringValueForSelector(diagnostic, SJZ_CSTR("description"));
    }
    DSDiagnosticsLog("Relaxin", "build diagnostic=%s",
                     rendered.UTF8String ?: "<nil>");
}

bool LoadRelaxinLibraries(void) {
    DSDiagnosticsMarkStep("Relaxin.load-libraries-enter");
    gChomaHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinLibChoma"));
    DSDiagnosticsMarkStep(gChomaHandle ? "Relaxin.load-choma-ok"
                                      : "Relaxin.load-choma-fail");
    gXPFHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinLibXPF"));
    DSDiagnosticsMarkStep(gXPFHandle ? "Relaxin.load-xpf-ok"
                                    : "Relaxin.load-xpf-fail");
    gJailbreakHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinLibJailbreak"));
    DSDiagnosticsMarkStep(gJailbreakHandle ? "Relaxin.load-jailbreak-ok"
                                          : "Relaxin.load-jailbreak-fail");
    if (!gChomaHandle || !gXPFHandle || !gJailbreakHandle) {
        DSDiagnosticsLog("Relaxin",
                         "library load failed choma=%d xpf=%d jailbreak=%d",
                         gChomaHandle ? 1 : 0,
                         gXPFHandle ? 1 : 0,
                         gJailbreakHandle ? 1 : 0);
        return false;
    }
    SuppressBundledJailbreakDiagnostics(gJailbreakHandle);
    DSDiagnosticsMarkStep("Relaxin.memory-bind-enter");
    const bool bound = RelaxinMemoryBind(gJailbreakHandle);
    DSDiagnosticsMarkStep(bound ? "Relaxin.memory-bind-ok"
                                : "Relaxin.memory-bind-fail");
    return bound;
}

bool BuildKernelAccess(NSString *kernelPath) {
    DSDiagnosticsMarkStep("Relaxin.kernel-access-enter");
    DSDiagnosticsLog("Relaxin", "kernel access path=%s",
                     kernelPath.fileSystemRepresentation ?: "<nil>");
    // DarkSword/Rocket acquisition mutates global kernel resources and is not
    // safe to run from two HUD processes. Keep a stable, never-unlinked inode
    // locked for the complete Engine bootstrap transaction. Kernel release on
    // process exit handles crashes; a contender fails closed without dlopen or
    // touching the Engine semaphore.
    RelaxinBuildLock buildLock;
    if (!buildLock.Acquire(kernelPath)) return false;

    gEngineHandle = OpenBundledLibrary(SJZ_NSSTR("RelaxinEngine"));
    if (!gEngineHandle) {
        buildLock.SetOutcome("engine-dlopen-fail");
        DSDiagnosticsMarkStep("Relaxin.engine-dlopen-fail");
        return false;
    }
    DSDiagnosticsMarkStep("Relaxin.engine-dlopen-ok");
    (void)InstallRelaxinEngineLogHandler(gEngineHandle);
    ConfigureRelaxinEngineDiagnostics(gEngineHandle);

    Class accessClass = objc_getClass(SJZ_CSTR("RLXKernelAccess"));
    if (!accessClass) {
        buildLock.SetOutcome("class-missing");
        DSDiagnosticsMarkStep("Relaxin.kernel-access-class-missing");
        return false;
    }
    DSDiagnosticsMarkStep("Relaxin.kernel-access-class-ok");

    id allocated = ((id (*)(id, SEL))objc_msgSend)(accessClass, sel_registerName(SJZ_CSTR("alloc")));
    DSDiagnosticsMarkStep("Relaxin.kernel-access-init-enter");
    id access = ((id (*)(id, SEL, id))objc_msgSend)(
        allocated,
        sel_registerName(SJZ_CSTR("initWithKernelcachePath:")),
        kernelPath);
    if (!access) {
        buildLock.SetOutcome("init-fail");
        DSDiagnosticsMarkStep("Relaxin.kernel-access-init-fail");
        return false;
    }
    DSDiagnosticsMarkStep("Relaxin.kernel-access-init-ok");

    StartRelaxinStageLogMonitor();
    DSDiagnosticsMarkStep("Relaxin.kernel-access-build-enter");
    const int buildStatus = ((int (*)(id, SEL))objc_msgSend)(
        access,
        sel_registerName(SJZ_CSTR("build")));
    StopRelaxinStageLogMonitor();
    DSDiagnosticsLog("Relaxin", "kernel access build returned status=%d",
                     buildStatus);
    DSDiagnosticsMarkStep("Relaxin.kernel-access-is-active-enter");
    const BOOL active = ((BOOL (*)(id, SEL))objc_msgSend)(
        access,
        sel_registerName(SJZ_CSTR("isActive")));
    DSDiagnosticsLog("Relaxin", "kernel access isActive returned active=%d",
                     active ? 1 : 0);
    if (buildStatus != 0 || !active) {
        buildLock.SetOutcome("build-fail");
        DSDiagnosticsMarkStep("Relaxin.kernel-access-build-fail");
        LogRelaxinOffsetProfile(access);
        LogRelaxinBuildFailure(access);
        FinalizeKernelAccess(access);
        return false;
    }
    DSDiagnosticsMarkStep("Relaxin.kernel-access-build-ok");
    LogRelaxinOffsetProfile(access);

    DSDiagnosticsMarkStep("Relaxin.memory-activate-enter");
    const bool activated = RelaxinMemoryActivate();
    DSDiagnosticsMarkStep(activated ? "Relaxin.memory-activate-ok"
                                    : "Relaxin.memory-activate-fail");
    if (!activated) {
        buildLock.SetOutcome("activation-fail");
        FinalizeKernelAccess(access);
        return false;
    }

    gKernelAccess = access;
    buildLock.SetOutcome("success");
    DSDiagnosticsMarkStep("Relaxin.kernel-access-ready");
    return true;
}

// iOS 16.6.0/16.6.1 has a dedicated PTE-only bootstrap in the bundled
// libjailbreak runtime.  Do not hand those two builds to DarkSword/Rocket:
// on A14 the engine can remain in its PCB scan loop indefinitely, which leaves
// the HUD child stuck before it can publish its ready notification.
bool IsPDS16BootstrapVersion(void) {
    const NSOperatingSystemVersion version = SJZCurrentOperatingSystemVersion();
    return version.majorVersion == 16 &&
           version.minorVersion == 6 &&
           version.patchVersion <= 1;
}

}

@implementation RelaxinSession

+ (BOOL)startWithKernelPath:(NSString *)kernelPath {
    DSDiagnosticsMarkStep("Relaxin.session-enter");
    DSDiagnosticsLog("Relaxin", "session start kernelPath=%s state=%ld",
                     kernelPath.fileSystemRepresentation ?: "<nil>",
                     static_cast<long>(gSessionState.load(std::memory_order_acquire)));
    RelaxinSessionState current = gSessionState.load(std::memory_order_acquire);
    for (;;) {
        if (current == RelaxinSessionStateReady) {
            DSDiagnosticsMarkStep("Relaxin.session-reuse-ready");
            KFDTargetSetBackend(KFDMemoryBackendRelaxin);
            return YES;
        }
        if (current == RelaxinSessionStateOpening) {
            DSDiagnosticsMarkStep("Relaxin.session-already-opening");
            return NO;
        }
        if (gSessionState.compare_exchange_weak(current,
                                                RelaxinSessionStateOpening,
                                                std::memory_order_acq_rel)) {
            break;
        }
    }

    if (kernelPath.length == 0) {
        DSDiagnosticsMarkStep("Relaxin.kernel-path-empty");
        RelaxinMemoryUnbind();
        CloseLibraries();
        gSessionState.store(RelaxinSessionStateFailed, std::memory_order_release);
        return NO;
    }

    const bool librariesReady = LoadRelaxinLibraries();
    if (!librariesReady) {
        DSDiagnosticsMarkStep("Relaxin.load-libraries-fail");
        RelaxinMemoryUnbind();
        CloseLibraries();
        gSessionState.store(RelaxinSessionStateFailed, std::memory_order_release);
        return NO;
    }
    DSDiagnosticsMarkStep("Relaxin.load-libraries-ok");

    const bool pds16Bootstrap = IsPDS16BootstrapVersion();
    bool ready = false;
    if (pds16Bootstrap) {
        // Keep 16.6.x on the bounded libjailbreak PTE route.  This calls the
        // one-shot primitive already exported by the bundled DS runtime and
        // returns a concrete status instead of entering DarkSword's unbounded
        // socket/PCB discovery loop.
        DSDiagnosticsMarkStep("Relaxin.pds16-pte-enter");
        DSDiagnosticsLog("Relaxin", "PDS 16.6.x PTE-only bootstrap enter");
        ready = RelaxinMemoryTryJailbreakd();
        DSDiagnosticsLog("Relaxin", "PDS 16.6.x PTE-only bootstrap returned ready=%d",
                         ready ? 1 : 0);
        DSDiagnosticsMarkStep(ready ? "Relaxin.pds16-pte-ok"
                                    : "Relaxin.pds16-pte-fail");
    } else {
        // The engine remains the authoritative DS route outside the dedicated
        // 16.6.x PTE window.
        DSDiagnosticsMarkStep("Relaxin.kernel-access-direct-enter");
        ready = BuildKernelAccess(kernelPath);
        DSDiagnosticsMarkStep(ready ? "Relaxin.kernel-access-direct-ok"
                                    : "Relaxin.kernel-access-direct-fail");
    }
    if (!ready) {
        DSDiagnosticsLog("Relaxin", "session bootstrap failed route=%s",
                         pds16Bootstrap ? "pds16-pte" : "kernel-access");
        DSDiagnosticsMarkStep("Relaxin.session-fail");
        RelaxinMemoryUnbind();
        gKernelAccess = nil;
        CloseLibraries();
        gSessionState.store(RelaxinSessionStateFailed, std::memory_order_release);
        return NO;
    }

    KFDTargetSetBackend(KFDMemoryBackendRelaxin);
    gSessionState.store(RelaxinSessionStateReady, std::memory_order_release);
    DSDiagnosticsMarkStep("Relaxin.session-ready");
    return YES;
}

+ (RelaxinSessionState)state {
    return gSessionState.load(std::memory_order_acquire);
}

+ (void)shutdown {
    StopRelaxinStageLogMonitor();
    const RelaxinSessionState state =
        gSessionState.exchange(RelaxinSessionStateClosed, std::memory_order_acq_rel);
    if (state == RelaxinSessionStateIdle || state == RelaxinSessionStateClosed) return;

    KFDTargetReset();
    RelaxinMemoryUnbind();
    if (gKernelAccess) {
        FinalizeKernelAccess(gKernelAccess);
        gKernelAccess = nil;
    }
    CloseLibraries();
}

@end
