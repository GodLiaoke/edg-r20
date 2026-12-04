//
//  JFHostLite.h
//  EDG / ESPOverlay
//
//  免越狱宿主渲染层的接口。与 Aurorion 的 JFHost.h 保持同名同签名，
//  这样 ESPDrawList.h 里的 extern 声明不用改，DrawESP.mm 也不用改。
//
#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>

#ifdef __cplusplus
extern "C" {
#endif

// 生命周期
BOOL     jfHostPrepare(void);
BOOL     jfHostReady(void);
BOOL     jfHostRegistered(void);
BOOL     jfHostRegisterLocalNow(NSString *why);
void     jfHostRelease(void);
uint32_t jfHostContextId(void);

// 画布
void     jfHostSetCanvas(CGFloat w, CGFloat h);
void     jfHostSetRotation(int deg);
int      jfHostRotation(void);
CGFloat  jfHostWidth(void);
CGFloat  jfHostHeight(void);
double   jfHostWindowLevel(void);
double   jfTouchWindowLevel(void);

// 显示列表
void     jfHostBegin(void);
void     jfHostFillRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr);
void     jfHostStrokeRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w);
void     jfHostStrokeLine(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w);
void     jfHostText(const char *utf8, CGFloat x, CGFloat y, CGFloat size,
                    uint32_t abgr, uint32_t shadowABGR, BOOL center);
void     jfHostPoly(const CGPoint *pts, int n, uint32_t abgr, BOOL fill, CGFloat w);
void     jfHostPolyline(const CGPoint *pts, int n, uint32_t abgr, CGFloat w);
void     jfHostCommit(void);
void     jfHostClearOnce(void);
void     jfHostSetAllHidden(BOOL hidden);

#ifdef __cplusplus
}
#endif
