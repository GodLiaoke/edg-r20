#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^SDAuthActivationCompletion)(BOOL success,
                                           NSString *message);
typedef void (^SDAuthGrantCompletion)(BOOL success,
                                      NSString *_Nullable grant,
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

NS_ASSUME_NONNULL_END
