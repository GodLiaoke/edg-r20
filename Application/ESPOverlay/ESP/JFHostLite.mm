//
//  JFHostLite.mm
//  EDG / ESPOverlay
//
//  免越狱可用的宿主渲染层（替换早期的 JFHostStub.mm 空桩）。
//
//  原理（与 Aurorion 的 JFHost 同一套，只是砍掉了悬浮球/菜单那棵 UI 树）：
//    1. 本进程建一个全屏 UIWindow，windowLevel 抬到 10,000,000
//    2. 从 window 的私有 `-_contextId` 取出它的 CAContext id
//    3. 通过 SpringBoardServices 的 SBSAccessibilityWindowHostingController
//       调 `registerWindowWithContextID:atLevel:` 把这个 context 交给 SpringBoard
//       → 于是**别的进程（游戏）在前台时，我们的图层依然被合成到屏幕上**
//    4. 所有图元写进一个显示列表，主线程 drawRect: 用 CoreGraphics 画出来
//
//  这就是自签 app 不需要越狱也能覆盖游戏画面的原因：不 fork、不注入，
//  只是把自己窗口的 CAContext 托管给 SpringBoard。
//

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

#include <mutex>
#include <vector>
#include <string>
#include <cmath>

#import "JFHostLite.h"

// ── 图层级别 ─────────────────────────────────────────────────────────
static const double kJFLiteDrawLevel = 10000000.0;

// ── 图元 ─────────────────────────────────────────────────────────────
namespace {

enum PrimKind { kPrimFill = 1, kPrimBox, kPrimLine, kPrimText, kPrimPoly };

struct Prim {
    int kind;
    CGFloat x0, y0, x1, y1;
    uint32_t color;
    CGFloat width;
    CGFloat size;
    BOOL center;
    std::vector<CGPoint> pts;
    std::string text;
};

std::mutex gPrimLock;
std::vector<Prim> gPrims;
BOOL gFrameOpen = NO;

// 画布
CGFloat gCanvasW = 0, gCanvasH = 0;
int gRotation = 0;

// 窗口
UIWindow *gWin = nil;
UIView *gCanvas = nil;
uint32_t gCtxId = 0;
BOOL gRegistered = NO;
void *gController = nullptr;

} // namespace

// ── 颜色转换：ABGR -> UIColor ────────────────────────────────────────
static UIColor *JFColorFromABGR(uint32_t abgr)
{
    CGFloat a = ((abgr >> 24) & 0xFF) / 255.0;
    CGFloat b = ((abgr >> 16) & 0xFF) / 255.0;
    CGFloat g = ((abgr >>  8) & 0xFF) / 255.0;
    CGFloat r = ( abgr        & 0xFF) / 255.0;
    if (a == 0) a = 1.0;   // 很多调用点不填 alpha，按不透明处理
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

// ── 画布视图 ─────────────────────────────────────────────────────────
@interface JFLiteCanvasView : UIView
@end

@implementation JFLiteCanvasView

- (BOOL)isOpaque { return NO; }
- (BOOL)userInteractionEnabled { return NO; }

- (void)drawRect:(CGRect)rect
{
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    std::lock_guard<std::mutex> lock(gPrimLock);
    if (gPrims.empty()) return;

    CGContextSetShouldAntialias(ctx, true);
    CGContextSetAllowsAntialiasing(ctx, true);

    for (const Prim &p : gPrims) {
        CGContextSetStrokeColorWithColor(ctx, JFColorFromABGR(p.color).CGColor);
        CGContextSetFillColorWithColor(ctx, JFColorFromABGR(p.color).CGColor);
        CGContextSetLineWidth(ctx, p.width > 0 ? p.width : 1.0);

        switch (p.kind) {
        case kPrimFill:
            CGContextFillRect(ctx, CGRectMake(p.x0, p.y0, p.x1 - p.x0, p.y1 - p.y0));
            break;
        case kPrimBox:
            CGContextStrokeRect(ctx, CGRectMake(p.x0, p.y0, p.x1 - p.x0, p.y1 - p.y0));
            break;
        case kPrimLine:
            CGContextMoveToPoint(ctx, p.x0, p.y0);
            CGContextAddLineToPoint(ctx, p.x1, p.y1);
            CGContextStrokePath(ctx);
            break;
        case kPrimPoly: {
            if (p.pts.size() < 2) break;
            CGContextBeginPath(ctx);
            CGContextMoveToPoint(ctx, p.pts[0].x, p.pts[0].y);
            for (size_t i = 1; i < p.pts.size(); i++) {
                CGContextAddLineToPoint(ctx, p.pts[i].x, p.pts[i].y);
            }
            CGContextClosePath(ctx);
            CGContextStrokePath(ctx);
            break;
        }
        case kPrimText: {
            if (p.text.empty()) break;
            NSString *s = [NSString stringWithUTF8String:p.text.c_str()];
            UIFont *font = [UIFont boldSystemFontOfSize:(p.size > 0 ? p.size : 12.0)];
            NSDictionary *attrs = @{ NSFontAttributeName: font,
                                     NSForegroundColorAttributeName: JFColorFromABGR(p.color) };
            CGSize sz = [s sizeWithAttributes:attrs];
            CGFloat tx = p.center ? (p.x0 - sz.width / 2.0) : p.x0;
            [s drawAtPoint:CGPointMake(tx, p.y0) withAttributes:attrs];
            break;
        }
        default:
            break;
        }
    }
}

@end

// ── SpringBoard 托管 ─────────────────────────────────────────────────
static Class JFLiteHostingClass(void)
{
    Class C = objc_getClass("SBSAccessibilityWindowHostingController");
    if (C) return C;

    void *h = dlopen("/System/Library/PrivateFrameworks/SpringBoardServices.framework/SpringBoardServices",
                     RTLD_LAZY | RTLD_GLOBAL);
    if (!h) h = dlopen("SpringBoardServices", RTLD_LAZY | RTLD_GLOBAL);

    C = objc_getClass("SBSAccessibilityWindowHostingController");
    if (C) return C;

    @try {
        NSBundle *b = [NSBundle bundleWithPath:
                       @"/System/Library/PrivateFrameworks/SpringBoardServices.framework"];
        if (b) [b load];
    } @catch (NSException *e) { (void)e; }

    return objc_getClass("SBSAccessibilityWindowHostingController");
}

static uint32_t JFLiteContextId(UIWindow *w)
{
    if (!w) return 0;
    uint32_t cid = 0;
    SEL sel = NSSelectorFromString(@"_contextId");
    if ([w respondsToSelector:sel]) {
        NSMethodSignature *sig = [w methodSignatureForSelector:sel];
        if (sig) {
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            [inv setTarget:w];
            [inv setSelector:sel];
            [inv invoke];
            unsigned int v = 0;
            [inv getReturnValue:&v];
            cid = v;
        }
    }
    return cid;
}

static BOOL JFLiteRegister(uint32_t cid, double level)
{
    if (!cid) return NO;

    Class C = JFLiteHostingClass();
    if (!C) return NO;

    if (!gController) {
        @try {
            id obj = ((id (*)(id, SEL))objc_msgSend)((id)C, sel_registerName("alloc"));
            obj = ((id (*)(id, SEL))objc_msgSend)(obj, sel_registerName("init"));
            gController = (__bridge_retained void *)obj;
        } @catch (NSException *e) {
            gController = nullptr;
            return NO;
        }
    }
    if (!gController) return NO;

    @try {
        id ctl = (__bridge id)gController;
        NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:"v@:Id"];
        if (!sig) return NO;
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        [inv setTarget:ctl];
        [inv setSelector:NSSelectorFromString(@"registerWindowWithContextID:atLevel:")];
        unsigned c = cid;
        double lv = level;
        [inv setArgument:&c atIndex:2];
        [inv setArgument:&lv atIndex:3];
        [inv invoke];
        return YES;
    } @catch (NSException *e) {
        return NO;
    }
}

// ── 公开接口 ─────────────────────────────────────────────────────────
extern "C" {

BOOL jfHostPrepare(void)
{
    if (gWin && gCtxId) return YES;

    if (![NSThread isMainThread]) {
        __block BOOL ok = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ ok = jfHostPrepare(); });
        return ok;
    }

    CGRect screen = [UIScreen mainScreen].bounds;
    gCanvasW = screen.size.width;
    gCanvasH = screen.size.height;

    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)sc; break; }
    }

    if (scene) {
        gWin = [[UIWindow alloc] initWithWindowScene:scene];
    } else {
        gWin = [[UIWindow alloc] initWithFrame:screen];
    }
    gWin.frame = screen;
    gWin.windowLevel = (UIWindowLevel)kJFLiteDrawLevel;
    gWin.backgroundColor = [UIColor clearColor];
    gWin.userInteractionEnabled = NO;
    gWin.hidden = NO;

    gCanvas = [[JFLiteCanvasView alloc] initWithFrame:screen];
    gCanvas.backgroundColor = [UIColor clearColor];
    gCanvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [gWin addSubview:gCanvas];

    gWin.rootViewController = [[UIViewController alloc] init];
    gWin.rootViewController.view.backgroundColor = [UIColor clearColor];
    [gWin.rootViewController.view addSubview:gCanvas];
    gCanvas.frame = gWin.rootViewController.view.bounds;

    [gWin makeKeyAndVisible];
    // 不抢 key：立刻让回原来的 key window，但仍保持可见
    [CATransaction flush];

    gCtxId = JFLiteContextId(gWin);
    if (!gCtxId) {
        // 有些系统要等一次 runloop 才分配 contextId
        for (int i = 0; i < 10 && gCtxId == 0; i++) {
            [CATransaction flush];
            gCtxId = JFLiteContextId(gWin);
        }
    }

    gRegistered = JFLiteRegister(gCtxId, kJFLiteDrawLevel);
    NSLog(@"[EDG] JFHostLite ready ctx=%u registered=%d", gCtxId, (int)gRegistered);
    return gCtxId != 0;
}

BOOL jfHostReady(void) { return gCtxId != 0; }
uint32_t jfHostContextId(void) { return gCtxId; }
BOOL jfHostRegistered(void) { return gRegistered; }
BOOL jfHostRegisterLocalNow(NSString *why) { (void)why; return JFLiteRegister(gCtxId, kJFLiteDrawLevel); }

CGFloat jfHostWidth(void)  { return gCanvasW; }
CGFloat jfHostHeight(void) { return gCanvasH; }
void jfHostSetCanvas(CGFloat w, CGFloat h) { gCanvasW = w; gCanvasH = h; }
void jfHostSetRotation(int deg) { gRotation = deg; }
int  jfHostRotation(void) { return gRotation; }
double jfHostWindowLevel(void) { return kJFLiteDrawLevel; }
double jfTouchWindowLevel(void) { return kJFLiteDrawLevel; }

void jfHostBegin(void)
{
    std::lock_guard<std::mutex> lock(gPrimLock);
    gPrims.clear();
    gFrameOpen = YES;
}

void jfHostFillRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr)
{
    std::lock_guard<std::mutex> lock(gPrimLock);
    if (!gFrameOpen) return;
    Prim p{}; p.kind = kPrimFill; p.x0 = x0; p.y0 = y0; p.x1 = x1; p.y1 = y1; p.color = abgr;
    gPrims.push_back(std::move(p));
}

void jfHostStrokeRect(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w)
{
    std::lock_guard<std::mutex> lock(gPrimLock);
    if (!gFrameOpen) return;
    Prim p{}; p.kind = kPrimBox; p.x0 = x0; p.y0 = y0; p.x1 = x1; p.y1 = y1;
    p.color = abgr; p.width = w;
    gPrims.push_back(std::move(p));
}

void jfHostStrokeLine(CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1, uint32_t abgr, CGFloat w)
{
    std::lock_guard<std::mutex> lock(gPrimLock);
    if (!gFrameOpen) return;
    Prim p{}; p.kind = kPrimLine; p.x0 = x0; p.y0 = y0; p.x1 = x1; p.y1 = y1;
    p.color = abgr; p.width = w;
    gPrims.push_back(std::move(p));
}

void jfHostText(const char *utf8, CGFloat x, CGFloat y, CGFloat size,
                uint32_t abgr, uint32_t shadowABGR, BOOL center)
{
    if (!utf8) return;
    (void)shadowABGR;
    std::lock_guard<std::mutex> lock(gPrimLock);
    if (!gFrameOpen) return;
    Prim p{}; p.kind = kPrimText; p.x0 = x; p.y0 = y; p.size = size;
    p.color = abgr; p.center = center; p.text = utf8;
    gPrims.push_back(std::move(p));
}

void jfHostPoly(const CGPoint *pts, int n, uint32_t abgr, BOOL fill, CGFloat w)
{
    if (!pts || n <= 0) return;
    std::lock_guard<std::mutex> lock(gPrimLock);
    if (!gFrameOpen) return;
    Prim p{}; p.kind = kPrimPoly; p.color = abgr; p.width = w;
    for (int i = 0; i < n; i++) p.pts.push_back(pts[i]);
    gPrims.push_back(std::move(p));
    (void)fill;
}

void jfHostPolyline(const CGPoint *pts, int n, uint32_t abgr, CGFloat w)
{
    jfHostPoly(pts, n, abgr, NO, w);
}

void jfHostCommit(void)
{
    {
        std::lock_guard<std::mutex> lock(gPrimLock);
        gFrameOpen = NO;
        if (gPrims.empty()) return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [gCanvas setNeedsDisplay];
    });
}

void jfHostClearOnce(void)
{
    {
        std::lock_guard<std::mutex> lock(gPrimLock);
        gPrims.clear();
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        [gCanvas setNeedsDisplay];
    });
}

void jfHostSetAllHidden(BOOL hidden)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        gWin.hidden = hidden;
    });
}

void jfHostRelease(void)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        gWin.hidden = YES;
        gWin = nil;
        gCanvas = nil;
    });
    gCtxId = 0;
    gRegistered = NO;
}

} // extern "C"
