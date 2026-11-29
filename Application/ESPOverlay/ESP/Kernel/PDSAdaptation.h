#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// PDS-DS-080301 recovered selector-4 KFD mode.
typedef NS_ENUM(NSInteger, PDSKFDFlavor) {
    PDSKFDFlavorNone = 0,
    PDSKFDFlavorLanda,
    PDSKFDFlavorPhyspuppet,
    PDSKFDFlavorSmith,
};

/// Device grade from sample `0x10094ed04` (`hw.cpufamily` tree). Unknown = 0.
NSInteger PDSDeviceGrade(void);

/// Support probes from `0x10094f2b8` / `0x10094f4e8` / `0x10094f678`.
BOOL PDSSupportsLanda(void);
BOOL PDSSupportsPhyspuppet(void);
BOOL PDSSupportsSmith(void);
BOOL PDSSupportsKFDFlavor(PDSKFDFlavor flavor);

/// AutoDetect priority from selector-4 routing: Landa -> Physpuppet -> Smith.
PDSKFDFlavor PDSAutoDetectKFDFlavor(void);

/// Parse a flavor name. Unknown / auto / empty => PDSKFDFlavorNone.
PDSKFDFlavor PDSKFDFlavorFromName(NSString * _Nullable name);

/// Resolve the only flavors that may be attempted.
/// - auto/empty/ds: supported flavors in AutoDetect order
/// - explicit + supported: that flavor first, then remaining supported
/// - explicit + unsupported: rejected (no attempt) — avoids hard faults
NSArray<NSNumber *> *PDSResolveKFDFlavorAttempts(NSString * _Nullable preferredName);

/// Lowercase name for krw_init_* entry points. nil for None.
NSString * _Nullable PDSKFDFlavorName(PDSKFDFlavor flavor);

/// PDS route gates used by session startup.
/// Selector-4 remains the legacy IOSurface/KFD path from 14.0 through 16.5.0.  Relaxin v0.4.5
/// owns the inclusive 16.5.1-17.3.1 DS window.
BOOL PDSIsSelector4Version(void);   // 14.0-16.5.0 legacy IOSurface/KFD bootstrap window
BOOL PDSIsRelaxinDSVersion(void);   // 16.5.1-17.3.1 Relaxin/DS window
/// Compatibility alias retained for older callers that used selector-5 to
/// mean the PureTroll DS route. It never selects the XPC backend by itself.
BOOL PDSIsSelector5Version(void);
BOOL PDSIsSupportedRuntime(void);

/// Human-readable support snapshot for diagnostics.
NSString *PDSAdaptationSummary(void);

NS_ASSUME_NONNULL_END
