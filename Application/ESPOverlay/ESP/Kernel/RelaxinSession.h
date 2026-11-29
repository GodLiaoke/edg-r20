#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, RelaxinSessionState) {
    RelaxinSessionStateIdle = 0,
    RelaxinSessionStateOpening,
    RelaxinSessionStateReady,
    RelaxinSessionStateFailed,
    RelaxinSessionStateClosed,
};

@interface RelaxinSession : NSObject

+ (BOOL)startWithKernelPath:(NSString *)kernelPath;
+ (RelaxinSessionState)state;
+ (void)shutdown;

@end

NS_ASSUME_NONNULL_END
