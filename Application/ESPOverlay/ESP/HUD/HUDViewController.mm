#import "HUDViewController.h"
#import <objc/runtime.h>
#import <math.h>
#import "FBSOrientationObserver.h"
#import "FBSOrientationUpdate.h"
#import "DrawGameView.h"
#import "HideView.h"
#import "../ESPFeatureSettings.h"
#include "../Kernel/DSMemory.h"

extern "C" int GSMainScreenOrientation(void);

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#ifndef M_PI_2
#define M_PI_2 1.57079632679489661923
#endif

static inline BOOL HUDIsValidInterfaceOrientation(UIInterfaceOrientation orientation) {
    switch (orientation) {
        case UIInterfaceOrientationPortrait:
        case UIInterfaceOrientationPortraitUpsideDown:
        case UIInterfaceOrientationLandscapeLeft:
        case UIInterfaceOrientationLandscapeRight:
            return YES;
        default:
            return NO;
    }
}

static inline UIInterfaceOrientation HUDGraphicsServicesOrientation(void) {
    const UIInterfaceOrientation orientation =
        (UIInterfaceOrientation)GSMainScreenOrientation();
    return HUDIsValidInterfaceOrientation(orientation)
        ? orientation
        : UIInterfaceOrientationUnknown;
}

static inline UIInterfaceOrientation HUDInterfaceOrientationFromDevice(
    UIDeviceOrientation orientation) {
    switch (orientation) {
        case UIDeviceOrientationPortrait:
            return UIInterfaceOrientationPortrait;
        case UIDeviceOrientationPortraitUpsideDown:
            return UIInterfaceOrientationPortraitUpsideDown;
        case UIDeviceOrientationLandscapeLeft:
            return UIInterfaceOrientationLandscapeRight;
        case UIDeviceOrientationLandscapeRight:
            return UIInterfaceOrientationLandscapeLeft;
        default:
            return UIInterfaceOrientationUnknown;
    }
}

@interface HUDViewController ()
- (UIInterfaceOrientation)resolvedOrientationWithFBS:(UIInterfaceOrientation)fbsOrientation
                                              device:(UIInterfaceOrientation)deviceOrientation;
@end

@interface HUDViewController (Rotation)
- (void)updateOrientation:(UIInterfaceOrientation)orientation
      animateWithDuration:(NSTimeInterval)duration;
- (void)deviceOrientationDidChange:(NSNotification *)notification;
- (void)pollOrientation:(NSTimer *)timer;
@end

@implementation HUDViewController {
    DrawGameView *_drawGameViewController;
    FBSOrientationObserver *_orientationObserver;
    NSTimer *_orientationPollTimer;
    UIInterfaceOrientation _currentOrientation;
    UIInterfaceOrientation _lastFBSOrientation;
    UIInterfaceOrientation _lastDeviceOrientation;
    NSTimeInterval _lastFBSOrientationChangeTime;
    NSTimeInterval _lastDeviceOrientationChangeTime;
    BOOL _deviceOrientationNotificationsActive;
}

- (void)loadView {
    DSDiagnosticsLog("HUDVC", "loadView.enter");
    CGRect fixedBounds = UIScreen.mainScreen.fixedCoordinateSpace.bounds;
    fixedBounds.origin = CGPointZero;
    HideView *protectedView = [[HideView alloc] initWithFrame:fixedBounds];
    protectedView.captureProtected = ESPGetScreenCaptureProtectionEnabled();
    self.view = protectedView;
    DSDiagnosticsLog("HUDVC", "loadView.exit view=%p bounds=%.1fx%.1f",
                     protectedView, fixedBounds.size.width, fixedBounds.size.height);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    DSDiagnosticsLog("HUDVC", "viewDidLoad.enter view=%p", self.view);

    CGRect fixedBounds = UIScreen.mainScreen.fixedCoordinateSpace.bounds;
    fixedBounds.origin = CGPointZero;
    self.view.transform = CGAffineTransformIdentity;
    self.view.frame = fixedBounds;
    self.view.bounds = fixedBounds;
    self.view.backgroundColor = UIColor.clearColor;
    self.view.opaque = NO;
    self.view.userInteractionEnabled = NO;

    DSDiagnosticsLog("HUDVC", "draw-controller.share.before");
    _drawGameViewController = [DrawGameView shareInstance];
    DSDiagnosticsLog("HUDVC", "draw-controller.share.after controller=%p",
                     _drawGameViewController);

    DSDiagnosticsLog("HUDVC", "draw-controller.attach.before");
    [self addChildViewController:_drawGameViewController];
    _drawGameViewController.view.frame = fixedBounds;
    _drawGameViewController.view.autoresizingMask = UIViewAutoresizingNone;
    _drawGameViewController.view.userInteractionEnabled = NO;
    [self.view addSubview:_drawGameViewController.view];
    [_drawGameViewController didMoveToParentViewController:self];
    DSDiagnosticsLog("HUDVC", "draw-controller.attach.after child_view=%p window=%p",
                     _drawGameViewController.view,
                     _drawGameViewController.view.window);

    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(featureSettingsDidChange:)
               name:ESPFeatureSettingsDidChangeNotification
             object:nil];

    DSDiagnosticsLog("HUDVC", "orientation.setup.before");
    [self _setupOrientationObserver];
    DSDiagnosticsLog("HUDVC", "orientation.setup.after");
    DSDiagnosticsLog("HUDVC", "viewDidLoad.exit");
}

- (void)featureSettingsDidChange:(NSNotification *)notification {
    (void)notification;
    HideView *protectedView = [self.view isKindOfClass:HideView.class]
        ? (HideView *)self.view
        : nil;
    protectedView.captureProtected = ESPGetScreenCaptureProtectionEnabled();
}

- (void)_setupOrientationObserver {
    DSDiagnosticsLog("HUDVC", "orientation.enter");
    _currentOrientation = UIInterfaceOrientationUnknown;
    _lastFBSOrientation = UIInterfaceOrientationUnknown;
    _lastDeviceOrientation = UIInterfaceOrientationUnknown;
    _lastFBSOrientationChangeTime = 0.0;
    _lastDeviceOrientationChangeTime = 0.0;
    UIDevice *device = UIDevice.currentDevice;
    DSDiagnosticsLog("HUDVC", "orientation.device-notify.before device=%p", device);
    [device beginGeneratingDeviceOrientationNotifications];
    DSDiagnosticsLog("HUDVC", "orientation.device-notify.after orientation=%ld",
                     (long)device.orientation);
    _deviceOrientationNotificationsActive = YES;
    [[NSNotificationCenter defaultCenter]
        addObserver:self
           selector:@selector(deviceOrientationDidChange:)
               name:UIDeviceOrientationDidChangeNotification
             object:device];

    Class observerClass = objc_getClass("FBSOrientationObserver");
    DSDiagnosticsLog("HUDVC", "orientation.fbs.alloc.before class=%p", observerClass);
    _orientationObserver = [[observerClass alloc] init];
    DSDiagnosticsLog("HUDVC", "orientation.fbs.alloc.after observer=%p",
                     _orientationObserver);
    __weak typeof(self) weakSelf = self;
    DSDiagnosticsLog("HUDVC", "orientation.fbs.handler.before");
    [_orientationObserver setHandler:^(FBSOrientationUpdate *update) {
        const UIInterfaceOrientation fbsOrientation =
            (UIInterfaceOrientation)update.orientation;
        if (!HUDIsValidInterfaceOrientation(fbsOrientation)) {
            return;
        }
        const NSTimeInterval duration = update.duration;
        dispatch_async(dispatch_get_main_queue(), ^{
            HUDViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            const UIInterfaceOrientation physicalOrientation =
                HUDInterfaceOrientationFromDevice(UIDevice.currentDevice.orientation);
            UIInterfaceOrientation resolvedOrientation =
                [strongSelf resolvedOrientationWithFBS:fbsOrientation
                                                device:physicalOrientation];
            if (!HUDIsValidInterfaceOrientation(resolvedOrientation)) {
                resolvedOrientation = HUDGraphicsServicesOrientation();
            }
            [strongSelf updateOrientation:resolvedOrientation
                      animateWithDuration:duration];
        });
    }];
    DSDiagnosticsLog("HUDVC", "orientation.fbs.handler.after");

    DSDiagnosticsLog("HUDVC", "orientation.fbs.active.before");
    const UIInterfaceOrientation activeFBSOrientation =
        (UIInterfaceOrientation)[_orientationObserver activeInterfaceOrientation];
    DSDiagnosticsLog("HUDVC", "orientation.fbs.active.after value=%ld",
                     (long)activeFBSOrientation);
    const UIInterfaceOrientation physicalOrientation =
        HUDInterfaceOrientationFromDevice(device.orientation);
    const UIInterfaceOrientation systemOrientation =
        HUDGraphicsServicesOrientation();
    UIInterfaceOrientation initialOrientation =
        [self resolvedOrientationWithFBS:activeFBSOrientation
                                  device:physicalOrientation];
    if (!HUDIsValidInterfaceOrientation(initialOrientation)) {
        initialOrientation = systemOrientation;
    }
    if (HUDIsValidInterfaceOrientation(initialOrientation)) {
        [self updateOrientation:initialOrientation animateWithDuration:0.0];
    }

    _orientationPollTimer = [NSTimer timerWithTimeInterval:0.08
                                                   repeats:YES
                                                     block:^(NSTimer *timer) {
        [weakSelf pollOrientation:timer];
    }];
    [NSRunLoop.mainRunLoop addTimer:_orientationPollTimer
                            forMode:NSRunLoopCommonModes];
    DSDiagnosticsLog("HUDVC", "orientation.exit initial=%ld timer=%p",
                     (long)initialOrientation, _orientationPollTimer);
}

- (void)synchronizeOrientationAfterPresentation {
    [self pollOrientation:nil];
}

- (UIInterfaceOrientation)resolvedOrientationWithFBS:(UIInterfaceOrientation)fbsOrientation
                                              device:(UIInterfaceOrientation)deviceOrientation {
    const NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    const BOOL fbsValid = HUDIsValidInterfaceOrientation(fbsOrientation);
    const BOOL deviceValid = HUDIsValidInterfaceOrientation(deviceOrientation);

    if (fbsValid && fbsOrientation != _lastFBSOrientation) {
        _lastFBSOrientation = fbsOrientation;
        _lastFBSOrientationChangeTime = now;
    }
    if (deviceValid && deviceOrientation != _lastDeviceOrientation) {
        _lastDeviceOrientation = deviceOrientation;
        _lastDeviceOrientationChangeTime = now;
    }

    if (fbsValid && deviceValid) {
        if (fbsOrientation == deviceOrientation) return fbsOrientation;
        return _lastDeviceOrientationChangeTime > _lastFBSOrientationChangeTime
            ? deviceOrientation
            : fbsOrientation;
    }
    if (fbsValid) return fbsOrientation;
    if (deviceValid) return deviceOrientation;
    return UIInterfaceOrientationUnknown;
}

- (void)dealloc {
    [_orientationPollTimer invalidate];
    _orientationPollTimer = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIDeviceOrientationDidChangeNotification
                                                  object:UIDevice.currentDevice];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:ESPFeatureSettingsDidChangeNotification
                                                  object:nil];
    if (_deviceOrientationNotificationsActive) {
        [UIDevice.currentDevice endGeneratingDeviceOrientationNotifications];
        _deviceOrientationNotificationsActive = NO;
    }
    [_orientationObserver invalidate];
    _orientationObserver = nil;
}

@end

@implementation HUDViewController (Rotation)

static inline CGFloat HUDOrientationAngle(UIInterfaceOrientation orientation) {
    switch (orientation) {
        case UIInterfaceOrientationPortraitUpsideDown: return M_PI;
        case UIInterfaceOrientationLandscapeLeft: return -M_PI_2;
        case UIInterfaceOrientationLandscapeRight: return M_PI_2;
        default: return 0;
    }
}

static inline CGRect HUDOrientationBounds(UIInterfaceOrientation orientation,
                                          CGRect bounds) {
    switch (orientation) {
        case UIInterfaceOrientationLandscapeLeft:
        case UIInterfaceOrientationLandscapeRight:
            return CGRectMake(0, 0, bounds.size.height, bounds.size.width);
        default:
            return bounds;
    }
}

static inline CGRect HUDFixedScreenBounds(void) {
    CGRect bounds = UIScreen.mainScreen.fixedCoordinateSpace.bounds;
    bounds.origin = CGPointZero;
    return bounds;
}

- (void)deviceOrientationDidChange:(NSNotification *)notification {
    UIDevice *device = [notification.object isKindOfClass:UIDevice.class]
        ? (UIDevice *)notification.object
        : UIDevice.currentDevice;
    const UIInterfaceOrientation orientation =
        HUDInterfaceOrientationFromDevice(device.orientation);
    const UIInterfaceOrientation fbsOrientation =
        (UIInterfaceOrientation)[_orientationObserver activeInterfaceOrientation];
    UIInterfaceOrientation resolvedOrientation =
        [self resolvedOrientationWithFBS:fbsOrientation device:orientation];
    if (!HUDIsValidInterfaceOrientation(resolvedOrientation)) {
        resolvedOrientation = HUDGraphicsServicesOrientation();
    }
    if (!HUDIsValidInterfaceOrientation(resolvedOrientation)) return;
    [self updateOrientation:resolvedOrientation animateWithDuration:0.12];
}

- (void)pollOrientation:(NSTimer *)timer {
    const UIInterfaceOrientation fbsOrientation =
        (UIInterfaceOrientation)[_orientationObserver activeInterfaceOrientation];
    const UIInterfaceOrientation deviceOrientation =
        HUDInterfaceOrientationFromDevice(UIDevice.currentDevice.orientation);
    const UIInterfaceOrientation systemOrientation =
        HUDGraphicsServicesOrientation();
    UIInterfaceOrientation resolvedOrientation =
        [self resolvedOrientationWithFBS:fbsOrientation device:deviceOrientation];
    if (!HUDIsValidInterfaceOrientation(resolvedOrientation)) {
        resolvedOrientation = systemOrientation;
    }
    if (!HUDIsValidInterfaceOrientation(resolvedOrientation)) return;
    [self updateOrientation:resolvedOrientation animateWithDuration:0.0];
}

- (void)updateOrientation:(UIInterfaceOrientation)orientation
      animateWithDuration:(NSTimeInterval)duration {
    if (!HUDIsValidInterfaceOrientation(orientation)) return;
    static UIInterfaceOrientation sLastLoggedOrientation = UIInterfaceOrientationUnknown;
    if (orientation != sLastLoggedOrientation) {
        
        sLastLoggedOrientation = orientation;
    }

    const CGRect fixedScreenBounds = HUDFixedScreenBounds();
    const CGRect targetBounds = HUDOrientationBounds(orientation, fixedScreenBounds);
    const CGAffineTransform targetTransform =
        CGAffineTransformMakeRotation(HUDOrientationAngle(orientation));
    const CGPoint targetCenter = CGPointMake(CGRectGetMidX(fixedScreenBounds),
                                             CGRectGetMidY(fixedScreenBounds));
    const BOOL orientationChanged = orientation != _currentOrientation;
    const BOOL geometryMatches =
        CGRectEqualToRect(self.view.bounds, fixedScreenBounds) &&
        CGAffineTransformIsIdentity(self.view.transform) &&
        CGSizeEqualToSize(_drawGameViewController.view.bounds.size,
                          targetBounds.size) &&
        CGPointEqualToPoint(_drawGameViewController.view.center, targetCenter) &&
        CGAffineTransformEqualToTransform(_drawGameViewController.view.transform,
                                          targetTransform);

    ESPSetInterfaceOrientation((int)orientation);
    if (!orientationChanged && geometryMatches) return;

    const UIInterfaceOrientation previousOrientation = _currentOrientation;
    _currentOrientation = orientation;
    HUDImGuiResetTouch();

    self.view.transform = CGAffineTransformIdentity;
    self.view.bounds = fixedScreenBounds;
    self.view.frame = fixedScreenBounds;

    _drawGameViewController.view.bounds = targetBounds;
    _drawGameViewController.view.center = targetCenter;

    const BOOL landscapeFlip =
        UIInterfaceOrientationIsLandscape(previousOrientation) &&
        UIInterfaceOrientationIsLandscape(orientation) &&
        previousOrientation != orientation;
    const NSTimeInterval effectiveDuration = landscapeFlip ? 0.0 : duration;
    if (effectiveDuration <= 0.0) {
        _drawGameViewController.view.transform = targetTransform;
    } else {
        [UIView animateWithDuration:effectiveDuration
                              delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState |
                                    UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            self->_drawGameViewController.view.transform = targetTransform;
        }
                         completion:nil];
    }
}

@end
