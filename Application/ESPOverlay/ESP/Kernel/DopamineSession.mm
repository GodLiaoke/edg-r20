#import "DSSession.h"
#include "DSMemory.h"
#include <atomic>
#include <unistd.h>

static std::atomic<DSSessionState> gState{DSSessionStateIdle};
@implementation DSSession
+ (BOOL)startWithKernelPath:(NSString *)kernelPath {
    (void)kernelPath;
    gState.store(DSSessionStateOpening);
    const bool ready = DSMemoryActivate();
    gState.store(ready ? DSSessionStateReady : DSSessionStateFailed);
    return ready;
}
+ (BOOL)usesDSForCurrentOS { return YES; }
+ (BOOL)usesPureTrollForCurrentOS { return NO; }
+ (BOOL)requiresKernelCacheForCurrentOS { return NO; }
+ (NSString *)localKernelCachePath { return nil; }
+ (NSString *)prepareKernelCachePath { return nil; }
+ (NSUInteger)localKernelPageSize { return (NSUInteger)getpagesize(); }
+ (NSString *)runtimeProfile {
    return [NSString stringWithFormat:@"RootHide 3.0.12-29 / %@ / %zuK", NSProcessInfo.processInfo.operatingSystemVersionString, DSMemoryGetPageSize() / 1024];
}
+ (DSSessionState)state { return gState.load(); }
+ (void)shutdown { DSMemoryUnbind(); gState.store(DSSessionStateClosed); }
@end
