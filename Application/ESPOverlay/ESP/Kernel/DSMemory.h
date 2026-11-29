#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct DSTargetSnapshot {
    pid_t pid;
    uint64_t task; // Legacy field name: Dopamine stores a proc address here.
    uint64_t imageBase;
    uint64_t generation;
} DSTargetSnapshot;

typedef struct DSReadStatistics {
    uint64_t frame;
    uint64_t successfulReads;
    uint64_t failedReads;
    uint64_t bytesRead;
} DSReadStatistics;

typedef struct DSReadTiming {
    uint64_t sampledReads;
    uint64_t sampledNanoseconds; // One in 64 calls, including lock wait/errors.
} DSReadTiming;

// Startup diagnostics are multi-path and fsync'd so a hard reboot still leaves
// the last completed step. Prefer DSDiagnosticsLastStepPath() after a reboot —
// it is a single-line file overwritten on every mark/log.
const char *DSDiagnosticsLogPath(void);
const char *DSDiagnosticsLastStepPath(void);
// Newline-separated absolute paths that accepted at least one write this process.
const char *DSDiagnosticsActivePaths(void);
void DSDiagnosticsBegin(const char *reason);
// Ultra-small durable marker (also written by every DSDiagnosticsLog line).
void DSDiagnosticsMarkStep(const char *step);
void DSDiagnosticsLog(const char *component, const char *format, ...)
    __attribute__((format(printf, 2, 3)));
// Non-variadic entry for Swift callers (variadic C is unavailable there).
void DSDiagnosticsLogMessage(const char *component, const char *message);

// The DS payload is loaded dynamically from the bundled runtime libraries.
bool DSMemoryBind(void *jailbreakHandle);
bool DSMemoryTryJailbreakd(void);
// PDS selector-5: XPC sysinfo/physrw via jailbreakd/boomerang after bind.
bool DSMemoryTrySelector5XPC(void);
bool DSMemoryUsingSelector5Backend(void);
bool DSMemoryActivate(void);
void DSMemoryUnbind(void);
bool DSMemoryIsReady(void);
// Kept for compatibility with the legacy delegated KFD reader. The same
// KFDTarget contract publishes Relaxin DS reads on 16.5.1-17.3.1.
void DSMemoryUseKFDBackend(bool enabled);
bool DSMemoryTryProcHandoff(void);
bool DSMemoryUsingKFDBackend(void);
bool DSMemoryUsingLocalProcBackend(void);

// Kernel page size is discovered from the live device and is kept here for
// callers that need to select 4K/16K page-table layouts.
void DSMemorySetPageSize(size_t pageSize);
size_t DSMemoryGetPageSize(void);

bool DSTargetAttach(const char *processName);
void DSTargetReset(void);
bool DSTargetIsAttached(void);
bool DSTargetIsAlive(void);
uint64_t DSTargetImageBase(void);
DSTargetSnapshot DSTargetGetSnapshot(void);
// Lock-free publication token for the render thread, not a read capability.
uint64_t DSTargetGetGeneration(void);

/// One user-space VM region of the attached target (from proc_pidinfo).
typedef struct DSTargetVMRegion {
    uint64_t address;
    uint64_t size;
    uint32_t protection; // VM_PROT_* bits
} DSTargetVMRegion;

/// Enumerate readable/executable regions of the attached target.
/// - onlyExecutable: keep only regions with VM_PROT_EXECUTE
/// - outRegions/capacity: optional output buffer; may be NULL to query count only
/// Returns number of matching regions (not capped). Written count is min(return, capacity).
size_t DSTargetEnumerateRegions(DSTargetVMRegion *outRegions,
                                size_t capacity,
                                bool onlyExecutable);

bool DSTargetAddressIsValid(uint64_t address, size_t size);
int DSTargetRead(uint64_t address, void *buffer, size_t size);
int DSTargetWrite(uint64_t address, const void *buffer, size_t size);
void DSTargetBeginFrame(void);
void DSTargetEndFrame(void);
DSReadStatistics DSTargetGetStatistics(void);
DSReadTiming DSTargetGetReadTiming(void);

#ifdef __cplusplus
}

#ifndef SJZ_MEMORY_HELPERS_DEFINED
#define SJZ_MEMORY_HELPERS_DEFINED 1
static inline bool IS_VALID_UVA(uint64_t address) {
    return DSTargetAddressIsValid(address, 1);
}

static inline bool IsValidAddressRange(uint64_t address, size_t size) {
    return DSTargetAddressIsValid(address, size);
}

template <typename T>
static inline T Read(uint64_t address) {
    T value{};
    if (DSTargetRead(address, &value, sizeof(value)) != 0) return T{};
    return value;
}

template <typename T>
static inline bool DSReadTargetValue(uint64_t address, T& value) {
    return DSTargetAddressIsValid(address, sizeof(T)) &&
           DSTargetRead(address, &value, sizeof(T)) == 0;
}

template <typename T>
static inline void Write(uint64_t address, const T& value) {
    DSTargetWrite(address, &value, sizeof(value));
}
#endif
#endif
