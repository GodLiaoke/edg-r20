#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, DSSessionState) {
    DSSessionStateIdle = 0,
    DSSessionStateOpening,
    DSSessionStateReady,
    DSSessionStateFailed,
    DSSessionStateClosed,
};

@interface DSSession : NSObject

+ (BOOL)startWithKernelPath:(NSString *)kernelPath;
+ (BOOL)usesDSForCurrentOS;
+ (BOOL)usesPureTrollForCurrentOS;
+ (BOOL)requiresKernelCacheForCurrentOS;
+ (nullable NSString *)localKernelCachePath;
+ (nullable NSString *)prepareKernelCachePath;
+ (NSUInteger)localKernelPageSize;
+ (NSString *)runtimeProfile;
+ (DSSessionState)state;
+ (void)shutdown;

@end

NS_ASSUME_NONNULL_END
