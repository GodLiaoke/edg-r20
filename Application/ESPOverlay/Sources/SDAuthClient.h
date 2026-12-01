#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^SDAuthActivationCompletion)(BOOL success,
                                           NSString *message);
typedef void (^SDAuthGrantCompletion)(BOOL success,
                                      NSString *_Nullable grant,
                                      NSString *message);
typedef void (^SDAuthOffsetsCompletion)(BOOL success,
                                        NSUInteger bytes,
                                        NSString *message);

@interface SDAuthClient : NSObject <NSURLSessionDelegate>

+ (instancetype)sharedClient;

@property(nonatomic, readonly, getter=isLauncherAuthorized) BOOL launcherAuthorized;
@property(nonatomic, readonly) NSString *licenseStatusText;
@property(nonatomic, readonly) NSString *licenseExpirationText;
@property(nonatomic, readonly) NSString *deviceIdentifier;
@property(nonatomic, readonly, nullable) NSString *storedLicenseCode;

- (void)activateLicenseCode:(NSString *)licenseCode
                 completion:(SDAuthActivationCompletion)completion;
- (void)activateStoredLicenseWithCompletion:(SDAuthActivationCompletion)completion;
- (void)requestHUDLaunchGrantWithCompletion:(SDAuthGrantCompletion)completion;

/// Runtime offset table.  Released by the license service only to an activated
/// client, decrypted in memory and applied to DFMOffsets; nothing is persisted.
/// `variant` is @"default" or @"beta".
- (void)fetchOffsetsWithVariant:(NSString *)variant
                     completion:(SDAuthOffsetsCompletion)completion;

/// Wipe the applied table and restore the compile-time defaults.
- (void)clearOffsets;

/// YES while a server-issued table is in effect.
+ (BOOL)offsetsApplied;

/// Version + announcement probe.  Both are public (no ticket needed) and never
/// block the UI: `version` is the payload.data of /v1/version, `notices` is the
/// items array of /v1/notice.  Either may be nil on transport failure.
- (void)fetchVersionAndNoticeWithCompletion:(void (^)(NSDictionary *_Nullable version,
                                                     NSArray *_Nullable notices,
                                                     NSString *_Nullable error))completion;

/// Runtime settings (feature switches, limits, maintenance flag).  Cached in
/// memory after the first successful fetch; never persisted.
- (void)fetchSettingsWithCompletion:(void (^)(NSDictionary *_Nullable settings,
                                              NSString *_Nullable error))completion;

/// Last fetched settings, or nil.  Purely additive cache.
+ (NSDictionary *_Nullable)cachedSettings;

/// Server-side feature gate.  Returns NO only when the keys exists in the cached
/// settings and is false; unknown keys keep the user's local choice.
FOUNDATION_EXPORT BOOL SDAuthFeatureAllowed(const char *key);

@end

/// Launch environment keys used only for the one-time HUD grant exchange.
FOUNDATION_EXPORT NSString *SDAuthHUDGrantEnvironmentKey;
FOUNDATION_EXPORT NSString *SDAuthHUDDeviceEnvironmentKey;
FOUNDATION_EXPORT NSString *SDAuthHUDParentPIDEnvironmentKey;

/// HUD-process authorization gate. Every task attach/read path consumes this
/// state in addition to the bootstrap and heartbeat checks.
FOUNDATION_EXPORT BOOL SDAuthAuthorizeHUDFromEnvironmentBlocking(void);
FOUNDATION_EXPORT BOOL SDAuthHUDGateIsOpen(void);
FOUNDATION_EXPORT void SDAuthCloseHUDGate(void);
FOUNDATION_EXPORT void SDAuthStartHUDHeartbeat(void);

/// Fail-closed process termination reserved for confirmed local runtime
/// integrity failures. Signed service rejections remain visible to the user as
/// activation diagnostics and never call this function.
FOUNDATION_EXPORT void SDAuthTerminateForIntegrityFailure(void);

/// The table currently applied in this process, or nil.  Used by the launcher to
/// hand the table to the HUD child through its spawn environment.
FOUNDATION_EXPORT NSString *_Nullable SDAuthCurrentOffsetTableJSON(void);

/// Environment key carrying the table to the HUD child.
FOUNDATION_EXPORT NSString *SDAuthOffsetsEnvironmentKey;

/// HUD child entry: apply the table received through the spawn environment.
/// Returns NO when no table was handed over (the child then draws nothing).
FOUNDATION_EXPORT BOOL SDAuthApplyOffsetsFromEnvironment(void);

NS_ASSUME_NONNULL_END
