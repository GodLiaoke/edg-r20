#include "KFDMemory.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <cstring>
#include <memory>
#include <new>
#include <os/lock.h>

#include "RelaxinMemory.h"

extern "C" {
#include "process.h"
#include "primitives.h"
}

namespace {
constexpr uint64_t kMinimumTargetAddress = 0x100000000ULL;
constexpr uint64_t kMaximumTargetAddress = 0x3FFFFFFFFFULL;
constexpr size_t kMaximumTransferSize = 2 * 1024 * 1024;
constexpr size_t kReadWindowSize = 0x400;
constexpr size_t kReadWindowSlots = 128;
constexpr size_t kReadWindowThreshold = 0x100;

struct TargetState {
    char processName[256]{};
    pid_t pid = -1;
    uint64_t task = 0;
    uint64_t imageBase = 0;
    uint64_t generation = 1;
    KFDMemoryBackend backend = KFDMemoryBackendNone;
};

struct FrameReadContext {
    bool active = false;
    bool fastKFDLocked = false;
    TargetState target{};
    KFDMemoryBackend backend = KFDMemoryBackendNone;
    size_t pageSize = 0x4000;
    uint64_t epoch = 1;
    std::array<uint64_t, kReadWindowSlots> windowTags{};
    std::array<uint64_t, kReadWindowSlots> windowEpochs{};
    std::unique_ptr<uint8_t[]> windowData;
    uint64_t successfulReads = 0;
    uint64_t failedReads = 0;
    uint64_t bytesRead = 0;
    uint64_t backendReads = 0;
    uint64_t readCacheHits = 0;
    uint64_t readCacheMisses = 0;
};

os_unfair_lock gTargetLock = OS_UNFAIR_LOCK_INIT;
os_unfair_lock gFastKFDLock = OS_UNFAIR_LOCK_INIT;
TargetState gTarget;
thread_local FrameReadContext gFrameReadContext;
std::atomic<KFDMemoryBackend> gBackend{KFDMemoryBackendKFD};
std::atomic<size_t> gPageSize{0x4000};
std::atomic<uint64_t> gFastKFDTask{0};
std::atomic<uint64_t> gTargetGeneration{1};
std::atomic<uint64_t> gFrame{0};
std::atomic<uint64_t> gSuccessfulReads{0};
std::atomic<uint64_t> gFailedReads{0};
std::atomic<uint64_t> gBytesRead{0};
std::atomic<uint64_t> gBackendReads{0};
std::atomic<uint64_t> gReadCacheHits{0};
std::atomic<uint64_t> gReadCacheMisses{0};

void ResetReadStatistics(void) {
    gFrame.store(0, std::memory_order_relaxed);
    gSuccessfulReads.store(0, std::memory_order_relaxed);
    gFailedReads.store(0, std::memory_order_relaxed);
    gBytesRead.store(0, std::memory_order_relaxed);
    gBackendReads.store(0, std::memory_order_relaxed);
    gReadCacheHits.store(0, std::memory_order_relaxed);
    gReadCacheMisses.store(0, std::memory_order_relaxed);
}

TargetState CopyTargetState(void) {
    os_unfair_lock_lock(&gTargetLock);
    const TargetState snapshot = gTarget;
    os_unfair_lock_unlock(&gTargetLock);
    return snapshot;
}

void ClearTargetStateLocked(void) {
    const uint64_t nextGeneration = gTarget.generation + 1;
    gTarget = {};
    gTarget.pid = -1;
    gTarget.generation = nextGeneration == 0 ? 1 : nextGeneration;
}

void FlushFrameReadStatistics(FrameReadContext &context) {
    if (context.successfulReads != 0) {
        gSuccessfulReads.fetch_add(context.successfulReads, std::memory_order_relaxed);
    }
    if (context.failedReads != 0) {
        gFailedReads.fetch_add(context.failedReads, std::memory_order_relaxed);
    }
    if (context.bytesRead != 0) {
        gBytesRead.fetch_add(context.bytesRead, std::memory_order_relaxed);
    }
    if (context.backendReads != 0) {
        gBackendReads.fetch_add(context.backendReads, std::memory_order_relaxed);
    }
    if (context.readCacheHits != 0) {
        gReadCacheHits.fetch_add(context.readCacheHits, std::memory_order_relaxed);
    }
    if (context.readCacheMisses != 0) {
        gReadCacheMisses.fetch_add(context.readCacheMisses, std::memory_order_relaxed);
    }
    context.successfulReads = 0;
    context.failedReads = 0;
    context.bytesRead = 0;
    context.backendReads = 0;
    context.readCacheHits = 0;
    context.readCacheMisses = 0;
}

void RecordReadResult(int result, size_t size) {
    FrameReadContext &context = gFrameReadContext;
    if (context.active) {
        if (result == 0) {
            ++context.successfulReads;
            context.bytesRead += size;
        } else {
            ++context.failedReads;
        }
        return;
    }
    if (result == 0) {
        gSuccessfulReads.fetch_add(1, std::memory_order_relaxed);
        gBytesRead.fetch_add(size, std::memory_order_relaxed);
    } else {
        gFailedReads.fetch_add(1, std::memory_order_relaxed);
    }
}

void RecordBackendRead(void) {
    if (gFrameReadContext.active) {
        ++gFrameReadContext.backendReads;
    } else {
        gBackendReads.fetch_add(1, std::memory_order_relaxed);
    }
}

size_t ReadWindowIndex(uint64_t windowBase) {
    uint64_t value = windowBase >> 10;
    value ^= value >> 17;
    value *= 0x9E3779B185EBCA87ULL;
    value ^= value >> 29;
    return (size_t)(value & (kReadWindowSlots - 1));
}

int ReadRelaxinWithFrameCache(const TargetState &target,
                              uint64_t address,
                              void *buffer,
                              size_t size) {
    FrameReadContext &context = gFrameReadContext;
    if (!context.active || context.backend != KFDMemoryBackendRelaxin ||
        size > kReadWindowThreshold) {
        RecordBackendRead();
        return RelaxinMemoryRead(target.task, address, buffer, size);
    }

    const uint64_t windowBase = address & ~((uint64_t)kReadWindowSize - 1ULL);
    const size_t windowOffset = (size_t)(address - windowBase);
    if (windowOffset + size > kReadWindowSize ||
        !KFDTargetAddressIsValid(windowBase, kReadWindowSize)) {
        RecordBackendRead();
        return RelaxinMemoryRead(target.task, address, buffer, size);
    }

    if (!context.windowData) {
        context.windowData.reset(
            new (std::nothrow) uint8_t[kReadWindowSlots * kReadWindowSize]);
    }
    if (!context.windowData) {
        RecordBackendRead();
        return RelaxinMemoryRead(target.task, address, buffer, size);
    }

    const size_t slot = ReadWindowIndex(windowBase);
    uint8_t *slotData = context.windowData.get() + slot * kReadWindowSize;
    if (context.windowEpochs[slot] == context.epoch &&
        context.windowTags[slot] == windowBase) {
        ++context.readCacheHits;
        std::memcpy(buffer, slotData + windowOffset, size);
        return 0;
    }

    ++context.readCacheMisses;
    RecordBackendRead();
    const int windowResult = RelaxinMemoryRead(target.task,
                                                windowBase,
                                                slotData,
                                                kReadWindowSize);
    if (windowResult == 0) {
        context.windowTags[slot] = windowBase;
        context.windowEpochs[slot] = context.epoch;
        std::memcpy(buffer, slotData + windowOffset, size);
        return 0;
    }

    context.windowEpochs[slot] = 0;
    RecordBackendRead();
    return RelaxinMemoryRead(target.task, address, buffer, size);
}

bool ResolveTarget(KFDMemoryBackend backend,
                   const char *processName,
                   pid_t *pid,
                   uint64_t *task,
                   uint64_t *imageBase) {
    if (backend == KFDMemoryBackendRelaxin) {
        return RelaxinMemoryFindTarget(processName, pid, task, imageBase);
    }
    if (backend == KFDMemoryBackendKFD) {
        return ljb_process_info_for_process_name(processName, pid, task, imageBase);
    }
    return false;
}

int TransferTargetPages(uint64_t task,
                        uint64_t address,
                        void *buffer,
                        size_t size,
                        bool write) {
    uint8_t *cursor = static_cast<uint8_t *>(buffer);
    size_t remaining = size;
    const size_t pageSize = gPageSize.load(std::memory_order_acquire);
    if (pageSize != 0x1000 && pageSize != 0x4000) return -4;
    const uint64_t pageMask = static_cast<uint64_t>(pageSize - 1);
    while (remaining > 0) {
        const size_t pageOffset = static_cast<size_t>(address & pageMask);
        const size_t chunk = std::min(remaining, pageSize - pageOffset);
        uint64_t physicalAddress = 0;
        if (!ljb_va_to_pa_for_task(task, address, &physicalAddress) || physicalAddress == 0) {
            return -3;
        }

        const int result = write
            ? physwritebuf(physicalAddress, cursor, chunk)
            : physreadbuf(physicalAddress, cursor, chunk);
        if (result != 0) return result;

        address += chunk;
        cursor += chunk;
        remaining -= chunk;
    }
    return 0;
}
}

void KFDTargetSetBackend(KFDMemoryBackend backend) {
    const KFDMemoryBackend previous =
        gBackend.exchange(backend, std::memory_order_acq_rel);
    if (previous == backend) return;
    KFDTargetReset();
}

void KFDTargetSetPageSize(size_t pageSize) {
    if (pageSize != 0x1000 && pageSize != 0x4000) return;
    gPageSize.store(pageSize, std::memory_order_release);
}

size_t KFDTargetGetPageSize(void) {
    return gPageSize.load(std::memory_order_acquire);
}

KFDMemoryBackend KFDTargetGetBackend(void) {
    return gBackend.load(std::memory_order_acquire);
}

bool KFDTargetAttach(const char *processName) {
    if (!processName || processName[0] == '\0') return false;

    const KFDMemoryBackend backend = KFDTargetGetBackend();
    pid_t pid = -1;
    uint64_t task = 0;
    uint64_t imageBase = 0;
    bool resolved = false;
    if (backend == KFDMemoryBackendKFD) {
        os_unfair_lock_lock(&gFastKFDLock);
        resolved = krw_set_target_process_by_name(processName);
        if (resolved) {
            pid = krw_get_target_pid();
            task = krw_get_target_task();
            imageBase = krw_get_target_image_base();
        } else {
            krw_reset_target();
        }
        os_unfair_lock_unlock(&gFastKFDLock);
    } else {
        resolved = ResolveTarget(backend, processName, &pid, &task, &imageBase);
    }
    if (!resolved ||
        pid <= 0 || task == 0 || !KFDTargetAddressIsValid(imageBase, 1)) {
        gFastKFDTask.store(0, std::memory_order_release);
        return false;
    }

    os_unfair_lock_lock(&gTargetLock);
    if (gBackend.load(std::memory_order_acquire) != backend) {
        os_unfair_lock_unlock(&gTargetLock);
        if (backend == KFDMemoryBackendKFD) {
            os_unfair_lock_lock(&gFastKFDLock);
            krw_reset_target();
            os_unfair_lock_unlock(&gFastKFDLock);
        }
        gFastKFDTask.store(0, std::memory_order_release);
        return false;
    }
    const uint64_t nextGeneration = gTarget.generation + 1;
    gTarget = {};
    strlcpy(gTarget.processName, processName, sizeof(gTarget.processName));
    gTarget.pid = pid;
    gTarget.task = task;
    gTarget.imageBase = imageBase;
    gTarget.generation = nextGeneration == 0 ? 1 : nextGeneration;
    gTarget.backend = backend;
    gTargetGeneration.store(gTarget.generation, std::memory_order_release);
    os_unfair_lock_unlock(&gTargetLock);
    gFastKFDTask.store(backend == KFDMemoryBackendKFD ? task : 0,
                       std::memory_order_release);
    ResetReadStatistics();
    return true;
}

void KFDTargetReset(void) {
    gFastKFDTask.store(0, std::memory_order_release);
    os_unfair_lock_lock(&gFastKFDLock);
    krw_reset_target();
    os_unfair_lock_unlock(&gFastKFDLock);
    os_unfair_lock_lock(&gTargetLock);
    ClearTargetStateLocked();
    gTargetGeneration.store(gTarget.generation, std::memory_order_release);
    os_unfair_lock_unlock(&gTargetLock);
    ResetReadStatistics();
}

bool KFDTargetIsAttached(void) {
    const TargetState target = CopyTargetState();
    return target.backend == KFDTargetGetBackend() &&
           target.pid > 0 && target.task != 0 &&
           KFDTargetAddressIsValid(target.imageBase, 1);
}

bool KFDTargetIsAlive(void) {
    const TargetState target = CopyTargetState();
    if (target.pid <= 0 || target.task == 0 || target.processName[0] == '\0') return false;

    if (target.backend != KFDTargetGetBackend()) return false;
    if (target.backend == KFDMemoryBackendRelaxin) {
        return RelaxinMemoryTargetIsAlive(target.processName,
                                          target.pid,
                                          target.task);
    }

    if (target.backend == KFDMemoryBackendKFD &&
        gFastKFDTask.load(std::memory_order_acquire) == target.task) {
        os_unfair_lock_lock(&gFastKFDLock);
        const bool alive = krw_target_is_alive();
        os_unfair_lock_unlock(&gFastKFDLock);
        return alive;
    }

    pid_t currentPID = -1;
    uint64_t currentTask = 0;
    uint64_t currentBase = 0;
    return target.backend == KFDMemoryBackendKFD &&
           ljb_process_info_for_process_name(target.processName,
                                              &currentPID,
                                              &currentTask,
                                              &currentBase) &&
           currentPID == target.pid && currentTask == target.task &&
           KFDTargetAddressIsValid(currentBase, 1);
}

uint64_t KFDTargetImageBase(void) {
    return CopyTargetState().imageBase;
}

KFDTargetSnapshot KFDTargetGetSnapshot(void) {
    const TargetState target = CopyTargetState();
    return {target.pid, target.task, target.imageBase, target.generation};
}

bool KFDTargetAddressIsValid(uint64_t address, size_t size) {
    if (size == 0 || size > kMaximumTransferSize) return false;
    if (address < kMinimumTargetAddress || address > kMaximumTargetAddress) return false;
    const uint64_t last = address + static_cast<uint64_t>(size - 1);
    return last >= address && last <= kMaximumTargetAddress;
}

int KFDTargetRead(uint64_t address, void *buffer, size_t size) {
    if (!buffer || !KFDTargetAddressIsValid(address, size)) return -1;
    std::memset(buffer, 0, size);
    FrameReadContext &context = gFrameReadContext;
    const TargetState target = context.active ? context.target : CopyTargetState();
    const KFDMemoryBackend backend = context.active
        ? context.backend
        : KFDTargetGetBackend();
    if (target.task == 0 || target.backend != backend ||
        target.generation != gTargetGeneration.load(std::memory_order_acquire)) {
        RecordReadResult(-2, size);
        return -2;
    }

    int result = -2;
    if (target.backend == KFDMemoryBackendRelaxin) {
        result = ReadRelaxinWithFrameCache(target, address, buffer, size);
    } else if (target.backend == KFDMemoryBackendKFD) {
        const bool fastReady =
            gPageSize.load(std::memory_order_acquire) == 0x4000 &&
            gFastKFDTask.load(std::memory_order_acquire) == target.task;
        if (fastReady) {
            const bool frameOwnsLock = context.active && context.fastKFDLocked;
            if (!frameOwnsLock) {
                os_unfair_lock_lock(&gFastKFDLock);
            }
            RecordBackendRead();
            result = krw_read_target_va_fast(address, buffer, size);
            if (!frameOwnsLock) {
                os_unfair_lock_unlock(&gFastKFDLock);
            }
        } else {
            RecordBackendRead();
            result = TransferTargetPages(target.task, address, buffer, size, false);
        }
    }
    if (result == 0) {
        RecordReadResult(0, size);
    } else {
        std::memset(buffer, 0, size);
        RecordReadResult(result, size);
    }
    return result;
}

int KFDTargetWrite(uint64_t address, const void *buffer, size_t size) {
    if (!buffer || !KFDTargetAddressIsValid(address, size)) return -1;
    FrameReadContext &context = gFrameReadContext;
    const TargetState target = context.active ? context.target : CopyTargetState();
    const KFDMemoryBackend backend = context.active
        ? context.backend
        : KFDTargetGetBackend();
    if (target.task == 0 || target.backend != backend ||
        target.generation != gTargetGeneration.load(std::memory_order_acquire)) {
        return -2;
    }
    if (target.backend == KFDMemoryBackendRelaxin) {
        // Pass pid so Relaxin can fall back to task_for_pid + mach_vm_write when
        // proc_vwritebuf/physwrite can be incomplete on Relaxin DS builds.
        const int result = RelaxinMemoryWriteEx(target.task,
                                                target.pid,
                                                address,
                                                buffer,
                                                size);
        if (result == 0 && context.active) {
            context.windowEpochs.fill(0);
        }
        return result;
    }
    if (target.backend != KFDMemoryBackendKFD) return -2;
    const bool fastReady =
        gPageSize.load(std::memory_order_acquire) == 0x4000 &&
        gFastKFDTask.load(std::memory_order_acquire) == target.task;
    if (fastReady) {
        const bool frameOwnsLock = context.active && context.fastKFDLocked;
        if (!frameOwnsLock) {
            os_unfair_lock_lock(&gFastKFDLock);
        }
        const int result = krw_write_target_va_fast(address, buffer, size);
        if (!frameOwnsLock) {
            os_unfair_lock_unlock(&gFastKFDLock);
        }
        return result;
    }
    return TransferTargetPages(target.task,
                               address,
                               const_cast<void *>(buffer),
                               size,
                               true);
}

void KFDTargetBeginFrame(void) {
    KFDTargetEndFrame();
    gFrame.fetch_add(1, std::memory_order_relaxed);
    FrameReadContext &context = gFrameReadContext;
    context.target = CopyTargetState();
    context.backend = gBackend.load(std::memory_order_acquire);
    context.pageSize = gPageSize.load(std::memory_order_acquire);
    context.active = context.target.task != 0 &&
                     context.target.backend == context.backend;
    if (++context.epoch == 0) {
        context.windowEpochs.fill(0);
        context.epoch = 1;
    }

    const bool useFastKFD = context.active &&
                            context.backend == KFDMemoryBackendKFD &&
                            context.pageSize == 0x4000 &&
                            gFastKFDTask.load(std::memory_order_acquire) ==
                                context.target.task;
    if (useFastKFD) {
        os_unfair_lock_lock(&gFastKFDLock);
        context.fastKFDLocked = true;
        krw_begin_read_epoch();
    }
}

void KFDTargetEndFrame(void) {
    FrameReadContext &context = gFrameReadContext;
    FlushFrameReadStatistics(context);
    context.active = false;
    if (context.fastKFDLocked) {
        context.fastKFDLocked = false;
        os_unfair_lock_unlock(&gFastKFDLock);
    }
}

KFDReadStatistics KFDTargetGetStatistics(void) {
    return {
        gFrame.load(std::memory_order_relaxed),
        gSuccessfulReads.load(std::memory_order_relaxed),
        gFailedReads.load(std::memory_order_relaxed),
        gBytesRead.load(std::memory_order_relaxed),
        gBackendReads.load(std::memory_order_relaxed),
        gReadCacheHits.load(std::memory_order_relaxed),
        gReadCacheMisses.load(std::memory_order_relaxed),
    };
}
