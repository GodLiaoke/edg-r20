#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// PDS backend selector numbers recovered from sample globals.
typedef NS_ENUM(NSInteger, PDSBackendKind) {
    PDSBackendNone = 0,
    PDSBackendSelector4KFD = 4,   // landa / physpuppet / smith + XPF
    PDSBackendSelector5XPC = 5,   // special-port XPC sysinfo + physrw
    PDSBackendRelaxinDS = 6,      // Relaxin v0.4.5 kernelcache-backed DS
};

/// Lightweight probe: root + at least one XPC route answers sysinfo/single-pte.
BOOL PDSSelector5ServiceAvailable(void);

/// Full selector-5 init (PDS 0x1008a7b0c semantics):
///   special-port/XPC probe → single-pte → sysinfo → jailbreakd primitives → reader self-test.
/// Requires DSMemoryBind() already done on RelaxinLibJailbreak.
BOOL PDSSelector5TryInitialize(void);

/// Human-readable probe snapshot for session logs.
NSString *PDSSelector5ProbeSummary(void);

/// Last backend successfully published by dual-route startup.
PDSBackendKind PDSActiveBackend(void);
void PDSSetActiveBackend(PDSBackendKind backend);
NSString *PDSBackendName(PDSBackendKind backend);

NS_ASSUME_NONNULL_END
