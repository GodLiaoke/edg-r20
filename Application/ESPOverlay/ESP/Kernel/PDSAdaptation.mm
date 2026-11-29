#import "PDSAdaptation.h"

#import <UIKit/UIKit.h>

#include <sys/sysctl.h>

#include "../RuntimeOSVersion.h"
#include "Protection/ProtectedStrings.h"

namespace {

constexpr uint32_t kCPUFamilyA8  = 0x2C91A47E;
constexpr uint32_t kCPUFamilyA9  = 0x92FB37C8;
constexpr uint32_t kCPUFamilyA10 = 0x67CEEE93;
constexpr uint32_t kCPUFamilyA11 = 0xE81E7EF6;
constexpr uint32_t kCPUFamilyA12 = 0x07D34B9F;
constexpr uint32_t kCPUFamilyA13 = 0x462504D2;
constexpr uint32_t kCPUFamilyA14 = 0x1B588BB3;
constexpr uint32_t kCPUFamilyA15 = 0xDA33D83D;
constexpr uint32_t kCPUFamilyA16 = 0x8765EDEA;
constexpr uint32_t kCPUFamilyA17 = 0x2876F5B5;

struct VersionTriple {
    NSInteger major;
    NSInteger minor;
    NSInteger patch;
};

VersionTriple CurrentVersion(void) {
    const NSOperatingSystemVersion v = SJZCurrentOperatingSystemVersion();
    return {v.majorVersion, v.minorVersion, v.patchVersion};
}

int CompareVersion(VersionTriple a, VersionTriple b) {
    if (a.major != b.major) return a.major < b.major ? -1 : 1;
    if (a.minor != b.minor) return a.minor < b.minor ? -1 : 1;
    if (a.patch != b.patch) return a.patch < b.patch ? -1 : 1;
    return 0;
}

// Sample helper 0x10094ead8: inclusive [lo, hi].
bool VersionInRange(VersionTriple value, VersionTriple lo, VersionTriple hi) {
    return CompareVersion(value, lo) >= 0 && CompareVersion(value, hi) <= 0;
}

uint32_t CurrentCPUFamily(void) {
    uint32_t family = 0;
    size_t size = sizeof(family);
    if (sysctlbyname("hw.cpufamily", &family, &size, NULL, 0) != 0) return 0;
    return family;
}

// Recovered from 0x10094ed04.
NSInteger GradeForFamily(uint32_t family) {
    switch (family) {
        case kCPUFamilyA8:  return 1;
        case kCPUFamilyA9:  return 2;
        case kCPUFamilyA10: return 3;
        case kCPUFamilyA11: return 4;
        case kCPUFamilyA12: return 5;
        case kCPUFamilyA13: return 6;
        case kCPUFamilyA14: return 7;
        case kCPUFamilyA15: return 8;
        case kCPUFamilyA16: return 9;
        case kCPUFamilyA17: return 10;
        default:            return 0;
    }
}

NSString *SystemVersionString(void) {
    return UIDevice.currentDevice.systemVersion ?: @"";
}

bool IsRelaxinDS(VersionTriple v) {
    return VersionInRange(v, {16, 5, 1}, {17, 3, 1});
}

bool IsKernelCacheRoute(VersionTriple v) {
    // iOS 14 uses the same IOSurface KFD primitive family, but it must take
    // the explicit offline-offset path instead of the iOS 15+ kernelcache
    // metadata path.  Relaxin remains the dedicated 16.5.1+ route.
    return VersionInRange(v, {14, 0, 0}, {16, 5, 0});
}

NSArray<NSNumber *> *SupportedFlavorsInAutoOrder(void) {
    NSMutableArray<NSNumber *> *out = [NSMutableArray arrayWithCapacity:3];
    // Exact AutoDetect priority from sample 0x10095b4b0.
    if (PDSSupportsLanda()) {
        [out addObject:@(PDSKFDFlavorLanda)];
    }
    if (PDSSupportsPhyspuppet()) {
        [out addObject:@(PDSKFDFlavorPhyspuppet)];
    }
    if (PDSSupportsSmith()) {
        [out addObject:@(PDSKFDFlavorSmith)];
    }
    return out;
}

} // namespace

NSInteger PDSDeviceGrade(void) {
    return GradeForFamily(CurrentCPUFamily());
}

BOOL PDSSupportsLanda(void) {
    // 0x10094f2b8
    const NSInteger grade = PDSDeviceGrade();
    const VersionTriple version = CurrentVersion();
    bool versionOK = false;
    if (version.major == 17) {
        versionOK = [SystemVersionString() isEqualToString:SJZ_NSSTR("beta")];
    } else {
        versionOK = VersionInRange(version, {14, 0, 0}, {16, 6, 1});
    }
    return grade != 0 && versionOK;
}

BOOL PDSSupportsPhyspuppet(void) {
    // 0x10094f4e8
    if (PDSDeviceGrade() <= 4) return NO;
    const VersionTriple version = CurrentVersion();
    return VersionInRange(version, {14, 0, 0}, {15, 7, 3}) ||
           VersionInRange(version, {16, 0, 0}, {16, 3, 1});
}

BOOL PDSSupportsSmith(void) {
    // 0x10094f678
    if (PDSDeviceGrade() <= 6) return NO;
    return VersionInRange(CurrentVersion(), {16, 0, 0}, {16, 5, 0});
}

BOOL PDSSupportsKFDFlavor(PDSKFDFlavor flavor) {
    switch (flavor) {
        case PDSKFDFlavorLanda:      return PDSSupportsLanda();
        case PDSKFDFlavorPhyspuppet: return PDSSupportsPhyspuppet();
        case PDSKFDFlavorSmith:      return PDSSupportsSmith();
        case PDSKFDFlavorNone:       return NO;
    }
    return NO;
}

PDSKFDFlavor PDSAutoDetectKFDFlavor(void) {
    NSArray<NSNumber *> *supported = SupportedFlavorsInAutoOrder();
    if (supported.count == 0) return PDSKFDFlavorNone;
    return (PDSKFDFlavor)supported.firstObject.integerValue;
}

PDSKFDFlavor PDSKFDFlavorFromName(NSString *name) {
    NSString *normalized = name.lowercaseString;
    if (normalized.length == 0) return PDSKFDFlavorNone;
    if ([normalized isEqualToString:SJZ_NSSTR("auto")] ||
        [normalized isEqualToString:SJZ_NSSTR("autodetect")] ||
        [normalized isEqualToString:SJZ_NSSTR("ds")]) {
        return PDSKFDFlavorNone;
    }
    if ([normalized isEqualToString:SJZ_NSSTR("landa")]) return PDSKFDFlavorLanda;
    if ([normalized isEqualToString:SJZ_NSSTR("physpuppet")]) {
        return PDSKFDFlavorPhyspuppet;
    }
    if ([normalized isEqualToString:SJZ_NSSTR("smith")]) return PDSKFDFlavorSmith;
    return PDSKFDFlavorNone;
}

NSArray<NSNumber *> *PDSResolveKFDFlavorAttempts(NSString *preferredName) {
    NSArray<NSNumber *> *supported = SupportedFlavorsInAutoOrder();
    const PDSKFDFlavor explicitFlavor = PDSKFDFlavorFromName(preferredName);

    // auto / unknown / empty: only supported flavors, AutoDetect order.
    if (explicitFlavor == PDSKFDFlavorNone) {
        return supported;
    }

    // Explicit but unsupported: do not attempt — prevents wrong-mode panics.
    if (!PDSSupportsKFDFlavor(explicitFlavor)) {
        return @[];
    }

    // Explicit + supported: try it first, then the rest in AutoDetect order.
    NSMutableArray<NSNumber *> *ordered = [NSMutableArray arrayWithCapacity:3];
    [ordered addObject:@(explicitFlavor)];
    for (NSNumber *item in supported) {
        if ((PDSKFDFlavor)item.integerValue == explicitFlavor) continue;
        [ordered addObject:item];
    }
    return ordered;
}

NSString *PDSKFDFlavorName(PDSKFDFlavor flavor) {
    switch (flavor) {
        case PDSKFDFlavorLanda:      return SJZ_NSSTR("landa");
        case PDSKFDFlavorPhyspuppet: return SJZ_NSSTR("physpuppet");
        case PDSKFDFlavorSmith:      return SJZ_NSSTR("smith");
        case PDSKFDFlavorNone:       return nil;
    }
    return nil;
}

BOOL PDSIsSelector4Version(void) {
    return IsKernelCacheRoute(CurrentVersion());
}

BOOL PDSIsRelaxinDSVersion(void) {
    return IsRelaxinDS(CurrentVersion());
}

BOOL PDSIsSelector5Version(void) {
    // Historical API name. Selector-5 callers are kept source-compatible,
    // while the route itself is now the full Relaxin DS 16.5.1-17.3.1 range.
    return PDSIsRelaxinDSVersion();
}

BOOL PDSIsSupportedRuntime(void) {
    return PDSIsSelector4Version() || PDSIsRelaxinDSVersion();
}

NSString *PDSAdaptationSummary(void) {
    const VersionTriple v = CurrentVersion();
    const uint32_t family = CurrentCPUFamily();
    const NSInteger grade = PDSDeviceGrade();
    const PDSKFDFlavor autoFlavor = PDSAutoDetectKFDFlavor();
    NSMutableArray<NSString *> *attempts = [NSMutableArray array];
    for (NSNumber *item in SupportedFlavorsInAutoOrder()) {
        NSString *name = PDSKFDFlavorName((PDSKFDFlavor)item.integerValue);
        if (name.length > 0) [attempts addObject:name];
    }
    return [NSString stringWithFormat:
            SJZ_NSSTR("iOS %ld.%ld.%ld family=0x%08x grade=%ld landa=%d physpuppet=%d smith=%d auto=%@ attempts=[%@] route=%@"),
            (long)v.major, (long)v.minor, (long)v.patch,
            family, (long)grade,
            PDSSupportsLanda(), PDSSupportsPhyspuppet(), PDSSupportsSmith(),
            PDSKFDFlavorName(autoFlavor) ?: SJZ_NSSTR("none"),
            [attempts componentsJoinedByString:SJZ_NSSTR(",")],
            PDSIsRelaxinDSVersion() ? SJZ_NSSTR("relaxin-ds") :
            (PDSIsSelector4Version() ? SJZ_NSSTR("selector4-kfd") : SJZ_NSSTR("unsupported"))];
}
