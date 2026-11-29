#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

const char *SJZFlavorPhyspuppet(void);
const char *SJZFlavorSmith(void);
const char *SJZFlavorLanda(void);
const char *SJZKFDLockName(void);
const char *SJZHUDStateNotify(void);
const char *SJZHUDSpawnNotify(void);
const char *SJZHUDStopNotify(void);
const char *SJZHUDShowNotify(void);
const char *SJZHUDHideNotify(void);
const char *SJZHUDRenderNotify(void);
const char *SJZMemorystatusControlSymbol(void);
const char *SJZAssertionServicesPath(void);
const char *SJZProcessAssertionClassName(void);
const char *SJZProcessAssertionInitializerName(void);
const char *SJZHostKeepAliveName(void);
void SJZRevealProtectedBytes(const uint8_t *encrypted,
                             size_t size,
                             uint64_t seed,
                             char *plaintext);

#ifdef __cplusplus
}
#endif
