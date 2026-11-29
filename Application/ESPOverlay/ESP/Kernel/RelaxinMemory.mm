#include "RelaxinMemory.h"
#include "Protection/ProtectedStrings.h"
#include "../RuntimeOSVersion.h"

#import <Foundation/Foundation.h>

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <mach/vm_prot.h>
#include <os/lock.h>
#include <sys/sysctl.h>
#include <unistd.h>

extern "C" {
kern_return_t mach_vm_write(vm_map_t targetTask,
                            mach_vm_address_t address,
                            vm_offset_t data,
                            mach_msg_type_number_t dataCount);
void DSDiagnosticsLog(const char *component, const char *format, ...)
    __attribute__((format(printf, 2, 3)));
void DSDiagnosticsMarkStep(const char *step);
}

namespace {
constexpr int kProcPIDRegionInfo = 7;

struct ProcRegionInfo {
    uint32_t protection;
    uint32_t maxProtection;
    uint32_t inheritance;
    uint32_t flags;
    uint64_t offset;
    uint32_t behavior;
    uint32_t userWiredCount;
    uint32_t userTag;
    uint32_t pagesResident;
    uint32_t pagesSharedNowPrivate;
    uint32_t pagesSwappedOut;
    uint32_t pagesDirtied;
    uint32_t refCount;
    uint32_t shadowDepth;
    uint32_t shareMode;
    uint32_t privatePagesResident;
    uint32_t sharedPagesResident;
    uint32_t objectID;
    uint32_t depth;
    uint64_t address;
    uint64_t size;
};

using InitializePrimitivesFn = int (*)(void);
using InitializePTEOnlyFn = int (*)(void);
using DeviceSupportsPTEFn = bool (*)(void);
using ProcFindFn = uint64_t (*)(pid_t);
using ProcSelfFn = uint64_t (*)(void);
using ProcReadFn = int (*)(uint64_t, const void *, void *, size_t);
using ProcWriteFn = int (*)(uint64_t, const void *, const void *, size_t);
using ProcGetCSFlagsFn = uint32_t (*)(uint64_t);
using ProcCSFlagsSetFn = void (*)(uint64_t, uint32_t);
using ProcListAllPidsFn = int (*)(void *, int);
using ProcNameFn = int (*)(int, void *, uint32_t);
using ProcPIDInfoFn = int (*)(int, int, uint64_t, void *, int);

struct RelaxinAPI {
    void *library = nullptr;
    InitializePrimitivesFn initializePrimitives = nullptr;
    InitializePTEOnlyFn initializePTEOnly = nullptr;
    DeviceSupportsPTEFn deviceSupportsPTE = nullptr;
    ProcFindFn procFind = nullptr;
    ProcSelfFn procSelf = nullptr;
    ProcReadFn procRead = nullptr;
    ProcWriteFn procWrite = nullptr;
    ProcGetCSFlagsFn procGetCSFlags = nullptr;
    ProcCSFlagsSetFn procCSFlagsSet = nullptr;
    ProcListAllPidsFn procListAllPids = nullptr;
    ProcNameFn procName = nullptr;
    ProcPIDInfoFn procPIDInfo = nullptr;
};

bool IsPDS16BootstrapVersion(NSOperatingSystemVersion version) {
    return version.majorVersion == 16 &&
           version.minorVersion == 6 &&
           version.patchVersion <= 1;
}

os_unfair_lock gAPILock = OS_UNFAIR_LOCK_INIT;
RelaxinAPI gAPI;
std::atomic_bool gReady{false};
std::atomic_bool gWriteReady{false};
std::atomic_bool gProcWriteOK{false};
std::atomic_bool gTaskWriteOK{false};

// Cached task port for the last successfully prepared target.
os_unfair_lock gTaskPortLock = OS_UNFAIR_LOCK_INIT;
mach_port_t gTaskPort = MACH_PORT_NULL;
pid_t gTaskPortPID = -1;
uint64_t gTaskPortProc = 0;

RelaxinAPI CopyAPI(void) {
    os_unfair_lock_lock(&gAPILock);
    const RelaxinAPI api = gAPI;
    os_unfair_lock_unlock(&gAPILock);
    return api;
}

template <typename T>
T LoadSymbol(void *handle, const char *name) {
    return reinterpret_cast<T>(dlsym(handle, name));
}

void ClearTaskPortLocked(void) {
    if (gTaskPort != MACH_PORT_NULL) {
        mach_port_deallocate(mach_task_self(), gTaskPort);
        gTaskPort = MACH_PORT_NULL;
    }
    gTaskPortPID = -1;
    gTaskPortProc = 0;
}

void ClearTaskPort(void) {
    os_unfair_lock_lock(&gTaskPortLock);
    ClearTaskPortLocked();
    os_unfair_lock_unlock(&gTaskPortLock);
}

pid_t FindPID(const RelaxinAPI &api, const char *processName) {
    if (!api.procListAllPids || !api.procName || !processName) return -1;

    int capacity = api.procListAllPids(nullptr, 0);
    if (capacity <= 0) capacity = 2048;

    pid_t *pids = static_cast<pid_t *>(calloc(static_cast<size_t>(capacity),
                                               sizeof(pid_t)));
    if (!pids) return -1;

    const int count = api.procListAllPids(pids,
                                          capacity * static_cast<int>(sizeof(pid_t)));
    pid_t result = -1;
    for (int index = 0; index < count; ++index) {
        const pid_t pid = pids[index];
        if (pid <= 1) continue;

        char name[256] = {};
        if (api.procName(pid, name, sizeof(name)) <= 0) continue;
        if (strcmp(name, processName) == 0) {
            result = pid;
            break;
        }
    }

    free(pids);
    return result;
}

uint64_t FindExecutableBase(const RelaxinAPI &api, pid_t pid, uint64_t proc) {
    if (!api.procPIDInfo || !api.procRead || pid <= 0 || proc == 0) return 0;

    uint64_t cursor = 0;
    for (int regionIndex = 0; regionIndex < 16384; ++regionIndex) {
        ProcRegionInfo region = {};
        const int bytes = api.procPIDInfo(pid,
                                          kProcPIDRegionInfo,
                                          cursor,
                                          &region,
                                          sizeof(region));
        if (bytes < static_cast<int>(sizeof(region)) || region.size == 0) break;

        if ((region.protection & VM_PROT_EXECUTE) != 0 &&
            region.address >= 0x100000000ULL) {
            mach_header_64 header = {};
            if (api.procRead(proc,
                             reinterpret_cast<const void *>(region.address),
                             &header,
                             sizeof(header)) == 0 &&
                header.magic == MH_MAGIC_64 &&
                header.filetype == MH_EXECUTE) {
                return region.address;
            }
        }

        const uint64_t next = region.address + region.size;
        if (next <= cursor) break;
        cursor = next;
    }
    return 0;
}

int ProcWriteOnce(const RelaxinAPI &api,
                  uint64_t proc,
                  uint64_t address,
                  const void *buffer,
                  size_t size) {
    if (!api.procWrite || proc == 0 || !buffer || size == 0) return -2;
    return api.procWrite(proc,
                         reinterpret_cast<const void *>(address),
                         buffer,
                         size);
}

int TaskPortWriteOnce(mach_port_t task,
                      uint64_t address,
                      const void *buffer,
                      size_t size) {
    if (task == MACH_PORT_NULL || !buffer || size == 0 || size > 0x100000) {
        return -3;
    }
    const kern_return_t kr = mach_vm_write(
        task,
        static_cast<mach_vm_address_t>(address),
        reinterpret_cast<vm_offset_t>(const_cast<void *>(buffer)),
        static_cast<mach_msg_type_number_t>(size));
    return kr == KERN_SUCCESS ? 0 : static_cast<int>(kr);
}

bool SelfTestProcWrite(const RelaxinAPI &api, uint64_t selfProc) {
    if (!api.procWrite || !api.procRead || selfProc == 0) return false;

    uint64_t marker = 0x524c585752495445ULL; // "RLXWRITE"
    const uint64_t original = marker;
    const uint64_t flipped = ~original;
    const uintptr_t address = reinterpret_cast<uintptr_t>(&marker);

    if (ProcWriteOnce(api, selfProc, address, &flipped, sizeof(flipped)) != 0) {
        return false;
    }
    uint64_t check = 0;
    const bool ok = api.procRead(selfProc,
                                 reinterpret_cast<const void *>(address),
                                 &check,
                                 sizeof(check)) == 0 &&
                    check == flipped;
    // Always restore.
    (void)ProcWriteOnce(api, selfProc, address, &original, sizeof(original));
    marker = original;
    return ok;
}

bool SelfTestTaskWrite(void) {
    uint64_t marker = 0x524c5854534b5752ULL; // "RLXTSKWR"
    const uint64_t original = marker;
    const uint64_t flipped = ~original;
    const uintptr_t address = reinterpret_cast<uintptr_t>(&marker);
    if (TaskPortWriteOnce(mach_task_self(), address, &flipped, sizeof(flipped)) != 0) {
        return false;
    }
    const bool ok = marker == flipped;
    marker = original;
    return ok;
}

int PrepareTaskPortAccessInternal(const RelaxinAPI &api,
                                  pid_t expectedPID,
                                  uint64_t targetHandle,
                                  uint32_t *selfCSFlagsOut,
                                  uint32_t *targetCSFlagsOut) {
    constexpr uint32_t kCSGetTaskAllow = 0x00000004u;
    constexpr uint32_t kCSPlatformBinary = 0x04000000u;
    constexpr uint32_t kCSDebugged = 0x10000000u;
    if (selfCSFlagsOut) *selfCSFlagsOut = 0;
    if (targetCSFlagsOut) *targetCSFlagsOut = 0;
    if (expectedPID <= 0 || targetHandle == 0) return -1;
    if (!api.procFind || !api.procGetCSFlags || !api.procCSFlagsSet) return -2;
    if (api.procFind(expectedPID) != targetHandle) return -3;

    uint64_t selfProc = 0;
    if (api.procSelf) {
        selfProc = api.procSelf();
    }
    if (selfProc == 0 && api.procFind) {
        selfProc = api.procFind(getpid());
    }
    if (selfProc == 0) return -4;

    const uint32_t selfRequired =
        kCSPlatformBinary | kCSGetTaskAllow | kCSDebugged;
    const uint32_t targetRequired = kCSGetTaskAllow | kCSDebugged;
    api.procCSFlagsSet(selfProc, selfRequired);
    api.procCSFlagsSet(targetHandle, targetRequired);
    const uint32_t selfFlags = api.procGetCSFlags(selfProc);
    const uint32_t targetFlags = api.procGetCSFlags(targetHandle);
    if (selfCSFlagsOut) *selfCSFlagsOut = selfFlags;
    if (targetCSFlagsOut) *targetCSFlagsOut = targetFlags;
    if ((selfFlags & selfRequired) != selfRequired) return -5;
    if ((targetFlags & targetRequired) != targetRequired) return -6;
    return 0;
}

mach_port_t AcquireTaskPort(const RelaxinAPI &api,
                            pid_t pid,
                            uint64_t proc) {
    if (pid <= 0 || proc == 0) return MACH_PORT_NULL;

    os_unfair_lock_lock(&gTaskPortLock);
    if (gTaskPort != MACH_PORT_NULL &&
        gTaskPortPID == pid &&
        gTaskPortProc == proc) {
        const mach_port_t cached = gTaskPort;
        os_unfair_lock_unlock(&gTaskPortLock);
        return cached;
    }
    ClearTaskPortLocked();
    os_unfair_lock_unlock(&gTaskPortLock);

    uint32_t selfFlags = 0;
    uint32_t targetFlags = 0;
    const int prep = PrepareTaskPortAccessInternal(api,
                                                   pid,
                                                   proc,
                                                   &selfFlags,
                                                   &targetFlags);
    if (prep != 0) {
        static std::atomic_bool sPrepLogged{false};
        if (!sPrepLogged.exchange(true, std::memory_order_relaxed)) {
            DSDiagnosticsLog(
                "relaxin-write",
                "task-port prep failed status=%d pid=%d selfCS=0x%x targetCS=0x%x "
                "hasCSAPI=%d",
                prep,
                static_cast<int>(pid),
                selfFlags,
                targetFlags,
                (api.procGetCSFlags && api.procCSFlagsSet) ? 1 : 0);
        }
        // Still try task_for_pid — some runtimes already allow it.
    }

    mach_port_t task = MACH_PORT_NULL;
    const kern_return_t kr = task_for_pid(mach_task_self(), pid, &task);
    if (kr != KERN_SUCCESS || task == MACH_PORT_NULL) {
        static std::atomic_bool sTfpLogged{false};
        if (!sTfpLogged.exchange(true, std::memory_order_relaxed)) {
            DSDiagnosticsLog(
                "relaxin-write",
                "task_for_pid failed pid=%d kr=0x%x prep=%d",
                static_cast<int>(pid),
                static_cast<unsigned>(kr),
                prep);
        }
        return MACH_PORT_NULL;
    }

    os_unfair_lock_lock(&gTaskPortLock);
    if (gTaskPort != MACH_PORT_NULL &&
        gTaskPortPID == pid &&
        gTaskPortProc == proc) {
        mach_port_deallocate(mach_task_self(), task);
        task = gTaskPort;
    } else {
        ClearTaskPortLocked();
        gTaskPort = task;
        gTaskPortPID = pid;
        gTaskPortProc = proc;
    }
    os_unfair_lock_unlock(&gTaskPortLock);
    return task;
}
} // namespace

bool RelaxinMemoryBind(void *libjailbreakHandle) {
    DSDiagnosticsMarkStep("RelaxinMemory.bind-enter");
    if (!libjailbreakHandle) {
        DSDiagnosticsMarkStep("RelaxinMemory.bind-null-handle");
        return false;
    }

    RelaxinAPI api = {};
    api.library = libjailbreakHandle;
    api.initializePrimitives =
        LoadSymbol<InitializePrimitivesFn>(libjailbreakHandle,
                                           SJZ_CSTR("jbclient_initialize_primitives"));
    api.initializePTEOnly =
        LoadSymbol<InitializePTEOnlyFn>(libjailbreakHandle,
                                        SJZ_CSTR("jbclient_initialize_primitives_pte_only"));
    api.deviceSupportsPTE =
        LoadSymbol<DeviceSupportsPTEFn>(libjailbreakHandle,
                                        SJZ_CSTR("device_supports_physrw_pte"));
    api.procFind = LoadSymbol<ProcFindFn>(libjailbreakHandle, SJZ_CSTR("proc_find"));
    api.procSelf = LoadSymbol<ProcSelfFn>(libjailbreakHandle, SJZ_CSTR("proc_self"));
    api.procRead = LoadSymbol<ProcReadFn>(libjailbreakHandle, SJZ_CSTR("proc_vreadbuf"));
    api.procWrite = LoadSymbol<ProcWriteFn>(libjailbreakHandle, SJZ_CSTR("proc_vwritebuf"));
    api.procGetCSFlags = LoadSymbol<ProcGetCSFlagsFn>(
        libjailbreakHandle, SJZ_CSTR("proc_getcsflags"));
    api.procCSFlagsSet = LoadSymbol<ProcCSFlagsSetFn>(
        libjailbreakHandle, SJZ_CSTR("proc_csflags_set"));
    api.procListAllPids =
        LoadSymbol<ProcListAllPidsFn>(RTLD_DEFAULT, SJZ_CSTR("proc_listallpids"));
    api.procName = LoadSymbol<ProcNameFn>(RTLD_DEFAULT, SJZ_CSTR("proc_name"));
    api.procPIDInfo = LoadSymbol<ProcPIDInfoFn>(RTLD_DEFAULT, SJZ_CSTR("proc_pidinfo"));

    DSDiagnosticsLog(
        "RelaxinMemory",
        "symbols init=%d pteInit=%d pteSupport=%d procFind=%d procSelf=%d "
        "procRead=%d procWrite=%d procCS=%d listPids=%d procName=%d procPIDInfo=%d",
        api.initializePrimitives ? 1 : 0,
        api.initializePTEOnly ? 1 : 0,
        api.deviceSupportsPTE ? 1 : 0,
        api.procFind ? 1 : 0,
        api.procSelf ? 1 : 0,
        api.procRead ? 1 : 0,
        api.procWrite ? 1 : 0,
        (api.procGetCSFlags && api.procCSFlagsSet) ? 1 : 0,
        api.procListAllPids ? 1 : 0,
        api.procName ? 1 : 0,
        api.procPIDInfo ? 1 : 0);

    if (!api.procFind || !api.procRead || !api.procListAllPids ||
        !api.procName || !api.procPIDInfo) {
        DSDiagnosticsMarkStep("RelaxinMemory.bind-required-symbol-missing");
        return false;
    }

    os_unfair_lock_lock(&gAPILock);
    gAPI = api;
    os_unfair_lock_unlock(&gAPILock);
    gReady.store(false, std::memory_order_release);
    gWriteReady.store(false, std::memory_order_release);
    gProcWriteOK.store(false, std::memory_order_release);
    gTaskWriteOK.store(false, std::memory_order_release);
    ClearTaskPort();
    DSDiagnosticsMarkStep("RelaxinMemory.bind-ok");
    return true;
}

bool RelaxinMemoryTryJailbreakd(void) {
    DSDiagnosticsMarkStep("RelaxinMemory.jailbreakd-enter");
    const RelaxinAPI api = CopyAPI();
    NSOperatingSystemVersion version = SJZCurrentOperatingSystemVersion();
    const bool preferPTEOnly = IsPDS16BootstrapVersion(version);
    DSDiagnosticsLog("RelaxinMemory", "jailbreakd OS=%ld.%ld.%ld preferPTEOnly=%d",
                     static_cast<long>(version.majorVersion),
                     static_cast<long>(version.minorVersion),
                     static_cast<long>(version.patchVersion),
                     preferPTEOnly ? 1 : 0);
    int status = -1;
    if (preferPTEOnly) {
        // The legacy primitive promotion is the rebooting path on 16.6.x.
        // RelaxinSession treats a failed PTE bootstrap as a terminal failure.
        if (!api.initializePTEOnly) {
            DSDiagnosticsMarkStep("RelaxinMemory.pte-init-symbol-missing");
            return false;
        }
        if (api.deviceSupportsPTE) {
            DSDiagnosticsMarkStep("RelaxinMemory.pte-support-probe-enter");
            const bool supported = api.deviceSupportsPTE();
            DSDiagnosticsLog("RelaxinMemory", "PTE support probe returned supported=%d",
                             supported ? 1 : 0);
            if (!supported) {
                DSDiagnosticsMarkStep("RelaxinMemory.pte-unsupported");
                return false;
            }
        } else {
            DSDiagnosticsMarkStep("RelaxinMemory.pte-support-probe-unavailable");
        }
        DSDiagnosticsMarkStep("RelaxinMemory.pte-init-enter");
        status = api.initializePTEOnly();
        DSDiagnosticsLog("RelaxinMemory", "PTE init returned status=%d", status);
        if (status != 0) {
            DSDiagnosticsMarkStep("RelaxinMemory.pte-init-fail");
            return false;
        }
    } else if (api.initializePrimitives) {
        DSDiagnosticsMarkStep("RelaxinMemory.primitive-init-enter");
        status = api.initializePrimitives();
        DSDiagnosticsLog("RelaxinMemory", "primitive init returned status=%d", status);
    }
    if (status != 0) {
        DSDiagnosticsMarkStep("RelaxinMemory.jailbreakd-init-fail");
        return false;
    }
    DSDiagnosticsMarkStep("RelaxinMemory.jailbreakd-activate-enter");
    const bool activated = RelaxinMemoryActivate();
    DSDiagnosticsMarkStep(activated ? "RelaxinMemory.jailbreakd-activate-ok"
                                    : "RelaxinMemory.jailbreakd-activate-fail");
    return activated;
}

bool RelaxinMemoryActivate(void) {
    DSDiagnosticsMarkStep("RelaxinMemory.activate-enter");
    const RelaxinAPI api = CopyAPI();
    if (!api.procFind || !api.procRead) {
        DSDiagnosticsMarkStep("RelaxinMemory.activate-api-missing");
        return false;
    }

    DSDiagnosticsMarkStep("RelaxinMemory.activate-proc-find-enter");
    const uint64_t selfProc = api.procFind(getpid());
    DSDiagnosticsLog("RelaxinMemory", "self proc lookup returned proc=0x%llx",
                     static_cast<unsigned long long>(selfProc));
    if (selfProc == 0) {
        DSDiagnosticsMarkStep("RelaxinMemory.activate-proc-find-fail");
        return false;
    }

    const uint64_t marker = 0x524c584d454d4f52ULL;
    uint64_t check = 0;
    const uintptr_t markerAddress = reinterpret_cast<uintptr_t>(&marker);
    DSDiagnosticsMarkStep("RelaxinMemory.activate-self-read-enter");
    const int readStatus = api.procRead(selfProc,
                                        reinterpret_cast<const void *>(markerAddress),
                                        &check,
                                        sizeof(check));
    DSDiagnosticsLog("RelaxinMemory",
                     "self read returned status=%d markerMatch=%d",
                     readStatus,
                     check == marker ? 1 : 0);
    if (readStatus != 0 || check != marker) {
        DSDiagnosticsMarkStep("RelaxinMemory.activate-self-read-fail");
        return false;
    }

    DSDiagnosticsMarkStep("RelaxinMemory.activate-write-tests-enter");
    const bool procWriteOK = SelfTestProcWrite(api, selfProc);
    const bool taskWriteOK = SelfTestTaskWrite();
    gProcWriteOK.store(procWriteOK, std::memory_order_release);
    gTaskWriteOK.store(taskWriteOK, std::memory_order_release);
    gWriteReady.store(procWriteOK || taskWriteOK, std::memory_order_release);

    DSDiagnosticsLog(
        "relaxin-write",
        "activate self-test procWriteSym=%d procWriteOK=%d taskWriteOK=%d "
        "csAPI=%d writeReady=%d",
        api.procWrite ? 1 : 0,
        procWriteOK ? 1 : 0,
        taskWriteOK ? 1 : 0,
        (api.procGetCSFlags && api.procCSFlagsSet) ? 1 : 0,
        (procWriteOK || taskWriteOK) ? 1 : 0);

    gReady.store(true, std::memory_order_release);
    DSDiagnosticsMarkStep("RelaxinMemory.activate-ready");
    return true;
}

void RelaxinMemoryUnbind(void) {
    gReady.store(false, std::memory_order_release);
    gWriteReady.store(false, std::memory_order_release);
    gProcWriteOK.store(false, std::memory_order_release);
    gTaskWriteOK.store(false, std::memory_order_release);
    ClearTaskPort();
    os_unfair_lock_lock(&gAPILock);
    gAPI = {};
    os_unfair_lock_unlock(&gAPILock);
}

bool RelaxinMemoryIsReady(void) {
    return gReady.load(std::memory_order_acquire);
}

bool RelaxinMemoryWriteIsReady(void) {
    return gWriteReady.load(std::memory_order_acquire);
}

bool RelaxinMemoryFindTarget(const char *processName,
                             pid_t *pidOut,
                             uint64_t *procOut,
                             uint64_t *imageBaseOut) {
    if (!RelaxinMemoryIsReady() || !processName || processName[0] == '\0') {
        return false;
    }

    const RelaxinAPI api = CopyAPI();
    const pid_t pid = FindPID(api, processName);
    if (pid <= 0) return false;

    const uint64_t proc = api.procFind(pid);
    if (proc == 0) return false;

    const uint64_t imageBase = FindExecutableBase(api, pid, proc);
    if (imageBase == 0) return false;

    if (pidOut) *pidOut = pid;
    if (procOut) *procOut = proc;
    if (imageBaseOut) *imageBaseOut = imageBase;
    return true;
}

bool RelaxinMemoryTargetIsAlive(const char *processName,
                                pid_t expectedPID,
                                uint64_t expectedProc) {
    if (!RelaxinMemoryIsReady() || expectedPID <= 0 || expectedProc == 0) return false;
    const RelaxinAPI api = CopyAPI();
    const pid_t pid = FindPID(api, processName);
    return pid == expectedPID && api.procFind(pid) == expectedProc;
}

int RelaxinMemoryPrepareTaskPortAccess(pid_t expectedPID,
                                       uint64_t targetHandle,
                                       uint32_t *selfCSFlagsOut,
                                       uint32_t *targetCSFlagsOut) {
    if (!RelaxinMemoryIsReady()) return -1;
    return PrepareTaskPortAccessInternal(CopyAPI(),
                                         expectedPID,
                                         targetHandle,
                                         selfCSFlagsOut,
                                         targetCSFlagsOut);
}

int RelaxinMemoryRead(uint64_t proc,
                      uint64_t address,
                      void *buffer,
                      size_t size) {
    if (!RelaxinMemoryIsReady() || proc == 0 || !buffer || size == 0) return -1;
    const RelaxinAPI api = CopyAPI();
    return api.procRead(proc,
                        reinterpret_cast<const void *>(address),
                        buffer,
                        size);
}

int RelaxinMemoryWrite(uint64_t proc,
                       uint64_t address,
                       const void *buffer,
                       size_t size) {
    // Without a pid we can only use proc_vwritebuf.
    return RelaxinMemoryWriteEx(proc, -1, address, buffer, size);
}

int RelaxinMemoryWriteEx(uint64_t proc,
                         pid_t pid,
                         uint64_t address,
                         const void *buffer,
                         size_t size) {
    if (!RelaxinMemoryIsReady() || proc == 0 || !buffer || size == 0) return -1;
    const RelaxinAPI api = CopyAPI();

    // Prefer physical process write when self-test passed or symbol exists.
    if (api.procWrite) {
        const int procStatus = ProcWriteOnce(api, proc, address, buffer, size);
        if (procStatus == 0) {
            gProcWriteOK.store(true, std::memory_order_release);
            gWriteReady.store(true, std::memory_order_release);
            return 0;
        }
        // Fall through to task-port path when physwrite is incomplete on 17.
        static std::atomic_bool sProcFailLogged{false};
        if (!sProcFailLogged.exchange(true, std::memory_order_relaxed)) {
            DSDiagnosticsLog(
                "relaxin-write",
                "proc_vwritebuf failed status=%d pid=%d addr=0x%llx size=%zu "
                "hasTaskFallback=%d",
                procStatus,
                static_cast<int>(pid),
                static_cast<unsigned long long>(address),
                size,
                pid > 0 ? 1 : 0);
        }
        if (pid <= 0) return procStatus;
    } else if (pid <= 0) {
        return -2;
    }

    const mach_port_t task = AcquireTaskPort(api, pid, proc);
    if (task == MACH_PORT_NULL) return -3;

    const int taskStatus = TaskPortWriteOnce(task, address, buffer, size);
    if (taskStatus == 0) {
        gTaskWriteOK.store(true, std::memory_order_release);
        gWriteReady.store(true, std::memory_order_release);
        return 0;
    }

    // Drop stale port and retry once.
    ClearTaskPort();
    const mach_port_t retryTask = AcquireTaskPort(api, pid, proc);
    if (retryTask == MACH_PORT_NULL) return taskStatus;
    const int retryStatus = TaskPortWriteOnce(retryTask, address, buffer, size);
    if (retryStatus == 0) {
        gTaskWriteOK.store(true, std::memory_order_release);
        gWriteReady.store(true, std::memory_order_release);
        return 0;
    }

    static std::atomic_bool sTaskFailLogged{false};
    if (!sTaskFailLogged.exchange(true, std::memory_order_relaxed)) {
        DSDiagnosticsLog(
            "relaxin-write",
            "task-port write failed status=%d pid=%d addr=0x%llx size=%zu",
            retryStatus,
            static_cast<int>(pid),
            static_cast<unsigned long long>(address),
            size);
    }
    return retryStatus;
}
