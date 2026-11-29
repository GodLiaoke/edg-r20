#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

bool RelaxinMemoryBind(void *libjailbreakHandle);
bool RelaxinMemoryTryJailbreakd(void);
bool RelaxinMemoryActivate(void);
void RelaxinMemoryUnbind(void);
bool RelaxinMemoryIsReady(void);
// True when a verified process write path is available (proc_vwrite or task port).
bool RelaxinMemoryWriteIsReady(void);

bool RelaxinMemoryFindTarget(const char *processName,
                             pid_t *pidOut,
                             uint64_t *procOut,
                             uint64_t *imageBaseOut);
bool RelaxinMemoryTargetIsAlive(const char *processName,
                                pid_t expectedPID,
                                uint64_t expectedProc);
// Prepare the caller and target code-signing flags before task_for_pid. The
// targetHandle used by the Relaxin backend is the kernel proc pointer.
int RelaxinMemoryPrepareTaskPortAccess(pid_t expectedPID,
                                       uint64_t targetHandle,
                                       uint32_t *selfCSFlagsOut,
                                       uint32_t *targetCSFlagsOut);
int RelaxinMemoryRead(uint64_t proc,
                      uint64_t address,
                      void *buffer,
                      size_t size);
// Primary path: proc_vwritebuf. When pid > 0, falls back to task_for_pid +
// mach_vm_write after elevating CS flags (needed on Relaxin DS when physwrite
// is incomplete but kernel write still works).
int RelaxinMemoryWrite(uint64_t proc,
                       uint64_t address,
                       const void *buffer,
                       size_t size);
int RelaxinMemoryWriteEx(uint64_t proc,
                         pid_t pid,
                         uint64_t address,
                         const void *buffer,
                         size_t size);

#ifdef __cplusplus
}
#endif
