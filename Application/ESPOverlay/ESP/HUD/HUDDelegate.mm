#import "../Kernel/DSMemory.h"
//
//  HUDDelegate.mm
//  Single-window HUD restored to original heartbeat touch model.
//

#import "HUDDelegate.h"
#import <objc/runtime.h>
#import <notify.h>
#import "HUDViewController.h"
#import "HUDWindow.h"
#import "SBSAccessibilityWindowHostingController.h"
#import "UIWindow+Private.h"
#import "../ESPFeatureSettings.h"
#include "../Kernel/DSMemory.h"
#include "Protection/ProtectedStrings.h"

#define HUD_SHOW_NOTIFY SJZ_CSTR("com.df.runtime.surface.show")
#define HUD_HIDE_NOTIFY SJZ_CSTR("com.df.runtime.surface.hide")
#define HUD_VISIBLE_STATE_NOTIFY SJZ_CSTR("com.df.runtime.surface.visible-state")
#define HUD_RUNTIME_READY_NOTIFY SJZ_CSTR("com.df.runtime.node.ready")
#define HUD_RENDER_READY_NOTIFY SJZ_CSTR("com.df.runtime.node.render-ready")

static void HUDSetState(const char *name, uint64_t state) {
    int token = 0;
    const int registerStatus = notify_register_check(name, &token);
    if (registerStatus != NOTIFY_STATUS_OK) {
        DSDiagnosticsLog("HUD", "notify.state.register-failed name=%s status=%d",
                         name, registerStatus);
        return;
    }
    const int setStatus = notify_set_state(token, state);
    const int postStatus = notify_post(name);
    notify_cancel(token);
    if (setStatus != NOTIFY_STATUS_OK || postStatus != NOTIFY_STATUS_OK) {
        DSDiagnosticsLog("HUD",
                         "notify.state.publish-failed name=%s value=%llu set=%d post=%d",
                         name, (unsigned long long)state, setStatus, postStatus);
    }
}

@implementation HUDMainApplicationDelegate {
    HUDViewController                       *_rootViewController;
    SBSAccessibilityWindowHostingController *_windowHostingController;
    HUDImguiWindow                          *_hudWindow;
    int                                      _showToken;
    int                                      _hideToken;
    int                                      _visibleStateToken;
    BOOL                                     _hudDisplayed;
    BOOL                                     _showScheduled;
    UIWindow                                *_drawingWindow;
}

- (HUDImguiWindow *)ImGuiwindow {
    return _hudWindow;
}

- (void)setImGuiwindow:(HUDImguiWindow *)window {
    _hudWindow = window;
}

- (UIWindow *)drawingWindow {
    return _drawingWindow;
}

- (void)setDrawingWindow:(UIWindow *)window {
    _drawingWindow = window;
}

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary<UIApplicationLaunchOptionsKey, id> *)launchOptions
{
    DSDiagnosticsLog("HUD", "delegate.didFinish.enter app=%p options=%p",
                     application, launchOptions);

    _showToken = -1;
    _hideToken = -1;
    _visibleStateToken = -1;

    const CGRect screenBounds = UIScreen.mainScreen.bounds;
    DSDiagnosticsLog("HUD", "window.alloc.before bounds=%.1fx%.1f",
                     screenBounds.size.width, screenBounds.size.height);
    _hudWindow = [[HUDImguiWindow alloc] initWithFrame:screenBounds];
    self.drawingWindow = _hudWindow;
    DSDiagnosticsLog("HUD", "window.alloc.after window=%p", _hudWindow);
    _hudWindow.userInteractionEnabled = YES;

    DSDiagnosticsLog("HUD", "root-controller.alloc.before");
    _rootViewController = [[HUDViewController alloc] init];
    DSDiagnosticsLog("HUD", "root-controller.alloc.after controller=%p",
                     _rootViewController);
    DSDiagnosticsLog("HUD", "window.setRoot.before");
    [_hudWindow setRootViewController:_rootViewController];
    DSDiagnosticsLog("HUD", "window.setRoot.after");
    [_hudWindow setWindowLevel:UIWindowLevelStatusBar - 20.0];
    [_hudWindow setHidden:YES];
    _hudDisplayed = NO;
    ESPSetHUDVisible(false);
    const int visibleStatus =
        notify_register_check(HUD_VISIBLE_STATE_NOTIFY, &_visibleStateToken);
    if (visibleStatus == NOTIFY_STATUS_OK) {
        notify_set_state(_visibleStateToken, 0);
    }
    DSDiagnosticsLog("HUD", "notify.visible.register status=%d token=%d",
                     visibleStatus, _visibleStateToken);

    const int showStatus = notify_register_dispatch(
        HUD_SHOW_NOTIFY,
        &_showToken,
        dispatch_get_main_queue(),
        ^(int token) {
            DSDiagnosticsLog("HUD", "notify.show.received token=%d", token);
            [self showHUDWindow];
        }
    );
    const int hideStatus = notify_register_dispatch(
        HUD_HIDE_NOTIFY,
        &_hideToken,
        dispatch_get_main_queue(),
        ^(int token) {
            DSDiagnosticsLog("HUD", "notify.hide.received token=%d", token);
            [self hideHUDWindow];
        }
    );
    DSDiagnosticsLog("HUD",
                     "notify.register show_status=%d show_token=%d hide_status=%d hide_token=%d",
                     showStatus, _showToken, hideStatus, _hideToken);
    [self setupNotifications];

    dispatch_async(dispatch_get_main_queue(), ^{
        DSDiagnosticsLog("HUD", "initial-show.dispatch-fired");
        [self showHUDWindow];
    });

    
    
    DSDiagnosticsLog("HUD", "delegate.didFinish.return-YES");
    return YES;
}

- (void)setupNotifications {
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(toggleDrawingWindow:)
               name:@"ToggleDrawingWindow"
             object:nil];
}

- (void)toggleDrawingWindow:(NSNotification *)notification {
    (void)notification;
    if (_hudDisplayed) {
        [self hideHUDWindow];
    } else {
        [self showHUDWindow];
    }
}

- (void)handleVisibilityToggleNotification {
    [self toggleDrawingWindow:nil];
}

- (void)scheduleHUDWindowShowWithReason:(const char *)reason delay:(NSTimeInterval)delay {
    if (_hudDisplayed || _showScheduled) {
        
        return;
    }
    _showScheduled = YES;
    
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(delay * (NSTimeInterval)NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        self->_showScheduled = NO;
        [self showHUDWindow];
    });
}

- (SBSAccessibilityWindowHostingController *)registerWindowWithSpringBoard:(UIWindow *)window {
    DSDiagnosticsLog("HUD", "springboard.class.lookup.before window=%p", window);
    Class hostingClass = objc_getClass("SBSAccessibilityWindowHostingController");
    if (!hostingClass) {
        DSDiagnosticsLog("HUD", "springboard.class.lookup.failed");
        return nil;
    }
    DSDiagnosticsLog("HUD", "springboard.host.alloc.before class=%s",
                     class_getName(hostingClass));
    SBSAccessibilityWindowHostingController *hostingController = [[hostingClass alloc] init];
    DSDiagnosticsLog("HUD", "springboard.host.alloc.after controller=%p",
                     hostingController);
    SEL registerSelector = NSSelectorFromString(@"registerWindowWithContextID:atLevel:");
    if (!hostingController || ![hostingController respondsToSelector:registerSelector]) {
        DSDiagnosticsLog("HUD",
                         "springboard.selector.unavailable controller=%p selector=%s",
                         hostingController, sel_getName(registerSelector));
        return nil;
    }
    DSDiagnosticsLog("HUD", "springboard.context.before");
    unsigned int contextId = [window _contextId];
    DSDiagnosticsLog("HUD", "springboard.context.after context=%u", contextId);
    if (contextId == 0) {
        DSDiagnosticsLog("HUD", "springboard.context.invalid");
        return nil;
    }
    double windowLevel = [window windowLevel];

    

    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:"v@:Id"];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    [inv setTarget:hostingController];
    [inv setSelector:registerSelector];
    [inv setArgument:&contextId atIndex:2];
    [inv setArgument:&windowLevel atIndex:3];
    DSDiagnosticsLog("HUD",
                     "springboard.invoke.before context=%u level=%.1f selector=%s",
                     contextId, windowLevel, sel_getName(registerSelector));
    [inv invoke];
    DSDiagnosticsLog("HUD", "springboard.invoke.after context=%u", contextId);

    return hostingController;
}

- (void)showHUDWindow {
    if (!DSMemoryIsReady()) {
        [self hideHUDWindow];
        return;
    }
    if (_hudDisplayed) {
        DSDiagnosticsLog("HUD", "show.skip already-displayed=1");
        return;
    }

    DSDiagnosticsLog("HUD", "show.begin window=%p root=%p", _hudWindow,
                     _rootViewController);
    _hudDisplayed = YES;
    ESPSetHUDVisible(true);
    HUDSetState(HUD_RUNTIME_READY_NOTIFY, 0);
    HUDSetState(HUD_RENDER_READY_NOTIFY, 0);

    const CGRect currentBounds = UIScreen.mainScreen.bounds;
    DSDiagnosticsLog("HUD", "show.setFrame.before bounds=%.1fx%.1f",
                     currentBounds.size.width, currentBounds.size.height);
    [_hudWindow setFrame:currentBounds];
    DSDiagnosticsLog("HUD", "show.setFrame.after");

    // Match DS: the hosted ImGui window sits just below the status bar level.
    [_hudWindow setWindowLevel:UIWindowLevelStatusBar - 20.0];
    DSDiagnosticsLog("HUD", "show.setHidden-NO.before hidden=%d",
                     _hudWindow.hidden);
    [_hudWindow setHidden:NO];
    DSDiagnosticsLog("HUD", "show.setHidden-NO.after hidden=%d window=%p",
                     _hudWindow.hidden, _hudWindow.windowScene);
    DSDiagnosticsLog("HUD", "show.makeKeyAndVisible.before");
    [_hudWindow makeKeyAndVisible];
    DSDiagnosticsLog("HUD", "show.makeKeyAndVisible.after hidden=%d key=%d",
                     _hudWindow.hidden, _hudWindow.isKeyWindow);

    // Always register accessibility host so the overlay is visible over
    // SpringBoard/other apps.
    if (!_windowHostingController) {
        DSDiagnosticsLog("HUD", "show.registerSpringBoard.before");
        _windowHostingController =
            [self registerWindowWithSpringBoard:_hudWindow];
        DSDiagnosticsLog("HUD", "show.registerSpringBoard.after controller=%p",
                         _windowHostingController);
    }
    if (!_windowHostingController) {
        DSDiagnosticsLog("HUD", "show.registerSpringBoard.failed");
        [_hudWindow setHidden:YES];
        _hudDisplayed = NO;
        ESPSetHUDVisible(false);
        HUDSetState(HUD_VISIBLE_STATE_NOTIFY, 0);
        return;
    }
    if ([_rootViewController respondsToSelector:NSSelectorFromString(@"synchronizeOrientationAfterPresentation")]) {
        DSDiagnosticsLog("HUD", "show.syncOrientation.before");
        [_rootViewController performSelector:NSSelectorFromString(@"synchronizeOrientationAfterPresentation")];
        DSDiagnosticsLog("HUD", "show.syncOrientation.after");
    }
    HUDSetState(HUD_VISIBLE_STATE_NOTIFY, 1);
    DSDiagnosticsLog("HUD", "show.done hidden=%d key=%d visible_state=1",
                     _hudWindow.hidden, _hudWindow.isKeyWindow);
}

- (void)hideHUDWindow {
    DSDiagnosticsLog("HUD", "hide.begin window=%p", _hudWindow);
    _hudDisplayed = NO;
    ESPSetHUDVisible(false);
    HUDSetState(HUD_VISIBLE_STATE_NOTIFY, 0);
    HUDSetState(HUD_RENDER_READY_NOTIFY, 0);
    HUDSetState(HUD_RUNTIME_READY_NOTIFY, 0);
    [_hudWindow setHidden:YES];
    DSDiagnosticsLog("HUD", "hide.done hidden=%d", _hudWindow.hidden);
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    if (_showToken >= 0) {
        notify_cancel(_showToken);
    }
    if (_hideToken >= 0) {
        notify_cancel(_hideToken);
    }
    if (_visibleStateToken >= 0) {
        notify_set_state(_visibleStateToken, 0);
        notify_cancel(_visibleStateToken);
    }
}

@end
