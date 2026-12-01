#import "SDAuthClient.h"

#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <mach-o/loader.h>
#import <notify.h>
#import <signal.h>
#if defined(__cplusplus)
// This is an ObjC++ translation unit.  Including <stdatomic.h> here makes the
// SDK's <atomic> unparseable (it defines _Atomic as a macro), so map the C11
// spelling the rest of this file uses onto the C++ facilities instead.
#include <atomic>
#define _Atomic(T) std::atomic<T>
using std::memory_order_relaxed;
using std::memory_order_acquire;
using std::memory_order_release;
#else
#import <stdatomic.h>
#endif
#import <math.h>
#import <string.h>
#import <unistd.h>
#import "SDAuthProtectedCore.h"
#import "Protection/ProtectedStrings.h"
#import "SDAuthOffsetsKey.h"
#import "../ESP/DeltaForceOffsets.h"
#import <CommonCrypto/CommonCryptor.h>
#import <CommonCrypto/CommonHMAC.h>

NSString *SDAuthHUDGrantEnvironmentKey = nil;
NSString *SDAuthHUDDeviceEnvironmentKey = nil;
NSString *SDAuthHUDParentPIDEnvironmentKey = nil;

namespace {

static NSString *SDAuthProtectedString(SDAuthProtectedStringID identifier) {
    uint8_t buffer[192] = {};
    const size_t length = SDAuthProtectedDecode(identifier, buffer, sizeof(buffer));
    if (length == 0) return @"";
    NSString *value = [[NSString alloc] initWithBytes:buffer
                                               length:length
                                             encoding:NSUTF8StringEncoding];
    SDAuthProtectedWipe(buffer, sizeof(buffer));
    return value ?: @"";
}

static NSInteger SDAuthProtectedPort(void) {
    return (NSInteger)SDAuthProtectedExpectedPort();
}

// Keep the native protected-string table on the same fail-closed path as the
// rest of the local integrity checks.  The table is decoded only once for the
// self-test; individual protocol strings continue to use short-lived buffers.
static BOOL SDAuthProtectedRuntimeCheck(void) {
    static BOOL valid = NO;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        valid = SDAuthProtectedSelfTest() && SDAuthProtectedExpectedPort() != 0;
    });
    return valid;
}

#define SJZ_AUTH_STRING(identifier) SDAuthProtectedString(identifier)
#define kAuthOrigin SJZ_AUTH_STRING(SDAuthProtectedStringOrigin)
#define kAuthHost SJZ_AUTH_STRING(SDAuthProtectedStringHost)
#define kAuthScheme SJZ_AUTH_STRING(SDAuthProtectedStringScheme)
#define kAuthPortText SJZ_AUTH_STRING(SDAuthProtectedStringPortText)
#define kAuthAudience SJZ_AUTH_STRING(SDAuthProtectedStringAudience)
#define kAuthAppID SJZ_AUTH_STRING(SDAuthProtectedStringAppID)
#define kAuthBundleID SJZ_AUTH_STRING(SDAuthProtectedStringBundleID)
#define kAuthBuild SJZ_AUTH_STRING(SDAuthProtectedStringBuild)
#define kAuthVersion SJZ_AUTH_STRING(SDAuthProtectedStringVersion)
#define kSigningPublicKeyBase64 SJZ_AUTH_STRING(SDAuthProtectedStringSigningPublicKeyBase64)
#define kPinnedCertificateSHA256Hex SJZ_AUTH_STRING(SDAuthProtectedStringPinnedCertificateSHA256Hex)
#define kSigningKeyID SJZ_AUTH_STRING(SDAuthProtectedStringSigningKeyID)
#define kKeychainService SJZ_AUTH_STRING(SDAuthProtectedStringKeychainService)
#define kKeychainAccessGroup SJZ_AUTH_STRING(SDAuthProtectedStringKeychainAccessGroup)
#define kLicenseAccount SJZ_AUTH_STRING(SDAuthProtectedStringLicenseAccount)
#define kInstallIDAccount SJZ_AUTH_STRING(SDAuthProtectedStringInstallIDAccount)
#define kAuthExecutable SJZ_AUTH_STRING(SDAuthProtectedStringExecutable)
#define kAuthNonceKey SJZ_AUTH_STRING(SDAuthProtectedStringNonce)
#define kAuthDeviceIDKey SJZ_AUTH_STRING(SDAuthProtectedStringDeviceID)
#define kAuthBinaryHashKey SJZ_AUTH_STRING(SDAuthProtectedStringBinaryHash)
#define kAuthAppIDKey SJZ_AUTH_STRING(SDAuthProtectedStringAppIDKey)
#define kAuthBuildKey SJZ_AUTH_STRING(SDAuthProtectedStringBuildKey)
#define kAuthVersionKey SJZ_AUTH_STRING(SDAuthProtectedStringAppVersionKey)
#define kAuthClientTimeKey SJZ_AUTH_STRING(SDAuthProtectedStringClientTime)
#define kAuthMessageKey SJZ_AUTH_STRING(SDAuthProtectedStringMessage)
#define kAuthCodeKey SJZ_AUTH_STRING(SDAuthProtectedStringCode)
#define kAuthRequestIDKey SJZ_AUTH_STRING(SDAuthProtectedStringRequestID)
#define kAuthLicenseLabelKey SJZ_AUTH_STRING(SDAuthProtectedStringLicenseLabel)
#define kAuthLicenseExpiresKey SJZ_AUTH_STRING(SDAuthProtectedStringLicenseExpiresAt)
#define kAuthLicenseCodeKey SJZ_AUTH_STRING(SDAuthProtectedStringLicenseCode)
#define kAuthPathActivate SJZ_AUTH_STRING(SDAuthProtectedStringPathActivate)
#define kAuthLauncherTicketKey SJZ_AUTH_STRING(SDAuthProtectedStringLauncherTicket)
#define kAuthParentPIDKey SJZ_AUTH_STRING(SDAuthProtectedStringParentPID)
#define kAuthPathHUDGrant SJZ_AUTH_STRING(SDAuthProtectedStringPathHUDGrant)
#define kAuthScopeLauncher SJZ_AUTH_STRING(SDAuthProtectedStringScopeLauncher)
#define kAuthScopeHUDGrant SJZ_AUTH_STRING(SDAuthProtectedStringScopeHUDGrant)
#define kAuthGrantKey SJZ_AUTH_STRING(SDAuthProtectedStringGrant)
#define kAuthChildPIDKey SJZ_AUTH_STRING(SDAuthProtectedStringChildPID)
#define kAuthPathHUDAuthorize SJZ_AUTH_STRING(SDAuthProtectedStringPathHUDAuthorize)
#define kAuthScopeHUD SJZ_AUTH_STRING(SDAuthProtectedStringScopeHUD)
#define kAuthHUDTicketKey SJZ_AUTH_STRING(SDAuthProtectedStringHUDTicket)
#define kAuthSequenceKey SJZ_AUTH_STRING(SDAuthProtectedStringSequence)
#define kAuthPathHUDHeartbeat SJZ_AUTH_STRING(SDAuthProtectedStringPathHUDHeartbeat)
#define kAuthAlgorithmKey SJZ_AUTH_STRING(SDAuthProtectedStringAlgorithm)
#define kAuthAlgorithmES256 SJZ_AUTH_STRING(SDAuthProtectedStringAlgorithmES256)
#define kAuthKeyIDKey SJZ_AUTH_STRING(SDAuthProtectedStringKeyID)
#define kAuthPayloadKey SJZ_AUTH_STRING(SDAuthProtectedStringPayload)
#define kAuthSignatureKey SJZ_AUTH_STRING(SDAuthProtectedStringSignature)
#define kAuthOKKey SJZ_AUTH_STRING(SDAuthProtectedStringOK)
#define kAuthIssuedAtKey SJZ_AUTH_STRING(SDAuthProtectedStringIssuedAt)
#define kAuthExpiresAtKey SJZ_AUTH_STRING(SDAuthProtectedStringExpiresAt)
#define kAuthServerTimeKey SJZ_AUTH_STRING(SDAuthProtectedStringServerTime)
#define kAuthIssuerKey SJZ_AUTH_STRING(SDAuthProtectedStringIssuerKey)
#define kAuthIssuerValue SJZ_AUTH_STRING(SDAuthProtectedStringIssuerValue)
#define kAuthAudienceKey SJZ_AUTH_STRING(SDAuthProtectedStringAudienceKey)
#define kAuthScopeKey SJZ_AUTH_STRING(SDAuthProtectedStringScopeKey)
#define kAuthBundleIDKey SJZ_AUTH_STRING(SDAuthProtectedStringBundleIDKey)
#define kAuthBinarySHA256Key SJZ_AUTH_STRING(SDAuthProtectedStringBinarySHA256Key)
#define kAuthHTTPMethodPOST SJZ_AUTH_STRING(SDAuthProtectedStringHTTPMethodPOST)
#define kAuthMIMEJSON SJZ_AUTH_STRING(SDAuthProtectedStringMIMEApplicationJSON)
#define kAuthHeaderContentType SJZ_AUTH_STRING(SDAuthProtectedStringHeaderContentType)
#define kAuthHeaderNoStore SJZ_AUTH_STRING(SDAuthProtectedStringHeaderNoStore)
#define kAuthHeaderCacheControl SJZ_AUTH_STRING(SDAuthProtectedStringHeaderCacheControl)
#define kAuthHeaderClientAudience SJZ_AUTH_STRING(SDAuthProtectedStringHeaderClientAudience)
#define kAuthInfoBundleVersion SJZ_AUTH_STRING(SDAuthProtectedStringInfoBundleVersion)
#define kAuthInfoBundleShortVersion SJZ_AUTH_STRING(SDAuthProtectedStringInfoBundleShortVersion)
#define kAuthInfoBundleExecutable SJZ_AUTH_STRING(SDAuthProtectedStringInfoBundleExecutable)

static void SDAuthInitializeProtectedEnvironmentKeys(void)
    __attribute__((constructor));
static void SDAuthInitializeProtectedEnvironmentKeys(void) {
    @autoreleasepool {
        SDAuthHUDGrantEnvironmentKey =
            SJZ_AUTH_STRING(SDAuthProtectedStringHUDGrantEnvironment);
        SDAuthHUDDeviceEnvironmentKey =
            SJZ_AUTH_STRING(SDAuthProtectedStringHUDDeviceEnvironment);
        SDAuthHUDParentPIDEnvironmentKey =
            SJZ_AUTH_STRING(SDAuthProtectedStringHUDParentPIDEnvironment);
    }
}

static _Atomic(bool) gHUDGateOpen = false;
static dispatch_source_t gHUDHeartbeatTimer = nil;
static dispatch_queue_t gHUDHeartbeatQueue = nil;
static NSInteger gHUDHeartbeatFailures = 0;
static uint64_t gHUDHeartbeatSequence = 0;

static void PublishRuntimeState(const char *name, uint64_t state) {
    int token = NOTIFY_TOKEN_INVALID;
    if (notify_register_check(name, &token) != NOTIFY_STATUS_OK) return;
    notify_set_state(token, state);
    notify_post(name);
    notify_cancel(token);
}

static NSString *HexString(const uint8_t *bytes, size_t length) {
    static const char hex[] = "0123456789abcdef";
    NSMutableData *storage = [NSMutableData dataWithLength:length * 2];
    char *out = static_cast<char *>(storage.mutableBytes);
    for (size_t i = 0; i < length; ++i) {
        out[i * 2] = hex[(bytes[i] >> 4) & 0x0f];
        out[i * 2 + 1] = hex[bytes[i] & 0x0f];
    }
    return [[NSString alloc] initWithData:storage encoding:NSASCIIStringEncoding];
}

static NSString *SHA256Data(NSData *data) {
    uint8_t digest[CC_SHA256_DIGEST_LENGTH] = {};
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    return HexString(digest, sizeof(digest));
}

static NSString *SHA256String(NSString *value) {
    return SHA256Data([value dataUsingEncoding:NSUTF8StringEncoding] ?: NSData.data);
}

static NSData *Base64URLDecode(NSString *value) {
    if (![value isKindOfClass:NSString.class] || value.length == 0) return nil;
    NSString *normalized = [[value stringByReplacingOccurrencesOfString:@"-"
                                                               withString:@"+"]
                              stringByReplacingOccurrencesOfString:@"_"
                                                        withString:@"/"];
    const NSUInteger remainder = normalized.length % 4;
    if (remainder != 0) {
        normalized = [normalized stringByPaddingToLength:normalized.length + 4 - remainder
                                               withString:@"="
                                          startingAtIndex:0];
    }
    return [[NSData alloc] initWithBase64EncodedString:normalized options:0];
}

static NSString *Base64URLEncode(NSData *data) {
    NSString *encoded = [data base64EncodedStringWithOptions:0];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    return [encoded stringByReplacingOccurrencesOfString:@"=" withString:@""];
}

static NSString *RandomNonce(void) {
    uint8_t randomBytes[24] = {};
    if (SecRandomCopyBytes(kSecRandomDefault,
                           sizeof(randomBytes),
                           randomBytes) != errSecSuccess) {
        return NSUUID.UUID.UUIDString.lowercaseString;
    }
    return Base64URLEncode([NSData dataWithBytes:randomBytes
                                          length:sizeof(randomBytes)]);
}

static NSData *KeychainRead(NSString *account) {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kKeychainService,
        (__bridge id)kSecAttrAccount: account,
        (__bridge id)kSecAttrAccessGroup: kKeychainAccessGroup,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = nullptr;
    const OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query,
                                                &result);
    if (status != errSecSuccess || !result) return nil;
    return CFBridgingRelease(result);
}

static BOOL KeychainWrite(NSString *account, NSData *data) {
    NSDictionary *selector = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kKeychainService,
        (__bridge id)kSecAttrAccount: account,
        (__bridge id)kSecAttrAccessGroup: kKeychainAccessGroup,
    };
    NSDictionary *updates = @{
        (__bridge id)kSecValueData: data,
        (__bridge id)kSecAttrAccessible:
            (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    };
    const OSStatus updateStatus = SecItemUpdate(
        (__bridge CFDictionaryRef)selector,
        (__bridge CFDictionaryRef)updates);
    if (updateStatus == errSecSuccess) return YES;
    if (updateStatus != errSecItemNotFound) return NO;

    NSMutableDictionary *entry = [selector mutableCopy];
    [entry addEntriesFromDictionary:updates];
    return SecItemAdd((__bridge CFDictionaryRef)entry, nullptr) == errSecSuccess;
}

static void KeychainDelete(NSString *account) {
    NSDictionary *query = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kKeychainService,
        (__bridge id)kSecAttrAccount: account,
        (__bridge id)kSecAttrAccessGroup: kKeychainAccessGroup,
    };
    SecItemDelete((__bridge CFDictionaryRef)query);
}

static NSString *InstallIdentifier(void) {
    NSData *stored = KeychainRead(kInstallIDAccount);
    NSString *existing = stored.length > 0
        ? [[NSString alloc] initWithData:stored encoding:NSUTF8StringEncoding]
        : nil;
    if (existing.length >= 24) return existing;

    NSString *created = RandomNonce();
    if (KeychainWrite(kInstallIDAccount,
                      [created dataUsingEncoding:NSUTF8StringEncoding])) {
        return created;
    }
    NSString *vendor = UIDevice.currentDevice.identifierForVendor.UUIDString ?: @"none";
    return SHA256String([NSString stringWithFormat:@"%@|%@", vendor, kAuthBundleID]);
}

static NSString *CurrentDeviceIdentifier(void) {
    NSString *vendor = UIDevice.currentDevice.identifierForVendor.UUIDString ?: @"none";
    NSString *material = [NSString stringWithFormat:@"%@|%@|%@",
                           InstallIdentifier(), vendor, kAuthBundleID];
    return SHA256String(material);
}

static BOOL DeviceIdentifierMatchesCurrent(NSString *candidate) {
    if (![candidate isKindOfClass:NSString.class] || candidate.length != 64) {
        return NO;
    }
    NSString *current = CurrentDeviceIdentifier();
    return current.length == 64 && [candidate isEqualToString:current];
}

static BOOL MachOFixedNameEquals(const char rawName[16], const char *name) {
    uint8_t expected[16] = {};
    const size_t length = strlen(name);
    if (length > sizeof(expected)) return NO;
    memcpy(expected, name, length);
    return memcmp(rawName, expected, sizeof(expected)) == 0;
}

static void SHA256UpdateLarge(CC_SHA256_CTX *context,
                              const void *bytes,
                              uint64_t length) {
    const uint8_t *cursor = static_cast<const uint8_t *>(bytes);
    while (length > 0) {
        const CC_LONG chunk = (CC_LONG)MIN(length, (uint64_t)UINT32_MAX);
        CC_SHA256_Update(context, cursor, chunk);
        cursor += chunk;
        length -= chunk;
    }
}

static void SHA256UpdateLittleEndian64(CC_SHA256_CTX *context, uint64_t value) {
    uint8_t encoded[8] = {};
    for (NSUInteger index = 0; index < sizeof(encoded); ++index) {
        encoded[index] = (uint8_t)((value >> (index * 8)) & 0xff);
    }
    CC_SHA256_Update(context, encoded, (CC_LONG)sizeof(encoded));
}

static void SHA256UpdateLittleEndian32(CC_SHA256_CTX *context, uint32_t value) {
    uint8_t encoded[4] = {};
    for (NSUInteger index = 0; index < sizeof(encoded); ++index) {
        encoded[index] = (uint8_t)((value >> (index * 8)) & 0xff);
    }
    CC_SHA256_Update(context, encoded, (CC_LONG)sizeof(encoded));
}

static BOOL MachOSectionTypeIsZeroFill(uint32_t flags) {
    switch (flags & SECTION_TYPE) {
        case S_ZEROFILL:
        case S_GB_ZEROFILL:
        case S_THREAD_LOCAL_ZEROFILL:
            return YES;
        default:
            return NO;
    }
}

static NSString *NormalizedMachOExecutableSHA256(NSData *executable) {
    if (executable.length < sizeof(struct mach_header_64)) return @"";

    const uint8_t *bytes = static_cast<const uint8_t *>(executable.bytes);
    struct mach_header_64 header = {};
    memcpy(&header, bytes, sizeof(header));
    if (header.magic != MH_MAGIC_64 || header.ncmds == 0 ||
        header.ncmds > 4096 ||
        sizeof(header) + (uint64_t)header.sizeofcmds > executable.length) {
        return @"";
    }

    // Hash only file-backed __TEXT sections.  TrollStore/CoreTrust signing can
    // replace __LINKEDIT and rewrite header/load-command fields, while code and
    // read-only constants in these sections stay byte-for-byte unchanged.
    uint8_t hashDomain[64] = {};
    const size_t hashDomainLength = SDAuthProtectedDecode(
        SDAuthProtectedStringMachODomain, hashDomain, sizeof(hashDomain));
    if (hashDomainLength == 0 || hashDomainLength >= sizeof(hashDomain)) return @"";
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    // macho_auth_hash.py defines HASH_DOMAIN with a trailing NUL.  Append that
    // byte explicitly after the decoded bytes.  Omitting it made the device
    // send a different digest from the one registered by the packaging script
    // for the very same Mach-O.
    CC_SHA256_Update(&context, hashDomain, (CC_LONG)hashDomainLength);
    const uint8_t hashDomainTerminator = 0;
    CC_SHA256_Update(&context, &hashDomainTerminator,
                     (CC_LONG)sizeof(hashDomainTerminator));
    SDAuthProtectedWipe(hashDomain, sizeof(hashDomain));

    NSUInteger commandOffset = sizeof(header);
    uint32_t selectedSectionCount = 0;
    uint32_t textSegmentCount = 0;
    BOOL hasPrimaryTextSection = NO;
    for (uint32_t index = 0; index < header.ncmds; ++index) {
        if (commandOffset + sizeof(struct load_command) > executable.length) {
            return @"";
        }
        struct load_command load = {};
        memcpy(&load, bytes + commandOffset, sizeof(load));
        if (load.cmdsize < sizeof(load) ||
            commandOffset + (uint64_t)load.cmdsize > executable.length) {
            return @"";
        }
        if (load.cmd == LC_SEGMENT_64) {
            if (load.cmdsize < sizeof(struct segment_command_64)) {
                return @"";
            }
            struct segment_command_64 segment = {};
            memcpy(&segment, bytes + commandOffset, sizeof(segment));
            const uint64_t sectionTableSize =
                (uint64_t)segment.nsects * sizeof(struct section_64);
            if (sizeof(segment) + sectionTableSize > load.cmdsize) return @"";

            if (MachOFixedNameEquals(segment.segname, SEG_TEXT)) {
                ++textSegmentCount;
                if (segment.fileoff > executable.length ||
                    segment.filesize > executable.length - segment.fileoff) {
                    return @"";
                }
                const uint64_t segmentEnd = segment.fileoff + segment.filesize;
                NSUInteger sectionOffset =
                    commandOffset + sizeof(struct segment_command_64);
                for (uint32_t sectionIndex = 0;
                     sectionIndex < segment.nsects;
                     ++sectionIndex) {
                    if (sectionOffset + sizeof(struct section_64) >
                        commandOffset + (uint64_t)load.cmdsize) {
                        return @"";
                    }
                    struct section_64 section = {};
                    memcpy(&section, bytes + sectionOffset, sizeof(section));
                    sectionOffset += sizeof(section);

                    if (!MachOFixedNameEquals(section.segname, SEG_TEXT)) {
                        return @"";
                    }
                    if (section.size == 0 ||
                        MachOSectionTypeIsZeroFill(section.flags)) {
                        continue;
                    }
                    if (section.offset > executable.length ||
                        section.size > executable.length - section.offset ||
                        section.offset < segment.fileoff ||
                        section.offset + section.size > segmentEnd) {
                        return @"";
                    }

                    SHA256UpdateLarge(&context, segment.segname,
                                      sizeof(segment.segname));
                    SHA256UpdateLarge(&context, section.sectname,
                                      sizeof(section.sectname));
                    SHA256UpdateLittleEndian64(&context, section.size);
                    SHA256UpdateLarge(&context, bytes + section.offset,
                                      section.size);
                    ++selectedSectionCount;
                    if (MachOFixedNameEquals(section.sectname, SECT_TEXT)) {
                        hasPrimaryTextSection = YES;
                    }
                }
            }
        }
        commandOffset += load.cmdsize;
    }

    if (commandOffset != sizeof(header) + (uint64_t)header.sizeofcmds ||
        textSegmentCount != 1 || !hasPrimaryTextSection ||
        selectedSectionCount == 0) {
        return @"";
    }
    SHA256UpdateLittleEndian32(&context, selectedSectionCount);
    uint8_t digest[CC_SHA256_DIGEST_LENGTH] = {};
    CC_SHA256_Final(digest, &context);
    return HexString(digest, sizeof(digest));
}

static NSString *CurrentExecutableSHA256(void) {
    static NSString *hash = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *path = NSBundle.mainBundle.executablePath;
        NSData *executable = path.length > 0
            ? [NSData dataWithContentsOfFile:path
                                     options:NSDataReadingMappedIfSafe
                                       error:nil]
            : nil;
        hash = NormalizedMachOExecutableSHA256(executable ?: NSData.data);
    });
    return hash ?: @"";
}

static NSData *PinnedCertificateDigest(void) {
    NSString *hex = kPinnedCertificateSHA256Hex.lowercaseString;
    if (hex.length != CC_SHA256_DIGEST_LENGTH * 2) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:CC_SHA256_DIGEST_LENGTH];
    uint8_t *bytes = static_cast<uint8_t *>(data.mutableBytes);
    for (NSUInteger i = 0; i < data.length; ++i) {
        unsigned int byte = 0;
        NSString *pair = [hex substringWithRange:NSMakeRange(i * 2, 2)];
        NSScanner *scanner = [NSScanner scannerWithString:pair];
        if (![scanner scanHexInt:&byte]) return nil;
        bytes[i] = (uint8_t)byte;
    }
    return data;
}

static SecKeyRef CopySigningPublicKey(void) {
    NSData *raw = [[NSData alloc] initWithBase64EncodedString:
                   kSigningPublicKeyBase64 options:0];
    if (raw.length != 65 || ((const uint8_t *)raw.bytes)[0] != 0x04) return nil;
    NSDictionary *attributes = @{
        (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
        (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPublic,
        (__bridge id)kSecAttrKeySizeInBits: @256,
    };
    CFErrorRef error = nullptr;
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)raw,
                                         (__bridge CFDictionaryRef)attributes,
                                         &error);
    if (error) CFRelease(error);
    return key;
}

// Return a stable, non-sensitive reason for a local preflight failure.  The
// previous boolean-only check made a BUILD mismatch indistinguishable from a
// broken protocol table and, more importantly, stopped the activation request
// before the service could record the actual build/hash it received.
static NSString *LocalIntegrityFailureCode(void) {
    if (!SDAuthProtectedRuntimeCheck()) return @"CORE";
    NSBundle *bundle = NSBundle.mainBundle;
    if (![bundle.bundleIdentifier isEqualToString:kAuthBundleID]) return @"BUNDLE";
    NSDictionary *info = bundle.infoDictionary;
    if (![info[kAuthInfoBundleVersion] isEqual:kAuthBuild]) return @"BUILD";
    if (![info[kAuthInfoBundleShortVersion] isEqual:kAuthVersion]) return @"VERSION";
    if (![info[kAuthInfoBundleExecutable] isEqual:kAuthExecutable]) return @"EXECUTABLE";

    NSURLComponents *origin = [NSURLComponents componentsWithString:kAuthOrigin];
    if (![origin.scheme isEqualToString:kAuthScheme] ||
        ![origin.host isEqualToString:kAuthHost] ||
        origin.port.integerValue != SDAuthProtectedPort()) {
        return @"ENDPOINT";
    }
    if (PinnedCertificateDigest().length != CC_SHA256_DIGEST_LENGTH) return @"PIN";
    SecKeyRef key = CopySigningPublicKey();
    if (!key) return @"PUBLIC_KEY";
    CFRelease(key);
    if (CurrentExecutableSHA256().length != CC_SHA256_DIGEST_LENGTH * 2) return @"HASH";

    Dl_info symbolInfo = {};
    if (dladdr((const void *)&SDAuthHUDGateIsOpen, &symbolInfo) == 0 ||
        !symbolInfo.dli_fname) {
        return @"IMAGE";
    }
    NSString *symbolImage = [NSString stringWithUTF8String:symbolInfo.dli_fname];
    if (![symbolImage.lastPathComponent isEqualToString:
          NSBundle.mainBundle.executablePath.lastPathComponent]) {
        return @"IMAGE";
    }
    return nil;
}

static BOOL LocalIntegrityCheck(void) {
    return LocalIntegrityFailureCode() == nil;
}

static NSDictionary *CommonRequestFields(NSString *nonce,
                                          NSString *deviceID) {
    return @{
        kAuthNonceKey: nonce,
        kAuthDeviceIDKey: deviceID,
        kAuthBinaryHashKey: CurrentExecutableSHA256(),
        kAuthAppIDKey: kAuthAppID,
        kAuthBuildKey: kAuthBuild,
        kAuthVersionKey: kAuthVersion,
        kAuthClientTimeKey: @((long long)NSDate.date.timeIntervalSince1970),
    };
}

static NSString *CanonicalLicenseCode(NSString *input) {
    NSString *trimmed = [input stringByTrimmingCharactersInSet:
                         NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.uppercaseString;
}

static NSString *HumanDate(NSTimeInterval timestamp) {
    if (timestamp <= 0) return @"";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
    formatter.dateFormat = @"yyyy-MM-dd HH:mm";
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:timestamp]];
}

// Server denials are signed protocol results, including BUILD_REJECTED. They
// stay visible during activation diagnostics instead of becoming a local
// tamper termination. The short request id correlates the result server-side
// without disclosing the submitted license code.
static NSString *ShortRequestIdentifier(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    NSString *requestID = (NSString *)value;
    if (requestID.length == 0) return @"";
    return [requestID substringToIndex:MIN((NSUInteger)10, requestID.length)];
}

static NSString *SignedServerDiagnostic(NSDictionary *claims,
                                        NSString *fallbackMessage) {
    NSString *message = [claims[kAuthMessageKey] isKindOfClass:NSString.class]
        ? claims[kAuthMessageKey] : fallbackMessage;
    if (message.length == 0) message = @"服务器拒绝了本次验证";
    NSString *code = [claims[kAuthCodeKey] isKindOfClass:NSString.class]
        ? claims[kAuthCodeKey] : @"UNKNOWN";
    NSString *requestID = ShortRequestIdentifier(claims[kAuthRequestIDKey]);
    return requestID.length > 0
        ? [NSString stringWithFormat:@"%@\n诊断: %@ · 请求 %@", message, code, requestID]
        : [NSString stringWithFormat:@"%@\n诊断: %@", message, code];
}

} // namespace

// ---------------------------------------------------------------------------
// Server-issued runtime offset table.
//
// The table never ships inside the app: it arrives AES-256-CBC encrypted under
// a one-shot key wrapped with RSA-OAEP, is applied to the runtime DFMOffsets
// variables in memory only, and is wiped on teardown.  Nothing touches disk.
// ---------------------------------------------------------------------------
static _Atomic(bool) gOffsetsApplied = false;
// Plaintext table of the current process; forwarded to the HUD child via its
// spawn environment so the child never has to hold a launcher ticket.
static NSString *gOffsetTableJSON = nil;
// Runtime settings cache (in memory only).
static NSDictionary *gCachedSettings = nil;

static SecKeyRef CopyOffsetsPrivateKey(void) {
    NSData *der = [NSData dataWithBytes:kSDAuthOffsetsKeyDER
                                 length:kSDAuthOffsetsKeyDERLen];
    NSDictionary *attributes = @{
        (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
        (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPrivate,
    };
    CFErrorRef error = NULL;
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)der,
                                         (__bridge CFDictionaryRef)attributes,
                                         &error);
    if (error) CFRelease(error);
    return key;
}

static NSData *OffsetsBase64(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    return [[NSData alloc] initWithBase64EncodedString:(NSString *)value options:0];
}

static BOOL OffsetsConstantTimeEqual(NSData *lhs, NSData *rhs) {
    if (lhs.length != rhs.length) return NO;
    const uint8_t *x = (const uint8_t *)lhs.bytes;
    const uint8_t *y = (const uint8_t *)rhs.bytes;
    uint8_t diff = 0;
    for (NSUInteger i = 0; i < lhs.length; ++i) diff |= (uint8_t)(x[i] ^ y[i]);
    return diff == 0;
}

static NSMutableData *DecryptOffsetsEnvelope(NSDictionary *data) {
    NSData *ek = OffsetsBase64(data[@"ek"]);
    NSData *iv = OffsetsBase64(data[@"iv"]);
    NSData *ct = OffsetsBase64(data[@"ct"]);
    NSData *mac = OffsetsBase64(data[@"mac"]);
    if (ek.length == 0 || iv.length != kCCBlockSizeAES128 ||
        ct.length == 0 || mac.length != CC_SHA256_DIGEST_LENGTH) {
        return nil;
    }
    SecKeyRef key = CopyOffsetsPrivateKey();
    if (!key) return nil;
    CFErrorRef error = NULL;
    NSData *aesKey = CFBridgingRelease(SecKeyCreateDecryptedData(
        key, kSecKeyAlgorithmRSAEncryptionOAEPSHA256,
        (__bridge CFDataRef)ek, &error));
    CFRelease(key);
    if (error) { CFRelease(error); return nil; }
    if (aesKey.length != kCCKeySizeAES256) return nil;

    NSMutableData *macInput = [NSMutableData dataWithData:iv];
    [macInput appendData:ct];
    uint8_t computed[CC_SHA256_DIGEST_LENGTH] = {0};
    CCHmac(kCCHmacAlgSHA256, aesKey.bytes, aesKey.length,
           macInput.bytes, macInput.length, computed);
    NSData *expected = [NSData dataWithBytes:computed length:sizeof(computed)];
    if (!OffsetsConstantTimeEqual(mac, expected)) return nil;

    size_t moved = 0;
    NSMutableData *out = [NSMutableData dataWithLength:ct.length + kCCBlockSizeAES128];
    CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES,
                                     kCCOptionPKCS7Padding,
                                     aesKey.bytes, aesKey.length, iv.bytes,
                                     ct.bytes, ct.length,
                                     out.mutableBytes, out.length, &moved);
    if (status != kCCSuccess) return nil;
    out.length = moved;
    return out;
}

static void ApplyOffsetsTable(NSDictionary *table) {
#define DFM_APPLY_NS(name) { NSDictionary *ns_ = table[name]; if ([ns_ isKindOfClass:NSDictionary.class]) {
#define DFM_APPLY_FIELD(key, target) do { \
        NSNumber *value_ = ns_[key]; \
        if ([value_ isKindOfClass:NSNumber.class]) { \
            (target) = (uint64_t)value_.unsignedLongLongValue; \
        } \
    } while (0)
#define DFM_APPLY_NS_END() } }
#include "SDAuthOffsetsApply.inc"
#undef DFM_APPLY_NS
#undef DFM_APPLY_FIELD
#undef DFM_APPLY_NS_END
}

static void ResetOffsetsTable(void) {
#define DFM_RESET(ns, field, value) do { DFMOffsets::ns::field = (uint64_t)(value); } while (0)
#include "SDAuthOffsetsReset.inc"
#undef DFM_RESET
}

@interface SDAuthClient ()
@property(nonatomic, readwrite, getter=isLauncherAuthorized) BOOL launcherAuthorized;
@property(nonatomic, copy) NSDictionary *launcherEnvelope;
@property(nonatomic, copy) NSDictionary *launcherClaims;
@property(nonatomic, copy) NSDictionary *hudEnvelope;
@property(nonatomic, copy) NSDictionary *hudClaims;
@property(nonatomic, copy) NSString *hudDeviceID;
@property(nonatomic, strong) NSURLSession *session;
- (void)authorizeHUDGrant:(NSString *)grant
                 deviceID:(NSString *)deviceID
               completion:(SDAuthActivationCompletion)completion;
- (void)sendHUDHeartbeatWithCompletion:(SDAuthActivationCompletion)completion;
@end

@implementation SDAuthClient

+ (instancetype)sharedClient {
    static SDAuthClient *client = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        client = [[SDAuthClient alloc] initPrivate];
    });
    return client;
}

- (instancetype)init {
    return [SDAuthClient sharedClient];
}

- (instancetype)initPrivate {
    self = [super init];
    if (!self) return nil;
    NSURLSessionConfiguration *configuration =
        [NSURLSessionConfiguration ephemeralSessionConfiguration];
    configuration.timeoutIntervalForRequest = 12.0;
    configuration.timeoutIntervalForResource = 18.0;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    configuration.URLCache = nil;
    NSOperationQueue *queue = [[NSOperationQueue alloc] init];
    queue.maxConcurrentOperationCount = 2;
    _session = [NSURLSession sessionWithConfiguration:configuration
                                             delegate:self
                                        delegateQueue:queue];
    return self;
}

- (NSString *)storedLicenseCode {
    NSData *data = KeychainRead(kLicenseAccount);
    NSString *code = data.length > 0
        ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        : nil;
    return code.length > 0 ? code : nil;
}

- (NSString *)deviceIdentifier {
    return CurrentDeviceIdentifier();
}

- (NSString *)licenseStatusText {
    if (!self.launcherAuthorized) return @"等待激活";
    NSString *label = self.launcherClaims[kAuthLicenseLabelKey];
    return label.length > 0 ? [NSString stringWithFormat:@"已激活 · %@", label]
                            : @"已激活 · 服务器在线校验通过";
}

- (NSString *)licenseExpirationText {
    NSNumber *expiration = self.launcherClaims[kAuthLicenseExpiresKey];
    NSString *date = HumanDate(expiration.doubleValue);
    return date.length > 0 ? [NSString stringWithFormat:@"到期时间 %@", date] : @"";
}

- (void)activateStoredLicenseWithCompletion:(SDAuthActivationCompletion)completion {
    NSString *stored = self.storedLicenseCode;
    if (stored.length == 0) {
        if (completion) completion(NO, @"请输入激活码");
        return;
    }
    [self activateLicenseCode:stored completion:completion];
}

- (void)activateLicenseCode:(NSString *)licenseCode
                 completion:(SDAuthActivationCompletion)completion {
    NSString *localFailure = LocalIntegrityFailureCode();
    // A metadata-only mismatch (BUILD/VERSION/BUNDLE/EXECUTABLE) must still
    // reach /v1/activate.  The server needs the real app_id/version/build/hash
    // tuple to distinguish a stale registration from a malformed client, and
    // its signed BUILD diagnostic includes the request id for correlation.
    // Protocol/core failures remain local and never construct a request.
    if ([localFailure isEqualToString:@"CORE"] ||
        [localFailure isEqualToString:@"ENDPOINT"] ||
        [localFailure isEqualToString:@"PIN"] ||
        [localFailure isEqualToString:@"PUBLIC_KEY"] ||
        [localFailure isEqualToString:@"HASH"] ||
        [localFailure isEqualToString:@"IMAGE"]) {
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(NO, [NSString stringWithFormat:
                                @"客户端完整性校验失败\n诊断: %@",
                                localFailure ?: @"CORE"]);
            });
        }
        return;
    }
    NSString *canonical = CanonicalLicenseCode(licenseCode);
    if (!SDAuthProtectedValidateLicenseLength(canonical.length)) {
        if (completion) completion(NO, @"激活码格式错误");
        return;
    }
    NSString *nonce = RandomNonce();
    NSString *deviceID = CurrentDeviceIdentifier();
    NSMutableDictionary *body = [CommonRequestFields(nonce, deviceID) mutableCopy];
    body[kAuthLicenseCodeKey] = canonical;

    [self postPath:kAuthPathActivate body:body completion:
     ^(NSDictionary *response, NSString *transportMessage, BOOL fatal) {
        if (fatal) {
            SDAuthTerminateForIntegrityFailure();
            return;
        }
        NSString *error = nil;
        NSDictionary *claims = [self verifiedEnvelope:response
                                         expectedScope:kAuthScopeLauncher
                                                 nonce:nonce
                                              deviceID:deviceID
                                                 error:&error];
        if (!claims) {
            self.launcherAuthorized = NO;
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(NO, error ?: transportMessage ?: @"服务器校验失败");
                });
            }
            return;
        }
        // A signed server success does not override a local metadata failure.
        // Keep the request/response observable while retaining the launcher
        // gate until the installed bundle is rebuilt with matching metadata.
        if (localFailure.length > 0) {
            self.launcherAuthorized = NO;
            if (completion) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(NO, [NSString stringWithFormat:
                                    @"客户端完整性校验失败\n诊断: %@",
                                    localFailure]);
                });
            }
            return;
        }
        self.launcherEnvelope = response;
        self.launcherClaims = claims;
        self.launcherAuthorized = YES;
        KeychainWrite(kLicenseAccount,
                      [canonical dataUsingEncoding:NSUTF8StringEncoding]);
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(YES, @"激活成功");
            });
        }
    }];
}

- (void)requestHUDLaunchGrantWithCompletion:(SDAuthGrantCompletion)completion {
    if (!self.launcherAuthorized || self.launcherEnvelope.count == 0) {
        if (completion) completion(NO, nil, @"请先完成激活验证");
        return;
    }
    if (!LocalIntegrityCheck()) {
        if (completion) completion(NO, nil, @"客户端完整性校验失败，请重新安装当前版本");
        return;
    }
    NSString *nonce = RandomNonce();
    NSString *deviceID = CurrentDeviceIdentifier();
    NSMutableDictionary *body = [CommonRequestFields(nonce, deviceID) mutableCopy];
    body[kAuthLauncherTicketKey] = self.launcherClaims[kAuthLauncherTicketKey] ?: @"";
    body[kAuthParentPIDKey] = @((int)getpid());

    [self postPath:kAuthPathHUDGrant body:body completion:
     ^(NSDictionary *response, NSString *transportMessage, BOOL fatal) {
        if (fatal) {
            SDAuthTerminateForIntegrityFailure();
            return;
        }
        NSString *error = nil;
        NSDictionary *claims = [self verifiedEnvelope:response
                                         expectedScope:kAuthScopeHUDGrant
                                                 nonce:nonce
                                              deviceID:deviceID
                                                 error:&error];
        NSString *grant = claims[kAuthGrantKey];
        BOOL valid = claims != nil && grant.length >= 32;
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(valid,
                           valid ? grant : nil,
                           valid ? @"HUD 二次校验通过" :
                                   (error ?: transportMessage ?: @"HUD 授权失败"));
            });
        }
    }];
}

- (void)authorizeHUDGrant:(NSString *)grant
                 deviceID:(NSString *)deviceID
               completion:(SDAuthActivationCompletion)completion {
    if (!LocalIntegrityCheck()) {
        if (completion) completion(NO, @"客户端完整性校验失败，请重新安装当前版本");
        return;
    }
    // The spawn environment is only a transport between the launcher and the
    // HUD child. Never let it select a different server-side device binding.
    if (!DeviceIdentifierMatchesCurrent(deviceID)) {
        SDAuthTerminateForIntegrityFailure();
        return;
    }
    NSString *nonce = RandomNonce();
    NSMutableDictionary *body = [CommonRequestFields(nonce, deviceID) mutableCopy];
    body[kAuthGrantKey] = grant;
    NSString *parentPID = NSProcessInfo.processInfo.environment[SDAuthHUDParentPIDEnvironmentKey];
    body[kAuthParentPIDKey] = @([parentPID intValue] > 1 ? [parentPID intValue] : (int)getppid());
    body[kAuthChildPIDKey] = @((int)getpid());

    [self postPath:kAuthPathHUDAuthorize body:body completion:
     ^(NSDictionary *response, NSString *transportMessage, BOOL fatal) {
        if (fatal) {
            SDAuthTerminateForIntegrityFailure();
            return;
        }
        NSString *error = nil;
        NSDictionary *claims = [self verifiedEnvelope:response
                                         expectedScope:kAuthScopeHUD
                                                 nonce:nonce
                                              deviceID:deviceID
                                                 error:&error];
        if (claims) {
            self.hudEnvelope = response;
            self.hudClaims = claims;
            self.hudDeviceID = deviceID;
            atomic_store_explicit(&gHUDGateOpen, true, memory_order_release);
        } else {
            atomic_store_explicit(&gHUDGateOpen, false, memory_order_release);
        }
        if (completion) completion(claims != nil,
                                   claims ? @"HUD 在线授权成功" :
                                            (error ?: transportMessage ?: @"HUD 在线授权失败"));
    }];
}

- (void)sendHUDHeartbeatWithCompletion:(SDAuthActivationCompletion)completion {
    NSString *deviceID = self.hudDeviceID;
    if (!SDAuthHUDGateIsOpen() || self.hudEnvelope.count == 0 ||
        !DeviceIdentifierMatchesCurrent(deviceID)) {
        SDAuthCloseHUDGate();
        if (completion) completion(NO, @"HUD 会话不存在");
        return;
    }
    NSString *nonce = RandomNonce();
    NSMutableDictionary *body = [CommonRequestFields(nonce, deviceID) mutableCopy];
    body[kAuthHUDTicketKey] = self.hudClaims[kAuthHUDTicketKey] ?: @"";
    body[kAuthSequenceKey] = @(++gHUDHeartbeatSequence);

    [self postPath:kAuthPathHUDHeartbeat body:body completion:
     ^(NSDictionary *response, NSString *transportMessage, BOOL fatal) {
        if (fatal) {
            SDAuthTerminateForIntegrityFailure();
            return;
        }
        NSString *error = nil;
        NSDictionary *claims = [self verifiedEnvelope:response
                                         expectedScope:kAuthScopeHUD
                                                 nonce:nonce
                                              deviceID:deviceID
                                                 error:&error];
        if (claims) {
            self.hudEnvelope = response;
            self.hudClaims = claims;
        }
        if (completion) completion(claims != nil,
                                   claims ? kAuthOKKey :
                                            (error ?: transportMessage ?: @"heartbeat failed"));
    }];
}

- (NSDictionary *)verifiedSignedPayload:(NSDictionary *)envelope
                                      error:(NSString **)errorOut {
    if (![envelope isKindOfClass:NSDictionary.class] ||
        ![envelope[kAuthAlgorithmKey] isEqual:kAuthAlgorithmES256] ||
        ![envelope[kAuthKeyIDKey] isEqual:kSigningKeyID] ||
        ![envelope[kAuthPayloadKey] isKindOfClass:NSDictionary.class]) {
        if (errorOut) *errorOut = @"服务器签名信封格式错误";
        return nil;
    }
    NSDictionary *payloadObject = envelope[kAuthPayloadKey];
    NSError *serializationError = nil;
    NSJSONWritingOptions options = NSJSONWritingSortedKeys;
    if (@available(iOS 13.0, *)) {
        options |= NSJSONWritingWithoutEscapingSlashes;
    }
    NSData *payloadData = [NSJSONSerialization dataWithJSONObject:payloadObject
                                                          options:options
                                                            error:&serializationError];
    NSString *encodedSignature = [envelope[kAuthSignatureKey] isKindOfClass:NSString.class]
        ? envelope[kAuthSignatureKey] : nil;
    NSData *signature = Base64URLDecode(encodedSignature);
    SecKeyRef key = CopySigningPublicKey();
    if (!key || payloadData.length == 0 || signature.length == 0) {
        if (key) CFRelease(key);
        if (errorOut) *errorOut = @"服务器签名材料错误";
        return nil;
    }
    CFErrorRef verificationError = nullptr;
    BOOL signatureValid = SecKeyVerifySignature(
        key,
        kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
        (__bridge CFDataRef)payloadData,
        (__bridge CFDataRef)signature,
        &verificationError);
    CFRelease(key);
    if (verificationError) CFRelease(verificationError);
    if (!signatureValid) {
        if (errorOut) *errorOut = @"服务器签名校验失败";
        return nil;
    }
    return payloadObject;
}

- (NSDictionary *)verifiedEnvelope:(NSDictionary *)envelope
                     expectedScope:(NSString *)scope
                             nonce:(NSString *)nonce
                          deviceID:(NSString *)deviceID
                             error:(NSString **)errorOut {
    NSString *signatureError = nil;
    NSDictionary *claims = [self verifiedSignedPayload:envelope error:&signatureError];
    if (!claims) {
        if (errorOut) *errorOut = signatureError;
        SDAuthTerminateForIntegrityFailure();
        return nil;
    }
    if (![claims[kAuthOKKey] boolValue]) {
        // `integrity_failure` is a server classification. During activation,
        // BUILD_REJECTED, expiry, device limits, and lookup failures must all
        // remain visible with their signed diagnostic details.
        if (errorOut) *errorOut = SignedServerDiagnostic(
            claims, @"服务器拒绝了本次授权");
        return nil;
    }
    const NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    NSNumber *issuedAt = [claims[kAuthIssuedAtKey] isKindOfClass:NSNumber.class]
        ? claims[kAuthIssuedAtKey] : nil;
    NSNumber *expiresAt = [claims[kAuthExpiresAtKey] isKindOfClass:NSNumber.class]
        ? claims[kAuthExpiresAtKey] : nil;
    NSNumber *serverTime = [claims[kAuthServerTimeKey] isKindOfClass:NSNumber.class]
        ? claims[kAuthServerTimeKey] : nil;
    NSString *requestID = [claims[kAuthRequestIDKey] isKindOfClass:NSString.class]
        ? claims[kAuthRequestIDKey] : nil;
    BOOL valid = [claims[kAuthIssuerKey] isKindOfClass:NSString.class] &&
                 [claims[kAuthIssuerKey] isEqualToString:kAuthIssuerValue] &&
                 [claims[kAuthAudienceKey] isKindOfClass:NSString.class] &&
                 [claims[kAuthAudienceKey] isEqualToString:kAuthAudience] &&
                 [claims[kAuthScopeKey] isKindOfClass:NSString.class] &&
                 [claims[kAuthScopeKey] isEqualToString:scope] &&
                 [claims[kAuthNonceKey] isKindOfClass:NSString.class] &&
                 [claims[kAuthNonceKey] isEqualToString:nonce] &&
                 [claims[kAuthDeviceIDKey] isKindOfClass:NSString.class] &&
                 [claims[kAuthDeviceIDKey] isEqualToString:deviceID] &&
                 DeviceIdentifierMatchesCurrent(deviceID) &&
                 [claims[kAuthBundleIDKey] isKindOfClass:NSString.class] &&
                 [claims[kAuthBundleIDKey] isEqualToString:kAuthAppID] &&
                 [claims[kAuthBuildKey] isKindOfClass:NSString.class] &&
                 [claims[kAuthBuildKey] isEqualToString:kAuthBuild] &&
                 [claims[kAuthBinarySHA256Key] isKindOfClass:NSString.class] &&
                 [claims[kAuthBinarySHA256Key] isEqualToString:CurrentExecutableSHA256()] &&
                 issuedAt != nil && expiresAt != nil && serverTime != nil &&
                 SDAuthProtectedValidateTemporalWindow(now,
                                                       serverTime.doubleValue,
                                                       issuedAt.doubleValue,
                                                       expiresAt.doubleValue,
                                                       requestID.length);
    if (!valid) {
        if (errorOut) *errorOut = @"服务器授权字段校验失败";
        SDAuthTerminateForIntegrityFailure();
        return nil;
    }
    return claims;
}

- (void)postPath:(NSString *)path
            body:(NSDictionary *)body
      completion:(void (^)(NSDictionary *response,
                           NSString *message,
                           BOOL fatal))completion {
    NSURL *url = [NSURL URLWithString:[kAuthOrigin stringByAppendingString:path]];
    if (!url || ![url.scheme isEqual:kAuthScheme] ||
        ![url.host isEqual:kAuthHost] ||
        url.port.integerValue != SDAuthProtectedPort()) {
        if (completion) completion(nil, @"授权端点完整性失败", YES);
        return;
    }
    NSError *jsonError = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:body options:0 error:&jsonError];
    if (!json) {
        if (completion) completion(nil, @"请求编码失败", NO);
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = kAuthHTTPMethodPOST;
    request.HTTPBody = json;
    [request setValue:kAuthMIMEJSON forHTTPHeaderField:kAuthHeaderContentType];
    [request setValue:kAuthHeaderNoStore forHTTPHeaderField:kAuthHeaderCacheControl];
    [request setValue:kAuthAudience forHTTPHeaderField:kAuthHeaderClientAudience];
    // CDN 白名单头：源站前置 CDN 对无此头的请求会返回 JS 挑战页，
    // 因此每个授权请求都必须携带（名字与取值都是签发方分配的固定值）。
    [request setValue:SJZ_NSSTR("n7zuy6yCVJs5MG2zPA07zyFO")
   forHTTPHeaderField:SJZ_NSSTR("X-EG-ed84fa2c")];

    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *networkError) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        NSURL *responseURL = response.URL;
        NSDictionary *object = nil;
        if (data.length > 0) {
            object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        }
        if (networkError || ![http isKindOfClass:NSHTTPURLResponse.class]) {
            if (completion) completion(nil, @"授权服务器连接失败", NO);
            return;
        }
        if (![responseURL.scheme isEqualToString:kAuthScheme] ||
            ![responseURL.host isEqualToString:kAuthHost] ||
            responseURL.port.integerValue != SDAuthProtectedPort()) {
            if (completion) completion(nil, @"授权响应端点完整性失败", YES);
            return;
        }
        if (http.statusCode != 200) {
            NSString *signatureError = nil;
            NSDictionary *signedPayload =
                [self verifiedSignedPayload:object error:&signatureError];
            if (!signedPayload) {
                if (completion) completion(nil,
                    signatureError ?: @"服务器错误响应签名失败", YES);
                return;
            }
            // A signed HTTP 4xx is a service decision, even when the server
            // labels it `integrity_failure`. Preserve its envelope and return
            // it as a visible activation diagnostic rather than a SIGKILL.
            if (completion) completion(object,
                SignedServerDiagnostic(signedPayload, @"服务器拒绝了本次验证"), NO);
            return;
        }
        if (completion) completion(object, kAuthOKKey, NO);
    }];
    [task resume];
}

- (void)URLSession:(NSURLSession *)session
        didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
          completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition disposition,
                                      NSURLCredential *_Nullable credential))completionHandler {
    (void)session;
    if (![challenge.protectionSpace.authenticationMethod
          isEqual:NSURLAuthenticationMethodServerTrust]) {
        completionHandler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
        return;
    }
    NSString *host = challenge.protectionSpace.host;
    NSInteger port = challenge.protectionSpace.port;
    if (![host isEqualToString:kAuthHost] || port != SDAuthProtectedPort()) {
        completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
        return;
    }

    SecTrustRef trust = challenge.protectionSpace.serverTrust;
    // SecTrustCopyCertificateChain was introduced in iOS 15.  The iOS 14
    // deployment still needs exact leaf pinning, so use the older
    // SecTrustGetCertificateAtIndex API on that runtime instead of calling a
    // weak-linked iOS 15 symbol (which would be a null call on iOS 14).
    CFArrayRef chain = nil;
    SecCertificateRef certificate = nil;
    if (trust) {
        if (@available(iOS 15.0, *)) {
            chain = SecTrustCopyCertificateChain(trust);
            certificate = chain && CFArrayGetCount(chain) > 0
                ? (SecCertificateRef)CFArrayGetValueAtIndex(chain, 0)
                : nil;
            if (certificate) CFRetain(certificate);
        } else {
            certificate = SecTrustGetCertificateAtIndex(trust, 0);
            if (certificate) CFRetain(certificate);
        }
    }
    NSData *certificateData = certificate
        ? CFBridgingRelease(SecCertificateCopyData(certificate))
        : nil;
    if (chain) CFRelease(chain);
    NSData *expected = PinnedCertificateDigest();
    uint8_t digestBytes[CC_SHA256_DIGEST_LENGTH] = {};
    if (certificateData.length > 0) {
        CC_SHA256(certificateData.bytes,
                  (CC_LONG)certificateData.length,
                  digestBytes);
    }
    NSData *actual = [NSData dataWithBytes:digestBytes length:sizeof(digestBytes)];
    BOOL pinned = trust && expected.length == actual.length &&
        [expected isEqualToData:actual];
    // The service uses a self-signed certificate whose SHA-256 is compiled
    // into the client. Exact leaf pinning is the trust decision here; asking
    // the system to build a public CA chain after matching the pinned leaf
    // causes device-only false negatives for this private endpoint.
    if (certificate) CFRelease(certificate);
    if (pinned) {
        completionHandler(NSURLSessionAuthChallengeUseCredential,
                          [NSURLCredential credentialForTrust:trust]);
        return;
    }
    completionHandler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *_Nullable request))completionHandler {
    (void)session;
    (void)task;
    (void)response;
    (void)request;
    completionHandler(nil);
    SDAuthTerminateForIntegrityFailure();
}

// ---------------------------------------------------------------------------
// Runtime offsets
// ---------------------------------------------------------------------------
- (void)fetchOffsetsWithVariant:(NSString *)variant
                     completion:(SDAuthOffsetsCompletion)completion {
    NSString *name = variant.length ? variant : @"default";
    if (!self.launcherAuthorized || self.launcherClaims.count == 0) {
        if (completion) completion(NO, 0, @"请先完成激活验证");
        return;
    }
    NSString *ticket = self.launcherClaims[kAuthLauncherTicketKey];
    if (![ticket isKindOfClass:NSString.class] || ticket.length < 32) {
        if (completion) completion(NO, 0, @"启动授权缺失，请重新激活");
        return;
    }
    NSString *nonce = RandomNonce();
    NSString *deviceID = CurrentDeviceIdentifier();
    NSMutableDictionary *body = [CommonRequestFields(nonce, deviceID) mutableCopy];
    body[kAuthLauncherTicketKey] = ticket;
    body[@"variant"] = name;

    [self postPath:@"/v1/offsets" body:body completion:
     ^(NSDictionary *response, NSString *transportMessage, BOOL fatal) {
        if (fatal) {
            if (completion) completion(NO, 0, @"授权端点不可信，已拒绝");
            return;
        }
        NSDictionary *claims = [response isKindOfClass:NSDictionary.class]
            ? response[@"payload"] : nil;
        if (![claims isKindOfClass:NSDictionary.class]) {
            if (completion) completion(NO, 0, transportMessage ?: @"偏移表响应无效");
            return;
        }
        if (![claims[kAuthOKKey] boolValue]) {
            if (completion) {
                completion(NO, 0, SignedServerDiagnostic(claims, @"偏移表未签发"));
            }
            return;
        }
        NSDictionary *data = [claims[@"data"] isKindOfClass:NSDictionary.class]
            ? claims[@"data"] : nil;
        NSMutableData *plain = DecryptOffsetsEnvelope(data);
        if (!plain) {
            if (completion) completion(NO, 0, @"偏移表解密或校验失败");
            return;
        }
        NSError *jsonError = nil;
        id parsed = [NSJSONSerialization JSONObjectWithData:plain
                                                    options:0
                                                      error:&jsonError];
        if (![parsed isKindOfClass:NSDictionary.class]) {
            if (completion) completion(NO, 0, @"偏移表格式错误");
            return;
        }
        ApplyOffsetsTable(parsed);
        atomic_store_explicit(&gOffsetsApplied, true, memory_order_release);
        gOffsetTableJSON = [[NSString alloc] initWithData:plain
                                                 encoding:NSUTF8StringEncoding];
        const NSUInteger bytes = plain.length;
        if (plain.mutableBytes) {
            memset((void *)plain.mutableBytes, 0, plain.length);
        }
        if (completion) completion(YES, bytes, @"偏移表已应用");
    }];
}

- (void)clearOffsets {
    ResetOffsetsTable();
    atomic_store_explicit(&gOffsetsApplied, false, memory_order_release);
    gOffsetTableJSON = nil;
}

+ (BOOL)offsetsApplied {
    return atomic_load_explicit(&gOffsetsApplied, memory_order_acquire);
}

// Public metadata probes.  These endpoints carry no secret, so the signed
// envelope is only unwrapped far enough to read payload.ok/data.
- (void)fetchVersionAndNoticeWithCompletion:(void (^)(NSDictionary *,
                                                      NSArray *,
                                                      NSString *))completion {
    NSString *base = kAuthOrigin;
    NSString *versionPath = [NSString stringWithFormat:
        @"/v1/version?app_id=%@&build=%@", kAuthAppID, kAuthBuild];
    NSString *noticePath = [NSString stringWithFormat:
        @"/v1/notice?app_id=%@", kAuthAppID];
    NSURLSession *session = self.session ?: NSURLSession.sharedSession;
    dispatch_group_t group = dispatch_group_create();
    __block NSDictionary *versionData = nil;
    __block NSArray *noticeItems = nil;
    __block NSString *firstError = nil;

    void (^probe)(NSString *, void (^)(NSDictionary *)) =
    ^(NSString *path, void (^consume)(NSDictionary *)) {
        NSURL *url = [NSURL URLWithString:[base stringByAppendingString:path]];
        if (!url) { firstError = firstError ?: @"授权端点不可用"; return; }
        dispatch_group_enter(group);
        NSURLSessionDataTask *task = [session dataTaskWithURL:url
            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (data.length > 0) {
                id envelope = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([envelope isKindOfClass:NSDictionary.class]) {
                    id payload = envelope[@"payload"];
                    if ([payload isKindOfClass:NSDictionary.class] &&
                        [payload[@"ok"] boolValue]) {
                        id body = payload[@"data"];
                        if ([body isKindOfClass:NSDictionary.class]) consume(body);
                    }
                }
            } else if (!firstError) {
                firstError = error.localizedDescription ?: @"网络不可用";
            }
            dispatch_group_leave(group);
        }];
        [task resume];
    };

    probe(versionPath, ^(NSDictionary *body) { versionData = body; });
    probe(noticePath, ^(NSDictionary *body) {
        id items = body[@"items"];
        if ([items isKindOfClass:NSArray.class]) noticeItems = items;
    });

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (completion) completion(versionData, noticeItems, firstError);
    });
}

// Settings probe.  Additive: caches the last result in memory for the launcher
// to consult synchronously (e.g. the maintenance flag).
- (void)fetchSettingsWithCompletion:(void (^)(NSDictionary *,
                                              NSString *))completion {
    NSString *path = [NSString stringWithFormat:@"/v1/settings?app_id=%@", kAuthAppID];
    NSURL *url = [NSURL URLWithString:[kAuthOrigin stringByAppendingString:path]];
    NSURLSession *session = self.session ?: NSURLSession.sharedSession;
    if (!url) {
        if (completion) completion(nil, @"设置端点不可用");
        return;
    }
    NSURLSessionDataTask *task = [session dataTaskWithURL:url
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSDictionary *items = nil;
        if (data.length > 0) {
            id envelope = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([envelope isKindOfClass:NSDictionary.class]) {
                id payload = envelope[@"payload"];
                if ([payload isKindOfClass:NSDictionary.class] &&
                    [payload[@"ok"] boolValue]) {
                    id body = payload[@"data"];
                    if ([body isKindOfClass:NSDictionary.class]) {
                        id candidate = body[@"items"];
                        if ([candidate isKindOfClass:NSDictionary.class]) {
                            items = candidate;
                            gCachedSettings = [candidate copy];
                        }
                    }
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(items, items ? nil : (error.localizedDescription ?: @"设置获取失败"));
        });
    }];
    [task resume];
}

+ (NSDictionary *)cachedSettings {
    return gCachedSettings;
}

BOOL SDAuthFeatureAllowed(const char *key) {
    if (!key || !*key) return YES;
    NSDictionary *settings = gCachedSettings;
    if (!settings) return YES;               // not fetched yet: keep local choice
    NSString *name = [NSString stringWithUTF8String:key];
    if (!name) return YES;
    id value = settings[name];
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value boolValue];
    return YES;                              // unknown key: keep local choice
}

@end

BOOL SDAuthAuthorizeHUDFromEnvironmentBlocking(void) {
    atomic_store_explicit(&gHUDGateOpen, false, memory_order_release);
    NSDictionary<NSString *, NSString *> *environment = NSProcessInfo.processInfo.environment;
    NSString *grant = environment[SDAuthHUDGrantEnvironmentKey];
    NSString *deviceID = environment[SDAuthHUDDeviceEnvironmentKey];
    NSString *currentDeviceID = CurrentDeviceIdentifier();
    if (grant.length < 32 || currentDeviceID.length != 64 ||
        ![deviceID isKindOfClass:NSString.class] ||
        ![deviceID isEqualToString:currentDeviceID] ||
        !LocalIntegrityCheck()) {
        return NO;
    }
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block BOOL authorized = NO;
    [[SDAuthClient sharedClient] authorizeHUDGrant:grant
                                          deviceID:deviceID
                                        completion:^(BOOL success, __unused NSString *message) {
        authorized = success;
        dispatch_semaphore_signal(semaphore);
    }];
    const long waitResult = dispatch_semaphore_wait(
        semaphore,
        dispatch_time(DISPATCH_TIME_NOW, 18 * NSEC_PER_SEC));
    if (waitResult != 0 || !authorized) {
        atomic_store_explicit(&gHUDGateOpen, false, memory_order_release);
        PublishRuntimeState("com.df.runtime.node.auth-ready", 0);
        return NO;
    }
    return SDAuthHUDGateIsOpen();
}

BOOL SDAuthHUDGateIsOpen(void) {
    return atomic_load_explicit(&gHUDGateOpen, memory_order_acquire);
}

void SDAuthCloseHUDGate(void) {
    atomic_store_explicit(&gHUDGateOpen, false, memory_order_release);
    PublishRuntimeState("com.df.runtime.node.auth-ready", 0);
    PublishRuntimeState("com.df.runtime.node.ready", 0);
    PublishRuntimeState("com.df.runtime.node.ds-ready", 0);
    PublishRuntimeState("com.df.runtime.node.render-ready", 0);
    PublishRuntimeState("com.df.runtime.surface.visible-state", 0);
}

void SDAuthStartHUDHeartbeat(void) {
    if (!SDAuthHUDGateIsOpen() || gHUDHeartbeatTimer) return;
    gHUDHeartbeatQueue = dispatch_queue_create("com.df.runtime.auth.hb",
                                               DISPATCH_QUEUE_SERIAL);
    gHUDHeartbeatTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,
                                                0,
                                                0,
                                                gHUDHeartbeatQueue);
    dispatch_source_set_timer(gHUDHeartbeatTimer,
                              dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC),
                              30 * NSEC_PER_SEC,
                              2 * NSEC_PER_SEC);
    dispatch_source_set_event_handler(gHUDHeartbeatTimer, ^{
        [[SDAuthClient sharedClient] sendHUDHeartbeatWithCompletion:
         ^(BOOL success, __unused NSString *message) {
            dispatch_async(gHUDHeartbeatQueue, ^{
                if (success) {
                    gHUDHeartbeatFailures = 0;
                    return;
                }
                ++gHUDHeartbeatFailures;
                if (gHUDHeartbeatFailures < 2) return;
                SDAuthCloseHUDGate();
                dispatch_source_cancel(gHUDHeartbeatTimer);
                gHUDHeartbeatTimer = nil;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC),
                               dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    kill(getpid(), SIGKILL);
                    _exit(173);
                });
            });
        }];
    });
    dispatch_resume(gHUDHeartbeatTimer);
}

void SDAuthTerminateForIntegrityFailure(void) {
    SDAuthCloseHUDGate();
    kill(getpid(), SIGKILL);
    _exit(173);
}

NSString *SDAuthOffsetsEnvironmentKey = @"EDG_OFFSETS";

NSString *SDAuthCurrentOffsetTableJSON(void) {
    return gOffsetTableJSON;
}

BOOL SDAuthApplyOffsetsFromEnvironment(void) {
    const char *raw = getenv(SDAuthOffsetsEnvironmentKey.UTF8String);
    if (!raw || !*raw) return NO;
    const size_t length = strlen(raw);
    NSData *data = [NSData dataWithBytes:raw length:length];
    NSError *error = nil;
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
    if (![parsed isKindOfClass:NSDictionary.class]) return NO;
    ApplyOffsetsTable(parsed);
    atomic_store_explicit(&gOffsetsApplied, true, memory_order_release);
    gOffsetTableJSON = [[NSString alloc] initWithBytes:raw
                                                length:length
                                              encoding:NSUTF8StringEncoding];
    return YES;
}
