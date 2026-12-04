#include "DSMemory.h"
#include "DOPMemoryCore.h"
#include "DSBridge.h"
#import <Foundation/Foundation.h>
extern "C" {
#include <libjailbreak/info.h>
#include <libjailbreak/kernel.h>
#include <libjailbreak/primitives.h>
#include <libjailbreak/jbclient_xpc.h>
#include <libproc.h>
#include <sys/proc_info.h>
int jbclient_initialize_primitives(void);
}
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdarg>
#include <cstring>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach-o/loader.h>
#include <mutex>
#include <shared_mutex>
#include <sys/time.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {
// Target state is published under a shared lock.  Reads can run concurrently;
// attach/reset and frame publication take the exclusive side of the lock.
std::shared_mutex gLock;
std::mutex gLogLock;
std::atomic_bool gReady{false};
std::atomic_bool gAttached{false};
std::atomic<uint64_t> gPublishedGeneration{1};
bool gInitialized = false;
size_t gPageSize = 0;
DSTargetSnapshot gTarget = {-1, 0, 0, 1};
struct AddressSpace {
    uint64_t task = 0, map = 0, pmap = 0, ttep = 0;
    bool operator==(const AddressSpace &other) const {
        return task == other.task && map == other.map &&
               pmap == other.pmap && ttep == other.ttep;
    }
};
AddressSpace gTargetSpace;
struct ReadFrame {
    unsigned depth = 0;
    uint64_t generation = 0;
    AddressSpace space;
};
thread_local ReadFrame gReadFrame;
uint64_t gStartSeconds = 0, gStartMicroseconds = 0;
std::atomic<uint64_t> gFrame{0}, gReads{0}, gFailures{0}, gBytes{0};
std::atomic<uint64_t> gReadSamples{0}, gReadSampleNs{0};
char gLogPath[1024] = {}, gStepPath[1024] = {};

void ResetLocked() {
    gAttached.store(false, std::memory_order_release);
    const uint64_t generation = gTarget.generation + 1;
    gTarget = {-1, 0, 0, generation};
    gTargetSpace = {};
    gStartSeconds = gStartMicroseconds = 0;
    gPublishedGeneration.store(generation, std::memory_order_release);
}

AddressSpace ResolveAddressSpace(uint64_t proc) {
    if (!proc) return {};
    const uint64_t task = proc_task(proc);
    if (!task) return {};
    const uint64_t map = kread_ptr(task + koffsetof(task, map));
    if (!map) return {};
    const uint64_t pmap = kread_ptr(map + koffsetof(vm_map, pmap));
    if (!pmap) return {};
    return {task, map, pmap, kread64(pmap + koffsetof(pmap, ttep))};
}

bool IdentityMatchesLocked(bool checkStartTime) {
    if (!gReady || gTarget.pid <= 0 || !gTarget.task) return false;
    // proc_find does not retain proc. Check userspace lifetime before using
    // its address at frame boundaries, and keep a cheap PID check per read.
    if (checkStartTime) {
        struct proc_bsdinfo info = {};
        if (proc_pidinfo(gTarget.pid, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) != sizeof(info) ||
            info.pbi_start_tvsec != gStartSeconds || info.pbi_start_tvusec != gStartMicroseconds) {
            return false;
        }
    }
    return static_cast<pid_t>(kread32(gTarget.task + koffsetof(proc, pid))) == gTarget.pid;
}

bool IdentityLocked(bool checkStartTime) {
    if (IdentityMatchesLocked(checkStartTime)) return true;
    ResetLocked();
    return false;
}

uint64_t TransferRootLocked(bool writing) {
    if (!gReady || !gTargetSpace.ttep) return 0;
    if (gReadFrame.depth && !writing) {
        if (gReadFrame.generation != gTarget.generation ||
            !IdentityMatchesLocked(false)) return 0;
        // Check the live root, but never cache VA->PA translations. Pages can
        // be remapped while a target is running. This is not a kernel retain.
        return kread64(gReadFrame.space.pmap + koffsetof(pmap, ttep)) == gReadFrame.space.ttep
            ? gReadFrame.space.ttep : 0;
    }
    // Worker reads outside a frame and every write revalidate the full
    // lifetime/address space; an old frame must never acquire a new target.
    if (gReadFrame.depth && gReadFrame.generation != gTarget.generation) return 0;
    if (!IdentityMatchesLocked(true)) return 0;
    const AddressSpace live = ResolveAddressSpace(gTarget.task);
    return live == gTargetSpace ? live.ttep : 0;
}

uint64_t FindImageBase(pid_t pid, uint64_t proc) {
    uint64_t cursor = 0;
    for (size_t i = 0; i < 65536; ++i) {
        struct proc_regioninfo region = {};
        if (proc_pidinfo(pid, PROC_PIDREGIONINFO, cursor, &region, sizeof(region)) != sizeof(region)) break;
        if (!region.pri_size || region.pri_address < cursor ||
            region.pri_size > UINT64_MAX - region.pri_address) break;
        struct mach_header_64 header = {};
        if ((region.pri_protection & VM_PROT_READ) &&
            proc_vreadbuf(proc, reinterpret_cast<void *>(region.pri_address), &header, sizeof(header)) == 0 &&
            header.magic == MH_MAGIC_64 && header.filetype == MH_EXECUTE &&
            header.cputype == CPU_TYPE_ARM64 && header.ncmds > 0 && header.ncmds < 65536) {
            return region.pri_address;
        }
        cursor = region.pri_address + region.pri_size;
    }
    return 0;
}

bool SelfTest() {
    const uint64_t proc = proc_find(getpid());
    const auto space = ResolveAddressSpace(proc);
    if (!space.ttep) return false;
    volatile uint64_t scratch = 0x44504D5245414431ULL;
    const uint64_t original = scratch, replacement = 0x44504D5752495432ULL;
    uint64_t readback = 0;
    const void *address = const_cast<const uint64_t *>(&scratch);
    if (vreadbuf(space.ttep, address, &readback, sizeof(readback)) || readback != original) return false;
    const int written = vwritebuf(space.ttep, address, &replacement, sizeof(replacement));
    const bool changed = !written && scratch == replacement;
    const int restored = vwritebuf(space.ttep, address, &original, sizeof(original));
    const bool restoredValue = scratch == original;
    scratch = original;
    DSDiagnosticsLog("dopamine", "self-test read=1 write=%d restore=%d", changed, !restored && restoredValue);
    return changed && !restored && restoredValue;
}

void PrepareLogPaths() {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *directory = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        if (!directory) directory = NSTemporaryDirectory();
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        strlcpy(gLogPath, [directory stringByAppendingPathComponent:@"DopamineESP.log"].fileSystemRepresentation, sizeof(gLogPath));
        strlcpy(gStepPath, [directory stringByAppendingPathComponent:@"DopamineESP.last-step.txt"].fileSystemRepresentation, sizeof(gStepPath));
    });
}
}

const char *DSDiagnosticsLogPath() { PrepareLogPaths(); return gLogPath; }
const char *DSDiagnosticsLastStepPath() { PrepareLogPaths(); return gStepPath; }
const char *DSDiagnosticsActivePaths() { return DSDiagnosticsLogPath(); }
void DSDiagnosticsLog(const char *component, const char *format, ...) {
    PrepareLogPaths();
    char message[2048];
    va_list args; va_start(args, format); vsnprintf(message, sizeof(message), format, args); va_end(args);
    std::lock_guard<std::mutex> lock(gLogLock);
    FILE *log = fopen(gLogPath, "a");
    if (log) { fprintf(log, "[%lld] [%s] %s\n", (long long)time(nullptr), component ?: "runtime", message); fclose(log); }
    FILE *step = fopen(gStepPath, "w");
    if (step) { fprintf(step, "[%s] %s\n", component ?: "runtime", message); fflush(step); fsync(fileno(step)); fclose(step); }
}
void DSDiagnosticsLogMessage(const char *component, const char *message) { DSDiagnosticsLog(component, "%s", message ?: ""); }
void DSDiagnosticsMarkStep(const char *step) { DSDiagnosticsLogMessage("step", step); }
void DSDiagnosticsBegin(const char *reason) { DSDiagnosticsLogMessage("session", reason); }

bool DSMemoryBind(void *) { return true; }
bool DSMemoryTryJailbreakd() { return DSMemoryActivate(); }
bool DSMemoryTrySelector5XPC() { return DSMemoryActivate(); }
bool DSMemoryUsingSelector5Backend() { return false; }
void DSMemoryUseKFDBackend(bool) {}
// 免越狱时由 DSBridge 接管 gPrimitives，这里如实反映当前走的是哪条通道。
bool DSMemoryUsingKFDBackend() { return DSBridgePrimitivesInstalled(); }
bool DSMemoryUsingLocalProcBackend() { return DSMemoryIsReady(); }
bool DSMemoryTryProcHandoff() { return DSMemoryActivate(); }
bool DSMemoryActivate() {
    std::unique_lock<std::shared_mutex> lock(gLock);
    if (gReady) return true;

    // ── 后端选择 ────────────────────────────────────────────────────────
    // 越狱可用（已经是 uid 0，或能从 jbserver 拿到 root）→ 走 jbclient，
    // 行为与官方 Dopamine 完全一致；否则走 DarkSword 免越狱通道。
    // 两条路最终都只是把函数指针装进同一份 gPrimitives，
    // 所以上层 kread64/kwrite64/DSTargetRead 完全不需要区分模式。
    const bool jailbroken = (geteuid() == 0) || (jbclient_dopamine_get_root() == 0);

    if (jailbroken) {
        if (geteuid() != 0) {
            if (setgid(0) || setuid(0) || getuid() != 0) {
                DSDiagnosticsLog("dopamine", "root credentials failed errno=%d", errno);
                return false;
            }
        }
        if (!gInitialized) {
            const int result = jbclient_initialize_primitives();
            if (result) {
                DSDiagnosticsLog("dopamine", "initialize primitives result=%d", result);
                return false;
            }
            gInitialized = true;
        }
        DSDiagnosticsLog("dopamine", "backend=jailbreak uid=%d", getuid());
    }
    else {
        // 免越狱：DarkSword 起爆，然后把 ds_kreadbuf/ds_kwritebuf 装进 gPrimitives。
        if (!DSBridgeRun()) {
            DSDiagnosticsLog("dopamine", "darksword failed: %s", DSBridgeLastError());
            return false;
        }
        DSBridgeInstallPrimitives();
        gInitialized = true;
        DSDiagnosticsLog("dopamine", "backend=darksword uid=%d", getuid());
    }

    gPageSize = static_cast<size_t>(getpagesize());
    gReady = SelfTest();
    DSDiagnosticsLog("dopamine", "ready=%d page-size=%zu", gReady.load(), gPageSize);
    return gReady;
}
void DSMemoryUnbind() { std::unique_lock<std::shared_mutex> lock(gLock); ResetLocked(); gReady = false; }
bool DSMemoryIsReady() { return gReady.load(std::memory_order_acquire); }
void DSMemorySetPageSize(size_t size) { std::unique_lock<std::shared_mutex> lock(gLock); if (size == 4096 || size == 16384) gPageSize = size; }
size_t DSMemoryGetPageSize() { std::shared_lock<std::shared_mutex> lock(gLock); return gPageSize ?: (size_t)getpagesize(); }

bool DSTargetAttach(const char *name) {
    std::unique_lock<std::shared_mutex> lock(gLock);
    if (!gReady || !name || !name[0]) return false;
    ResetLocked();
    const int count = proc_listallpids(nullptr, 0);
    if (count <= 0) return false;
    std::vector<pid_t> pids(static_cast<size_t>(count) + 128);
    const int actual = proc_listallpids(pids.data(), static_cast<int>(pids.size() * sizeof(pid_t)));
    for (int i = 0; i < actual && i < (int)pids.size(); ++i) {
        char candidate[256] = {};
        if (pids[i] <= 1 || proc_name(pids[i], candidate, sizeof(candidate)) <= 0 || strcmp(candidate, name)) continue;
        struct proc_bsdinfo before = {}, after = {};
        if (proc_pidinfo(pids[i], PROC_PIDTBSDINFO, 0, &before, sizeof(before)) != sizeof(before)) continue;
        const uint64_t proc = proc_find(pids[i]);
        if (!proc) continue;
        const uint64_t image = FindImageBase(pids[i], proc);
        if (!image || proc_pidinfo(pids[i], PROC_PIDTBSDINFO, 0, &after, sizeof(after)) != sizeof(after) ||
            before.pbi_start_tvsec != after.pbi_start_tvsec || before.pbi_start_tvusec != after.pbi_start_tvusec) continue;
        const AddressSpace space = ResolveAddressSpace(proc);
        if (!space.ttep) continue;
        gTarget = {pids[i], proc, image, gTarget.generation + 1};
        gTargetSpace = space;
        gStartSeconds = after.pbi_start_tvsec; gStartMicroseconds = after.pbi_start_tvusec;
        gPublishedGeneration.store(gTarget.generation, std::memory_order_release);
        gAttached.store(true, std::memory_order_release);
        DSDiagnosticsLog("target", "attached pid=%d image=0x%llx generation=%llu", pids[i], image, gTarget.generation);
        return true;
    }
    return false;
}
void DSTargetReset() { std::unique_lock<std::shared_mutex> lock(gLock); ResetLocked(); }
bool DSTargetIsAttached() { return gAttached.load(std::memory_order_acquire); }
uint64_t DSTargetGetGeneration() { return gPublishedGeneration.load(std::memory_order_acquire); }
bool DSTargetIsAlive() { std::unique_lock<std::shared_mutex> lock(gLock); return IdentityLocked(true); }
uint64_t DSTargetImageBase() { std::shared_lock<std::shared_mutex> lock(gLock); return gTarget.imageBase; }
DSTargetSnapshot DSTargetGetSnapshot() { std::shared_lock<std::shared_mutex> lock(gLock); return gTarget; }
bool DSTargetAddressIsValid(uint64_t address, size_t size) { return dopmemory::ValidRange(address, size); }
int DSTargetRead(uint64_t address, void *buffer, size_t size) {
    static thread_local uint32_t sampleCounter = 0;
    const bool sample = (++sampleCounter & 63u) == 0;
    const auto start = sample ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};
    std::shared_lock<std::shared_mutex> lock(gLock);
    const int result = dopmemory::ReadChecked(address, buffer, size, [](uint64_t a, void *b, size_t n) {
        const uint64_t ttep = TransferRootLocked(false);
        return ttep ? vreadbuf(ttep, reinterpret_cast<const void *>(a), b, n) : ESRCH;
    });
    lock.unlock();
    if (result) gFailures.fetch_add(1, std::memory_order_relaxed);
    else { gReads.fetch_add(1, std::memory_order_relaxed); gBytes.fetch_add(size, std::memory_order_relaxed); }
    if (sample) {
        const auto ns = std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now() - start).count();
        gReadSampleNs.fetch_add(ns, std::memory_order_relaxed);
        gReadSamples.fetch_add(1, std::memory_order_relaxed);
    }
    return result;
}
int DSTargetWrite(uint64_t address, const void *buffer, size_t size) {
    std::shared_lock<std::shared_mutex> lock(gLock);
    if ((!buffer && size) || !dopmemory::ValidRange(address, size)) return EINVAL;
    if (!size) return 0;
    const uint64_t ttep = TransferRootLocked(true);
    return ttep ? vwritebuf(ttep, reinterpret_cast<const void *>(address), buffer, size) : ESRCH;
}
void DSTargetBeginFrame() {
    if (gReadFrame.depth++) return;
    std::unique_lock<std::shared_mutex> lock(gLock);
    gFrame.fetch_add(1, std::memory_order_relaxed);
    gReadFrame.generation = 0;
    gReadFrame.space = {};
    if (!IdentityMatchesLocked(true)) {
        ResetLocked();
        return;
    }
    const AddressSpace space = ResolveAddressSpace(gTarget.task);
    if (!space.ttep || !(space == gTargetSpace)) {
        ResetLocked();
        return;
    }
    gReadFrame.space = space;
    gReadFrame.generation = gTarget.generation;
}
void DSTargetEndFrame() {
    if (!gReadFrame.depth || --gReadFrame.depth) return;
    std::unique_lock<std::shared_mutex> lock(gLock);
    if (gReadFrame.generation == gTarget.generation &&
        (!IdentityMatchesLocked(true) || !(ResolveAddressSpace(gTarget.task) == gReadFrame.space))) ResetLocked();
    gReadFrame = {};
}
DSReadStatistics DSTargetGetStatistics() { return {gFrame.load(), gReads.load(), gFailures.load(), gBytes.load()}; }
DSReadTiming DSTargetGetReadTiming() { return {gReadSamples.load(std::memory_order_relaxed), gReadSampleNs.load(std::memory_order_relaxed)}; }
size_t DSTargetEnumerateRegions(DSTargetVMRegion *out, size_t capacity, bool executable) {
    std::unique_lock<std::shared_mutex> lock(gLock);
    if (!IdentityLocked(true)) return 0;
    const DSTargetSnapshot snapshot = gTarget;
    lock.unlock();
    uint64_t cursor = 0; size_t count = 0;
    for (size_t i = 0; i < 65536; ++i) {
        struct proc_regioninfo region = {};
        if (proc_pidinfo(snapshot.pid, PROC_PIDREGIONINFO, cursor, &region, sizeof(region)) != sizeof(region)) break;
        if (!region.pri_size || region.pri_address < cursor || region.pri_size > UINT64_MAX - region.pri_address) break;
        if (!executable || (region.pri_protection & VM_PROT_EXECUTE)) {
            if (out && count < capacity) out[count] = {region.pri_address, region.pri_size, region.pri_protection};
            ++count;
        }
        cursor = region.pri_address + region.pri_size;
    }
    lock.lock();
    if (snapshot.generation != gTarget.generation || !IdentityLocked(true)) {
        if (out) for (size_t i = 0; i < count && i < capacity; ++i) out[i] = {};
        return 0;
    }
    return count;
}

