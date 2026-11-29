#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, KFDSessionState) {
    KFDSessionStateIdle = 0,
    KFDSessionStatePreparingKernel,
    KFDSessionStateOpeningPrimitive,
    KFDSessionStatePromotingPrimitive,
    KFDSessionStateReady,
    KFDSessionStateFailed,
    KFDSessionStateClosed,
};

@interface KFDSession : NSObject

+ (nullable NSString *)localKernelCachePath;

+ (BOOL)startWithExploitName:(NSString *)exploitName
                       iOS14:(BOOL)iOS14
          supportsFullPhysRW:(BOOL)supportsFullPhysRW
                    isArm64e:(BOOL)isArm64e
                  kernelPath:(NSString *)kernelPath;

/// Select KFD/Relaxin from the live OS profile while keeping one reader API.
+ (BOOL)startAutomaticallyWithExploitName:(NSString *)exploitName
                                     iOS14:(BOOL)iOS14
                        supportsFullPhysRW:(BOOL)supportsFullPhysRW
                                  isArm64e:(BOOL)isArm64e
                                kernelPath:(NSString *)kernelPath;

+ (NSUInteger)localKernelPageSize;
+ (NSString *)runtimeProfile;

// Called after DSMemoryTryProcHandoff() has verified the local proc reader.
// On 15.x-16.5.0 this lets the raw KFD exploit clean up only after the
// DS-compatible proc_find/proc_vread path is already live.
+ (void)completeLocalProcHandoff;

+ (KFDSessionState)state;
+ (void)shutdown;

@end

NS_ASSUME_NONNULL_END
