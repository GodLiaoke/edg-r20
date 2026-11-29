#pragma once

// Startup code must avoid NSProcessInfo.operatingSystemVersion on arm64e.
// That API returns a 24-byte struct through an Objective-C message stub; the
// transformed build has previously tripped PAC in that ABI boundary.  Read
// the product version as a string and parse it into the same Foundation type.

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <sys/sysctl.h>

#include <stdio.h>

static inline NSOperatingSystemVersion SJZCurrentOperatingSystemVersion(void) {
    char productVersion[64] = {};
    size_t productVersionSize = sizeof(productVersion) - 1;
    if (sysctlbyname("kern.osproductversion",
                     productVersion,
                     &productVersionSize,
                     NULL,
                     0) != 0 ||
        productVersion[0] == '\0') {
        NSString *deviceVersion = [[UIDevice currentDevice] systemVersion];
        const char *deviceVersionCString = [deviceVersion UTF8String];
        if (deviceVersionCString) {
            snprintf(productVersion,
                     sizeof(productVersion),
                     "%s",
                     deviceVersionCString);
        }
    }

    unsigned major = 0;
    unsigned minor = 0;
    unsigned patch = 0;
    if (sscanf(productVersion, "%u.%u.%u", &major, &minor, &patch) < 1) {
        major = 0;
        minor = 0;
        patch = 0;
    }
    NSOperatingSystemVersion version = {};
    version.majorVersion = (NSInteger)major;
    version.minorVersion = (NSInteger)minor;
    version.patchVersion = (NSInteger)patch;
    return version;
}
