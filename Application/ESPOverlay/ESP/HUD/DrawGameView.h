//
//  DrawGameView.m
//  TrollInstallerX
//
//  Created by zhs on 2026/4/11.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MetalKit/MetalKit.h>

extern uintptr_t libbase;
extern bool g_initialized;

#ifdef __cplusplus
extern "C" {
#endif

void HUDImGuiSubmitTouch(float normalizedX,
                         float normalizedY,
                         bool touching,
                         int pointerId,
                         int orientation);
void HUDImGuiResetTouch(void);
void HUDOpenMenu(void);
void HUDCloseMenu(void);

#ifdef __cplusplus
}
#endif

@interface DrawGameView : UIViewController <MTKViewDelegate>
@property (nonatomic, assign) double deviceFrameInterval;
@property (nonatomic, assign) double deviceFPS;
@property (nonatomic, strong) id<MTLDevice> device;
@property (nonatomic, strong) id<MTLCommandQueue> commandQueue;
@property (nonatomic, strong) CADisplayLink *displayLink;

+ (DrawGameView *)shareInstance;

@end
