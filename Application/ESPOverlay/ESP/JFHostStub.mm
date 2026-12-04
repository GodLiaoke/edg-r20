//
//  JFHostStub.mm
//  EDG / ESPOverlay
//
//  JFHost（SpringBoard CAContext 宿主渲染）的最小桩。
//
//  为什么要有这个文件：
//    DrawESP.mm 现在在免越狱模式下会把图元交给 jfHost*，但 JFHost 的完整实现
//    （1908 行，依赖 JFImg/JFCore/JFESP/JFLuminMenu）还没搬进来。
//    先给出可编译、可链接、行为明确的空实现：
//      - jfHostReady() 返回 NO → DrawESP 会自动回落到 ImGui 路径
//      - 其余图元函数丢弃调用
//    这样两种模式都能编译通过，且越狱模式行为一字不变。
//
#include <stdint.h>
#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>

extern "C" {

void jfHostBegin(void) {}
void jfHostCommit(void) {}

void jfHostFillRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr)
{ (void)x0; (void)y0; (void)x1; (void)y1; (void)abgr; }

void jfHostStrokeRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w)
{ (void)x0; (void)y0; (void)x1; (void)y1; (void)abgr; (void)w; }

void jfHostStrokeLine(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w)
{ (void)x0; (void)y0; (void)x1; (void)y1; (void)abgr; (void)w; }

void jfHostText(const char *utf8, CGFloat x, CGFloat y, CGFloat size,
                uint32_t abgr, uint32_t shadowABGR, BOOL center)
{ (void)utf8; (void)x; (void)y; (void)size; (void)abgr; (void)shadowABGR; (void)center; }

void jfHostPoly(const CGPoint *pts, int n, uint32_t abgr, BOOL fill, CGFloat w)
{ (void)pts; (void)n; (void)abgr; (void)fill; (void)w; }

void jfHostPolyline(const CGPoint *pts, int n, uint32_t abgr, CGFloat w)
{ (void)pts; (void)n; (void)abgr; (void)w; }

// 关键：返回 NO，让 DrawESP 走 ImGui 分支。
BOOL jfHostReady(void) { return NO; }

CGFloat jfHostWidth(void)  { return 0; }
CGFloat jfHostHeight(void) { return 0; }

} // extern "C"
