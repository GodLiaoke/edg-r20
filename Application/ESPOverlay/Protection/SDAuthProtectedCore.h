#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    SDAuthProtectedStringOrigin = 0,
    SDAuthProtectedStringHost = 1,
    SDAuthProtectedStringScheme = 2,
    SDAuthProtectedStringPortText = 3,
    SDAuthProtectedStringAudience = 4,
    SDAuthProtectedStringAppID = 5,
    SDAuthProtectedStringBundleID = 6,
    SDAuthProtectedStringBuild = 7,
    SDAuthProtectedStringVersion = 8,
    SDAuthProtectedStringSigningPublicKeyBase64 = 9,
    SDAuthProtectedStringPinnedCertificateSHA256Hex = 10,
    SDAuthProtectedStringSigningKeyID = 11,
    SDAuthProtectedStringKeychainService = 12,
    SDAuthProtectedStringKeychainAccessGroup = 13,
    SDAuthProtectedStringLicenseAccount = 14,
    SDAuthProtectedStringInstallIDAccount = 15,
    SDAuthProtectedStringExecutable = 16,
    SDAuthProtectedStringInfoBundleVersion = 17,
    SDAuthProtectedStringInfoBundleShortVersion = 18,
    SDAuthProtectedStringInfoBundleExecutable = 19,
    SDAuthProtectedStringNonce = 20,
    SDAuthProtectedStringDeviceID = 21,
    SDAuthProtectedStringBinaryHash = 22,
    SDAuthProtectedStringAppIDKey = 23,
    SDAuthProtectedStringBuildKey = 24,
    SDAuthProtectedStringAppVersionKey = 25,
    SDAuthProtectedStringClientTime = 26,
    SDAuthProtectedStringMessage = 27,
    SDAuthProtectedStringCode = 28,
    SDAuthProtectedStringRequestID = 29,
    SDAuthProtectedStringLicenseLabel = 30,
    SDAuthProtectedStringLicenseExpiresAt = 31,
    SDAuthProtectedStringLicenseCode = 32,
    SDAuthProtectedStringPathActivate = 33,
    SDAuthProtectedStringLauncherTicket = 34,
    SDAuthProtectedStringParentPID = 35,
    SDAuthProtectedStringPathHUDGrant = 36,
    SDAuthProtectedStringScopeLauncher = 37,
    SDAuthProtectedStringScopeHUDGrant = 38,
    SDAuthProtectedStringGrant = 39,
    SDAuthProtectedStringChildPID = 40,
    SDAuthProtectedStringPathHUDAuthorize = 41,
    SDAuthProtectedStringScopeHUD = 42,
    SDAuthProtectedStringHUDTicket = 43,
    SDAuthProtectedStringSequence = 44,
    SDAuthProtectedStringPathHUDHeartbeat = 45,
    SDAuthProtectedStringAlgorithm = 46,
    SDAuthProtectedStringAlgorithmES256 = 47,
    SDAuthProtectedStringKeyID = 48,
    SDAuthProtectedStringPayload = 49,
    SDAuthProtectedStringSignature = 50,
    SDAuthProtectedStringOK = 51,
    SDAuthProtectedStringIssuedAt = 52,
    SDAuthProtectedStringExpiresAt = 53,
    SDAuthProtectedStringServerTime = 54,
    SDAuthProtectedStringIssuerKey = 55,
    SDAuthProtectedStringIssuerValue = 56,
    SDAuthProtectedStringAudienceKey = 57,
    SDAuthProtectedStringScopeKey = 58,
    SDAuthProtectedStringBundleIDKey = 59,
    SDAuthProtectedStringBinarySHA256Key = 60,
    SDAuthProtectedStringHTTPMethodPOST = 61,
    SDAuthProtectedStringMIMEApplicationJSON = 62,
    SDAuthProtectedStringHeaderContentType = 63,
    SDAuthProtectedStringHeaderNoStore = 64,
    SDAuthProtectedStringHeaderCacheControl = 65,
    SDAuthProtectedStringHeaderClientAudience = 66,
    SDAuthProtectedStringMachODomain = 67,
    SDAuthProtectedStringHUDGrantEnvironment = 68,
    SDAuthProtectedStringHUDDeviceEnvironment = 69,
    SDAuthProtectedStringHUDParentPIDEnvironment = 70,
    SDAuthProtectedStringCount = 71
} SDAuthProtectedStringID;

size_t SDAuthProtectedDecode(SDAuthProtectedStringID identifier,
                               uint8_t *output,
                               size_t capacity);
void SDAuthProtectedWipe(void *bytes, size_t length);
bool SDAuthProtectedSelfTest(void);
uint16_t SDAuthProtectedExpectedPort(void);
bool SDAuthProtectedValidateLicenseLength(size_t length);
bool SDAuthProtectedValidateTemporalWindow(double now,
                                           double serverTime,
                                           double issuedAt,
                                           double expiresAt,
                                           size_t requestIDLength);

#ifdef __cplusplus
}
#endif
