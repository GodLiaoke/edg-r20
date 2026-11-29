//
//  HUDMainApplication.mm
//  TrollInstallerX  —  Helium 风格 HUD 主应用
//  Step 7: 修复触控失效的核心
//
//  真相：__completeAndRunAsPlugin 启动的 UIApplication 是残废的，
//        它不装 eventFetcher / eventDispatcher，
//        所以即使 BKSHIDEventCallback + _enqueueHIDEvent 也没用。
//  解法：init 里手动装载 UIEventFetcher，绑定到 eventDispatcher，
//        再把 dispatcher 挂到主 RunLoop。
//        照抄 Helium/TrollSpeed 的做法，逐行来自 HUDMainApplication.mm。
//

#import <notify.h>
#import <pthread.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import <os/log.h>

#import "HUDMainApplication.h"
#import "UIEventDispatcher.h"
#import "UIEventFetcher.h"
#import "UIApplication+Private.h"
#import "pac_helper.h"

@implementation HUDMainApplication

- (instancetype)init {
    if (self = [super init]) {
        

        do {
            // 1) 抓 UIApplication 内部私有 ivar: _eventDispatcher
            UIEventDispatcher *dispatcher = (UIEventDispatcher *)[self valueForKey:@"eventDispatcher"];
            if (!dispatcher) {
                
                break;
            }
            

            // 2) 把 RunLoop 事件源装到 dispatcher 上（iOS 16+ 直接调；iOS 15.1 及以下走 ARM64 pattern-match）
            if ([dispatcher respondsToSelector:@selector(_installEventRunLoopSources:)]) {
                CFRunLoopRef mainRunLoop = CFRunLoopGetMain();
                [dispatcher _installEventRunLoopSources:mainRunLoop];
                
            } else {
                // iOS 15.1 及以下：从 -[UIApplication _run] 的机器码里找 _installEventRunLoopSources: 的地址
                IMP runMethodIMP = class_getMethodImplementation([self class], @selector(_run));
                if (!runMethodIMP) {
                    
                    break;
                }

                uint32_t *runMethodPtr = (uint32_t *)make_sym_readable((void *)runMethodIMP);
                void (*orig_installEventRunLoopSources)(id, SEL, CFRunLoopRef) = NULL;

                for (int i = 0; i < 0x140; i++) {
                    // 找 mov x2, x0 / mov x0, x?（准备参数）
                    if (runMethodPtr[i] != 0xaa0003e2 ||
                        (runMethodPtr[i + 1] & 0xff000000) != 0xaa000000)
                        continue;

                    // 找紧接着的 BL 指令
                    uint32_t blInst = runMethodPtr[i + 2];
                    uint32_t *blInstPtr = &runMethodPtr[i + 2];
                    if ((blInst & 0xfc000000) != 0x94000000) continue;

                    int32_t blOffset = blInst & 0x03ffffff;
                    if (blOffset & 0x02000000) blOffset |= 0xfc000000;
                    blOffset <<= 2;
                    uint64_t blAddr = (uint64_t)blInstPtr + blOffset;

                    // 验证目标函数开头是 CBZ x0（_installEventRunLoopSources: 的特征）
                    uint32_t cbzInst = *((uint32_t *)make_sym_readable((void *)blAddr));
                    if ((cbzInst & 0xff000000) != 0xb4000000) continue;

                    orig_installEventRunLoopSources =
                        (void (*)(id, SEL, CFRunLoopRef))make_sym_callable((void *)blAddr);
                    break;
                }

                if (!orig_installEventRunLoopSources) {
                    
                    break;
                }

                CFRunLoopRef mainRunLoop = CFRunLoopGetMain();
                orig_installEventRunLoopSources(dispatcher,
                                                @selector(_installEventRunLoopSources:),
                                                mainRunLoop);
                
            }

            // 3) 创建 UIEventFetcher，绑定到 dispatcher 上
            UIEventFetcher *fetcher = [[objc_getClass("UIEventFetcher") alloc] init];
            [dispatcher setValue:fetcher forKey:@"eventFetcher"];

            if ([fetcher respondsToSelector:@selector(setEventFetcherSink:)]) {
                [fetcher setEventFetcherSink:dispatcher];
            } else {
                // iOS 15.1 及以下
                [fetcher setValue:dispatcher forKey:@"eventFetcherSink"];
            }

            [self setValue:fetcher forKey:@"eventFetcher"];
            
        } while (NO);
    }
    return self;
}

@end
