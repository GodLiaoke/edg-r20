#import "HUDTouchBridge.h"

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <math.h>

#import "BackboardServices.h"
#import "IOKit+SPI.h"
#import "DrawGameView.h"
#import "ESPFeatureSettings.h"
#include "HUDMenuKeys.h"
#include <mutex>

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef void (*HUDSystemEventCallback)(void *, void *, void *, IOHIDEventRef);
typedef IOHIDEventSystemClientRef (*HUDClientCreateFn)(CFAllocatorRef);
typedef IOHIDEventSystemClientRef (*HUDClientSingletonFn)(void);
typedef void (*HUDRegisterCallbackFn)(IOHIDEventSystemClientRef,
                                      HUDSystemEventCallback,
                                      void *,
                                      void *);
typedef void (*HUDScheduleFn)(IOHIDEventSystemClientRef,
                              CFRunLoopRef,
                              CFStringRef);
typedef void (*HUDUnregisterFn)(IOHIDEventSystemClientRef);
typedef void (*HUDUnscheduleFn)(IOHIDEventSystemClientRef,
                                CFRunLoopRef,
                                CFStringRef);
typedef uint32_t (*HUDGetTypeFn)(IOHIDEventRef);
typedef double (*HUDGetFloatFn)(IOHIDEventRef, uint32_t);
typedef long (*HUDGetIntegerFn)(IOHIDEventRef, uint32_t);
typedef CFArrayRef (*HUDGetChildrenFn)(IOHIDEventRef);
#define HUD_FIELD_BASE(type) ((type) << 16)
enum {
    HUD_EVENT_KEYBOARD = 3,
    HUD_FIELD_KEYBOARD_PAGE = HUD_FIELD_BASE(HUD_EVENT_KEYBOARD),
    HUD_FIELD_KEYBOARD_USAGE,
    HUD_FIELD_KEYBOARD_DOWN,
    HUD_EVENT_DIGITIZER = 11,
    HUD_FIELD_X = HUD_FIELD_BASE(HUD_EVENT_DIGITIZER),
    HUD_FIELD_Y,
    HUD_FIELD_Z,
    HUD_FIELD_BUTTON_MASK,
    HUD_FIELD_DIGITIZER_TYPE,
    HUD_FIELD_INDEX,
    HUD_FIELD_IDENTITY,
    HUD_FIELD_EVENT_MASK,
    HUD_FIELD_RANGE,
    HUD_FIELD_TOUCH,
};

static IOHIDEventSystemClientRef gClient = NULL;
static bool gClientOwned = false;
static HUDUnregisterFn gUnregister = NULL;
static HUDUnscheduleFn gUnschedule = NULL;
static hudkeys::State gMenuKeys;
static std::mutex gMenuKeysMutex;

static void *HUDIOKitHandle(void) {
    static void *handle = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",
                        RTLD_LAZY | RTLD_LOCAL);
        if (!handle) handle = RTLD_DEFAULT;
    });
    return handle;
}

typedef struct HUDContact {
    CGPoint normalized;
    NSInteger index;
    NSInteger identity;
    bool touching;
    bool cancelled;
} HUDContact;

static bool HUDReadContact(IOHIDEventRef event, CGSize bounds, HUDContact *out) {
    if (!event || !out) return false;
    static HUDGetTypeFn getType = NULL;
    static HUDGetFloatFn getFloat = NULL;
    static HUDGetIntegerFn getInteger = NULL;
    static HUDGetChildrenFn getChildren = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = HUDIOKitHandle();
        getType = (HUDGetTypeFn)dlsym(handle, "IOHIDEventGetType");
        getFloat = (HUDGetFloatFn)dlsym(handle, "IOHIDEventGetFloatValue");
        getInteger = (HUDGetIntegerFn)dlsym(handle, "IOHIDEventGetIntegerValue");
        getChildren = (HUDGetChildrenFn)dlsym(handle, "IOHIDEventGetChildren");
    });
    if (!getType || !getFloat || !getInteger) return false;

    if (getChildren) {
        CFArrayRef children = getChildren(event);
        const CFIndex count = children ? CFArrayGetCount(children) : 0;
        for (CFIndex index = 0; index < count; ++index) {
            if (HUDReadContact((IOHIDEventRef)CFArrayGetValueAtIndex(children, index),
                               bounds,
                               out)) {
                return true;
            }
        }
    }
    if (getType(event) != HUD_EVENT_DIGITIZER) return false;
    const double x = getFloat(event, HUD_FIELD_X);
    const double y = getFloat(event, HUD_FIELD_Y);
    if (!isfinite(x) || !isfinite(y)) return false;

    CGPoint normalized = CGPointZero;
    if (x >= 0.0 && x <= 1.0 && y >= 0.0 && y <= 1.0) {
        const bool corner =
            (fabs(x) <= 0.001 || fabs(x - 1.0) <= 0.001) &&
            (fabs(y) <= 0.001 || fabs(y - 1.0) <= 0.001);
        if (corner) return false;
        normalized = CGPointMake(x, y);
    } else {
        if (bounds.width <= 1.0 || bounds.height <= 1.0) return false;
        CGFloat px = (CGFloat)x;
        CGFloat py = (CGFloat)y;
        const CGFloat scale = UIScreen.mainScreen.scale;
        if (scale > 1.0 &&
            (px > bounds.width + 32.0 || py > bounds.height + 32.0)) {
            px /= scale;
            py /= scale;
        }
        if (px < -64.0 || py < -64.0 ||
            px > bounds.width + 128.0 || py > bounds.height + 128.0) {
            return false;
        }
        normalized = CGPointMake(px / bounds.width, py / bounds.height);
    }
    if (normalized.x < -0.01 || normalized.x > 1.01 ||
        normalized.y < -0.01 || normalized.y > 1.01) {
        return false;
    }

    const long mask = getInteger(event, HUD_FIELD_EVENT_MASK);
    const bool inRange = getInteger(event, HUD_FIELD_RANGE) != 0;
    const bool touching = getInteger(event, HUD_FIELD_TOUCH) != 0;
    out->normalized = CGPointMake(MIN(MAX(normalized.x, 0.0), 1.0),
                                  MIN(MAX(normalized.y, 0.0), 1.0));
    out->index = (NSInteger)getInteger(event, HUD_FIELD_INDEX);
    out->identity = (NSInteger)getInteger(event, HUD_FIELD_IDENTITY);
    out->touching = inRange && touching;
    out->cancelled = (mask & 0x80) != 0;
    return out->touching ? (out->identity > 0 || out->index > 0) : true;
}

static bool HUDRouteMenuKey(IOHIDEventRef event, unsigned depth = 0) {
    if (!event || depth > 8) return false;
    static HUDGetTypeFn getType = (HUDGetTypeFn)dlsym(HUDIOKitHandle(), "IOHIDEventGetType");
    static HUDGetIntegerFn getInteger = (HUDGetIntegerFn)dlsym(HUDIOKitHandle(), "IOHIDEventGetIntegerValue");
    static HUDGetChildrenFn getChildren = (HUDGetChildrenFn)dlsym(HUDIOKitHandle(), "IOHIDEventGetChildren");
    if (!getType || !getInteger) return false;
    if (getType(event) == HUD_EVENT_KEYBOARD) {
        std::lock_guard<std::mutex> lock(gMenuKeysMutex);
        const auto command = gMenuKeys.Update(
            (uint32_t)getInteger(event, HUD_FIELD_KEYBOARD_PAGE),
            (uint32_t)getInteger(event, HUD_FIELD_KEYBOARD_USAGE),
            getInteger(event, HUD_FIELD_KEYBOARD_DOWN) != 0);
        if (command == hudkeys::Command::Open) HUDOpenMenu();
        if (command == hudkeys::Command::Close) HUDCloseMenu();
        return true;
    }
    CFArrayRef children = getChildren ? getChildren(event) : nullptr;
    const CFIndex count = children ? CFArrayGetCount(children) : 0;
    bool found = false;
    for (CFIndex i = 0; i < count; ++i)
        found = HUDRouteMenuKey((IOHIDEventRef)CFArrayGetValueAtIndex(children, i), depth + 1) || found;
    return found;
}

static void HUDRouteEvent(IOHIDEventRef event) {
    if (!event) return;
    if (HUDRouteMenuKey(event)) return;
    HUDContact contact = {};
    if (!HUDReadContact(event, UIScreen.mainScreen.bounds.size, &contact)) return;
    const NSInteger rawID = contact.identity > 0 ? contact.identity : contact.index;
    const int pointerID = (int)MIN(MAX(rawID, 1), 98);
    HUDImGuiSubmitTouch((float)contact.normalized.x,
                        (float)contact.normalized.y,
                        contact.touching && !contact.cancelled,
                        pointerID,
                        ESPGetInterfaceOrientation());
}

static void HUDFallbackCallback(void *, void *, IOHIDServiceRef, IOHIDEventRef event) {
    HUDRouteEvent(event);
}

static void HUDSystemCallback(void *, void *, void *, IOHIDEventRef event) {
    HUDRouteEvent(event);
}

extern "C" bool HUDTouchBridgeStart(void) {
    if (gClient) return true;
    { std::lock_guard<std::mutex> lock(gMenuKeysMutex); gMenuKeys = {}; }
    void *handle = HUDIOKitHandle();
    HUDClientCreateFn createClient =
        (HUDClientCreateFn)dlsym(handle, "IOHIDEventSystemClientCreate");
    HUDClientSingletonFn sharedClient =
        (HUDClientSingletonFn)dlsym(handle, "IOHIDEventSystemClient");
    HUDRegisterCallbackFn registerCallback =
        (HUDRegisterCallbackFn)dlsym(handle,
                                     "IOHIDEventSystemClientRegisterEventCallback");
    HUDScheduleFn schedule =
        (HUDScheduleFn)dlsym(handle,
                             "IOHIDEventSystemClientScheduleWithRunLoop");
    gUnregister = (HUDUnregisterFn)dlsym(
        handle, "IOHIDEventSystemClientUnregisterEventCallback");
    gUnschedule = (HUDUnscheduleFn)dlsym(
        handle, "IOHIDEventSystemClientUnscheduleWithRunLoop");
    if (registerCallback && schedule && (createClient || sharedClient)) {
        gClient = createClient ? createClient(kCFAllocatorDefault) : sharedClient();
        gClientOwned = createClient != NULL;
        if (gClient) {
            registerCallback(gClient, HUDSystemCallback, NULL, NULL);
            schedule(gClient, CFRunLoopGetMain(), kCFRunLoopCommonModes);
            schedule(gClient, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
            return true;
        }
    }
    BKSHIDEventRegisterEventCallback(HUDFallbackCallback);
    return false;
}

extern "C" void HUDTouchBridgeStop(void) {
    HUDImGuiResetTouch();
    if (!gClient) return;
    if (gUnregister) gUnregister(gClient);
    if (gUnschedule) {
        gUnschedule(gClient, CFRunLoopGetMain(), kCFRunLoopCommonModes);
        gUnschedule(gClient, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
    }
    if (gClientOwned) CFRelease(gClient);
    gClient = NULL;
    gClientOwned = false;
}
