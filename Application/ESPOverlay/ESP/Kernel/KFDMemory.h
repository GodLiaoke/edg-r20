#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct KFDTargetSnapshot {
    pid_t pid;
    uint64_t task;
    uint64_t imageBase;
    uint64_t generation;
} KFDTargetSnapshot;

typedef struct KFDReadStatistics {
    uint64_t frame;
    uint64_t successfulReads;
    uint64_t failedReads;
    uint64_t bytesRead;
    uint64_t backendReads;
    uint64_t readCacheHits;
    uint64_t readCacheMisses;
} KFDReadStatistics;

typedef enum KFDMemoryBackend {
    KFDMemoryBackendNone = 0,
    KFDMemoryBackendKFD = 1,
    KFDMemoryBackendRelaxin = 2,
} KFDMemoryBackend;

void KFDTargetSetBackend(KFDMemoryBackend backend);
KFDMemoryBackend KFDTargetGetBackend(void);

// The kernel page size is a runtime property.  Keep the reader and the
// translation layer on the same value instead of assuming 16 KB everywhere.
void KFDTargetSetPageSize(size_t pageSize);
size_t KFDTargetGetPageSize(void);

bool KFDTargetAttach(const char *processName);
void KFDTargetReset(void);
bool KFDTargetIsAttached(void);
bool KFDTargetIsAlive(void);
uint64_t KFDTargetImageBase(void);
KFDTargetSnapshot KFDTargetGetSnapshot(void);

bool KFDTargetAddressIsValid(uint64_t address, size_t size);
int KFDTargetRead(uint64_t address, void *buffer, size_t size);
int KFDTargetWrite(uint64_t address, const void *buffer, size_t size);
void KFDTargetBeginFrame(void);
void KFDTargetEndFrame(void);
KFDReadStatistics KFDTargetGetStatistics(void);

#ifdef __cplusplus
}

#ifndef SJZ_MEMORY_HELPERS_DEFINED
#define SJZ_MEMORY_HELPERS_DEFINED 1
static inline bool IS_VALID_UVA(uint64_t address) {
    return KFDTargetAddressIsValid(address, 1);
}

static inline bool IsValidAddressRange(uint64_t address, size_t size) {
    return KFDTargetAddressIsValid(address, size);
}

template <typename T>
static inline bool KFDReadTargetValue(uint64_t address, T& value) {
    value = {};
    return KFDTargetAddressIsValid(address, sizeof(T)) &&
           KFDTargetRead(address, &value, sizeof(T)) == 0;
}

template <typename T>
static inline T Read(uint64_t address) {
    T value{};
    if (!KFDReadTargetValue(address, value)) return T{};
    return value;
}

template <typename T>
static inline void Write(uint64_t address, const T& value) {
    KFDTargetWrite(address, &value, sizeof(value));
}
#endif
#endif
