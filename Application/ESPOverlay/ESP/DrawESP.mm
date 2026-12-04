// -*- coding: utf-8 -*-
#include "DrawESP.h"
#include "ESPDrawList.h"
#include <cstdint>
#include <string>
#include <cmath>
#include <cstring>
#include <vector>
#include <array>
#include <unordered_map>
#include <unordered_set>
#include <algorithm>
#include <numeric>
#include <atomic>
#include <memory>
#include <mutex>
#include <limits>
#include <initializer_list>
#include <functional>
#include <thread>
#include <chrono>
#include <cctype>
#include <cfloat>
#include <cstdio>
#include <cstdarg>
#include "ESPDiagnostics.h"
#include <cstdlib>
#include <unistd.h>
#include "imgui.h"
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "../Sources/SDAuthClient.h"
#import <objc/message.h>
#import <notify.h>
#import "HUDTouchBridge.h"

using namespace std;

#include "nlohmann/json.hpp"
#import "DrawGameView.h"
#include "UtfTool.hpp"
#include "Kernel/DSMemory.h"
#include "DeltaForceOffsets.h"
#include "DeltaForceRuntime.h"
#include "DeltaForceEntities.h"
#include "DeltaForceDetails.h"
#include "DeltaForceScene.h"
#include "HUD/HUDLatestDiscovery.h"
#include "NativeAimAssist.h"
#include "AimPartSelection.h"
#include "DeltaForceItemTable.h"
#include "DeltaForceWeaponTable.h"
#include "DeltaForceContainerTable.h"
#include "ESPFeatureSettings.h"
#include "Protection/ProtectedStrings.h"


@implementation ReadGame {
    float _numberFontSize;
    float _numberPosY;
}


+ (ReadGame *)shareInstance {
    static ReadGame *model = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        model = [[self alloc] init];
    });
    return model;
}

- (instancetype)init {
    self = [super init];
    if (self) {
       
        if ([[UIDevice currentDevice] userInterfaceIdiom] == UIUserInterfaceIdiomPad) {
        
            _numberFontSize = 30.0f;
            _numberPosY = 35.0f;
        } else {
            _numberFontSize = 25.0f;
            _numberPosY = 30.0f;
        }
    }
    return self;
}


#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

using json = nlohmann::json;
#include <sstream>
#include <iomanip>


// Global variables for game data
static uintptr_t GWorld = 0 ,PlayerCameraManager = 0;
static uintptr_t GName = 0;
static uintptr_t PlayerController = 0;
static uintptr_t Character = 0;
static FVector3D CharacterPos;

static bool gLegacyMasterSwitch = true;


static float tDis = 0, tDistance = 0, markDistance,markDis;

#define EspStatsNotification SJZ_NSSTR("com.df.runtime.surface.stats")
#define HudRenderHeartbeatNotify SJZ_CSTR("com.df.runtime.surface.render")
// Sakura/Jueshe default player draw range: dword_1004C6898 = 400.0f.
// Player/Bot draw distance locked to 300m; far fake boxes are filtered by depth/ratio/health fallbacks.
static constexpr float kMaxEspDistanceMeters = 300.0f;
static constexpr float kMaxSkeletonDistanceMeters = kMaxEspDistanceMeters;
static constexpr float kCharacterHeadOffsetZ = 92.0f;
static constexpr float kCharacterFootOffsetZ = 92.0f;

static std::atomic_bool gEspMasterEnabled{true};
static std::atomic_bool gEspHUDVisible{false};
static std::atomic_int gEspInterfaceOrientation{UIInterfaceOrientationPortrait};
static std::atomic_bool gEspRayEnabled{true};
static std::atomic_bool gEspBackEnemyEnabled{true};
static std::atomic_bool gEspFilterAIEnabled{false};
static std::atomic_bool gEspBoxEnabled{true};
static std::atomic_bool gEspHealthEnabled{true};
static std::atomic_bool gEspDistanceEnabled{true};
static std::atomic_bool gEspSkeletonEnabled{true};
static std::atomic_bool gEspNameEnabled{true};
static std::atomic_bool gEspHeroInfoEnabled{true};
static std::atomic_bool gEspHeadArmorEnabled{true};
static std::atomic_bool gEspHeldWeaponEnabled{true};
static std::atomic_bool gEspStatsEnabled{true};
static std::atomic_bool gEspDeathSoundEnabled{false};
static std::atomic_bool gEspScreenCaptureProtectionEnabled{false};
static std::atomic_bool gEspAimEnabled{false};
static std::atomic_int gEspAimPart{DSAimPart::Head};
static std::atomic_bool gEspAimHumanEnabled{true};
static std::atomic_bool gEspAimAIEnabled{false};
static std::atomic_bool gEspAimADSEnabled{true};
static std::atomic_bool gEspAimHipEnabled{false};
static std::atomic_bool gEspAimCircleEnabled{true};
static std::atomic<float> gEspAimFovRange{90.0f};
static std::atomic<float> gEspAimStrength{2.0f};
static std::atomic_bool gEspLootEnabled{true};
static std::atomic_bool gEspLootValuePanelEnabled{true};
static std::atomic_bool gEspLootShowRarityEnabled{true};
static std::atomic_bool gEspContainerEnabled{true};
static std::atomic_bool gEspDeathBoxEnabled{true};
static std::atomic_uint_fast64_t gEspContainerTypeMask{
    kDeltaForceContainerAllTypesMask};
static std::atomic_int gEspLootMinValue{0};
static std::atomic_int gEspLootMinRarity{1};
// Sakura/Jueshe default loot draw range: dword_1004C689C = 100.0f.
static std::atomic_int gEspLootDistanceMeters{100};
static std::atomic<float> gEspSkeletonThickness{1.50f};
static std::atomic<float> gEspBoxThickness{1.25f};
static std::atomic<float> gEspLootTextScale{1.00f};
static std::atomic<float> gEspLootValuePanelScale{1.00f};
static std::atomic<float> gEspPlayerTextScale{1.00f};
static std::atomic<uint32_t> gEspHumanBoxColor{IM_COL32(255, 72, 96, 255)};
static std::atomic<uint32_t> gEspAIBoxColor{IM_COL32(255, 255, 255, 255)};
static std::atomic<uint32_t> gEspHumanSkeletonColor{IM_COL32(78, 202, 255, 250)};
static std::atomic<uint32_t> gEspAISkeletonColor{IM_COL32(185, 220, 242, 245)};

static void JuesheClearLootPanelSnapshot();
static void JuesheClearLootRuntimeState();

#define kESPFeatureMasterKey SJZ_NSSTR("esp.feature.master")
#define kESPFeatureRayKey SJZ_NSSTR("esp.feature.ray")
#define kESPFeatureBackEnemyKey SJZ_NSSTR("esp.feature.backEnemy")
#define kESPFeatureFilterAIKey SJZ_NSSTR("esp.feature.filterAI")
#define kESPFeatureBoxKey SJZ_NSSTR("esp.feature.box")
#define kESPFeatureHealthKey SJZ_NSSTR("esp.feature.health")
#define kESPFeatureDistanceKey SJZ_NSSTR("esp.feature.distance")
#define kESPFeatureSkeletonKey SJZ_NSSTR("esp.feature.skeleton")
#define kESPFeatureNameKey SJZ_NSSTR("esp.feature.name")
#define kESPFeatureHeroInfoKey SJZ_NSSTR("esp.feature.heroInfo")
#define kESPFeatureHeadArmorKey SJZ_NSSTR("esp.feature.headArmor")
#define kESPFeatureHeldWeaponKey SJZ_NSSTR("esp.feature.heldWeapon")
#define kESPFeatureStatsKey SJZ_NSSTR("esp.feature.stats")
#define kESPFeatureDeathSoundKey SJZ_NSSTR("esp.feature.deathSound")
#define kESPFeatureScreenCaptureProtectionKey SJZ_NSSTR("esp.feature.screenCaptureProtection")
#define kESPFeatureAimKey SJZ_NSSTR("esp.feature.aim.native")
#define kESPFeatureAimPartKey SJZ_NSSTR("esp.feature.aim.part")
#define kESPFeatureAimHumanKey SJZ_NSSTR("esp.feature.aim.human")
#define kESPFeatureAimAIKey SJZ_NSSTR("esp.feature.aim.ai")
#define kESPFeatureAimADSKey SJZ_NSSTR("esp.feature.aim.ads")
#define kESPFeatureAimHipKey SJZ_NSSTR("esp.feature.aim.hip")
#define kESPFeatureAimCircleKey SJZ_NSSTR("esp.feature.aim.circle")
#define kESPFeatureAimFovRangeKey SJZ_NSSTR("esp.feature.aim.fovRange")
#define kESPFeatureAimStrengthKey SJZ_NSSTR("esp.feature.aim.strength")
#define kESPFeatureLootKey SJZ_NSSTR("esp.feature.loot")
#define kESPFeatureLootValuePanelKey SJZ_NSSTR("esp.feature.loot.valuePanel")
#define kESPFeatureLootShowRarityKey SJZ_NSSTR("esp.feature.loot.showRarity")
#define kESPFeatureContainerKey SJZ_NSSTR("esp.feature.container")
#define kESPFeatureDeathBoxKey @"esp.feature.deathBox"
#define kESPFeatureContainerTypeMaskKey SJZ_NSSTR("esp.feature.container.typeMask")
#define kESPFeatureLootMinValueKey SJZ_NSSTR("esp.feature.loot.minValue")
#define kESPFeatureLootMinRarityKey SJZ_NSSTR("esp.feature.loot.minRarity")
#define kESPFeatureLootDistanceKey SJZ_NSSTR("esp.feature.loot.distance")
#define kESPFeatureSkeletonThicknessKey SJZ_NSSTR("esp.style.skeletonThickness")
#define kESPFeatureBoxThicknessKey SJZ_NSSTR("esp.style.boxThickness")
#define kESPFeatureLootTextScaleKey SJZ_NSSTR("esp.style.lootTextScale")
#define kESPFeatureLootValuePanelScaleKey SJZ_NSSTR("esp.style.lootValuePanelScale")
#define kESPFeaturePlayerTextScaleKey SJZ_NSSTR("esp.style.playerTextScale")
#define kESPFeatureHumanBoxColorKey SJZ_NSSTR("esp.style.humanBoxColor")
#define kESPFeatureAIBoxColorKey SJZ_NSSTR("esp.style.aiBoxColor")
#define kESPFeatureHumanSkeletonColorKey SJZ_NSSTR("esp.style.humanSkeletonColor")
#define kESPFeatureAISkeletonColorKey SJZ_NSSTR("esp.style.aiSkeletonColor")

static inline int ClampIntValue(int value, int minValue, int maxValue) {
    return std::max(minValue, std::min(value, maxValue));
}


static inline float ClampFloatValue(float value, float minValue, float maxValue) {
    if (!std::isfinite(value)) return minValue;
    return std::max(minValue, std::min(value, maxValue));
}

static inline uint32_t ClampColorValue(uint32_t value) {
    return value;
}

static inline void LoadStoredFeature(NSUserDefaults *defaults,
                                     std::atomic_bool &value,
                                     NSString *key) {
    id stored = [defaults objectForKey:key];
    if (stored) {
        value.store([stored boolValue], std::memory_order_relaxed);
    }
}

static inline void LoadStoredIntFeature(NSUserDefaults *defaults,
                                        std::atomic_int &value,
                                        NSString *key,
                                        int minValue,
                                        int maxValue) {
    id stored = [defaults objectForKey:key];
    if (stored) {
        value.store(ClampIntValue([stored intValue], minValue, maxValue),
                    std::memory_order_relaxed);
    }
}

static inline void LoadStoredFloatFeature(NSUserDefaults *defaults,
                                          std::atomic<float> &value,
                                          NSString *key,
                                          float minValue,
                                          float maxValue) {
    id stored = [defaults objectForKey:key];
    if (stored) {
        value.store(ClampFloatValue([stored floatValue], minValue, maxValue),
                    std::memory_order_relaxed);
    }
}

static inline void LoadStoredColorFeature(NSUserDefaults *defaults,
                                          std::atomic<uint32_t> &value,
                                          NSString *key) {
    id stored = [defaults objectForKey:key];
    if (stored) {
        value.store(ClampColorValue((uint32_t)[stored unsignedIntValue]),
                    std::memory_order_relaxed);
    }
}

static void EnsureFeatureSettingsLoaded(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        LoadStoredFeature(defaults, gEspMasterEnabled, kESPFeatureMasterKey);
        LoadStoredFeature(defaults, gEspRayEnabled, kESPFeatureRayKey);
        LoadStoredFeature(defaults, gEspBackEnemyEnabled, kESPFeatureBackEnemyKey);
        LoadStoredFeature(defaults, gEspFilterAIEnabled, kESPFeatureFilterAIKey);
        LoadStoredFeature(defaults, gEspBoxEnabled, kESPFeatureBoxKey);
        LoadStoredFeature(defaults, gEspHealthEnabled, kESPFeatureHealthKey);
        LoadStoredFeature(defaults, gEspDistanceEnabled, kESPFeatureDistanceKey);
        LoadStoredFeature(defaults, gEspSkeletonEnabled, kESPFeatureSkeletonKey);
        LoadStoredFeature(defaults, gEspNameEnabled, kESPFeatureNameKey);
        LoadStoredFeature(defaults, gEspHeroInfoEnabled, kESPFeatureHeroInfoKey);
        LoadStoredFeature(defaults, gEspHeadArmorEnabled, kESPFeatureHeadArmorKey);
        LoadStoredFeature(defaults, gEspHeldWeaponEnabled, kESPFeatureHeldWeaponKey);
        LoadStoredFeature(defaults, gEspStatsEnabled, kESPFeatureStatsKey);
        LoadStoredFeature(defaults, gEspDeathSoundEnabled, kESPFeatureDeathSoundKey);
        LoadStoredFeature(defaults,
                          gEspScreenCaptureProtectionEnabled,
                          kESPFeatureScreenCaptureProtectionKey);
        LoadStoredFeature(defaults, gEspAimEnabled, kESPFeatureAimKey);
        LoadStoredIntFeature(defaults,
                             gEspAimPart,
                             kESPFeatureAimPartKey,
                             DSAimPart::Head,
                             DSAimPart::Pelvis);
        LoadStoredFeature(defaults, gEspAimHumanEnabled, kESPFeatureAimHumanKey);
        LoadStoredFeature(defaults, gEspAimAIEnabled, kESPFeatureAimAIKey);
        LoadStoredFeature(defaults, gEspAimADSEnabled, kESPFeatureAimADSKey);
        LoadStoredFeature(defaults, gEspAimHipEnabled, kESPFeatureAimHipKey);
        LoadStoredFeature(defaults, gEspAimCircleEnabled, kESPFeatureAimCircleKey);
        LoadStoredFloatFeature(defaults,
                               gEspAimFovRange,
                               kESPFeatureAimFovRangeKey,
                               5.0f,
                               300.0f);
        LoadStoredFloatFeature(defaults,
                               gEspAimStrength,
                               kESPFeatureAimStrengthKey,
                               0.10f,
                               5.00f);
        LoadStoredFeature(defaults, gEspLootEnabled, kESPFeatureLootKey);
        LoadStoredFeature(defaults,
                          gEspLootValuePanelEnabled,
                          kESPFeatureLootValuePanelKey);
        LoadStoredFeature(defaults,
                          gEspLootShowRarityEnabled,
                          kESPFeatureLootShowRarityKey);
        LoadStoredFeature(defaults,
                          gEspContainerEnabled,
                          kESPFeatureContainerKey);
        if ([defaults objectForKey:kESPFeatureDeathBoxKey]) {
            LoadStoredFeature(defaults, gEspDeathBoxEnabled, kESPFeatureDeathBoxKey);
        } else {
            // Preserve the old master state, then let each group be independent.
            gEspDeathBoxEnabled.store(gEspContainerEnabled.load(std::memory_order_relaxed));
            [defaults setBool:gEspDeathBoxEnabled.load(std::memory_order_relaxed) forKey:kESPFeatureDeathBoxKey];
        }
        id storedContainerTypeMask =
            [defaults objectForKey:kESPFeatureContainerTypeMaskKey];
        if (storedContainerTypeMask) {
            const uint64_t mask =
                [storedContainerTypeMask unsignedLongLongValue] &
                kDeltaForceContainerAllTypesMask;
            gEspContainerTypeMask.store(mask, std::memory_order_relaxed);
        }
        LoadStoredIntFeature(defaults,
                             gEspLootMinValue,
                             kESPFeatureLootMinValueKey,
                             0,
                             50000000);
        LoadStoredIntFeature(defaults,
                             gEspLootMinRarity,
                             kESPFeatureLootMinRarityKey,
                             1,
                             6);
        LoadStoredIntFeature(defaults,
                             gEspLootDistanceMeters,
                             kESPFeatureLootDistanceKey,
                             20,
                             800);
        LoadStoredFloatFeature(defaults,
                               gEspSkeletonThickness,
                               kESPFeatureSkeletonThicknessKey,
                               0.5f,
                               5.0f);
        LoadStoredFloatFeature(defaults,
                               gEspBoxThickness,
                               kESPFeatureBoxThicknessKey,
                               0.5f,
                               5.0f);
        LoadStoredFloatFeature(defaults,
                               gEspLootTextScale,
                               kESPFeatureLootTextScaleKey,
                               0.65f,
                               2.0f);
        LoadStoredFloatFeature(defaults,
                               gEspLootValuePanelScale,
                               kESPFeatureLootValuePanelScaleKey,
                               0.65f,
                               2.0f);
        LoadStoredFloatFeature(defaults,
                               gEspPlayerTextScale,
                               kESPFeaturePlayerTextScaleKey,
                               0.65f,
                               2.0f);
        LoadStoredColorFeature(defaults, gEspHumanBoxColor, kESPFeatureHumanBoxColorKey);
        LoadStoredColorFeature(defaults, gEspAIBoxColor, kESPFeatureAIBoxColorKey);
        LoadStoredColorFeature(defaults,
                               gEspHumanSkeletonColor,
                               kESPFeatureHumanSkeletonColorKey);
        LoadStoredColorFeature(defaults,
                               gEspAISkeletonColor,
                               kESPFeatureAISkeletonColorKey);
    });
}

static inline bool LoadFeature(std::atomic_bool &value, __unused NSString *key) {
    EnsureFeatureSettingsLoaded();
    return value.load(std::memory_order_relaxed);
}

static inline void StoreFeature(std::atomic_bool &value, NSString *key, bool enabled) {
    EnsureFeatureSettingsLoaded();
    value.store(enabled, std::memory_order_relaxed);
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static inline int LoadIntFeature(std::atomic_int &value,
                                 __unused NSString *key,
                                 int minValue,
                                 int maxValue) {
    EnsureFeatureSettingsLoaded();
    return ClampIntValue(value.load(std::memory_order_relaxed),
                         minValue,
                         maxValue);
}

static inline void StoreIntFeature(std::atomic_int &value, NSString *key, int storedValue, int minValue, int maxValue) {
    EnsureFeatureSettingsLoaded();
    const int clamped = ClampIntValue(storedValue, minValue, maxValue);
    value.store(clamped, std::memory_order_relaxed);
    [[NSUserDefaults standardUserDefaults] setInteger:clamped forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static inline uint64_t LoadUInt64Feature(std::atomic_uint_fast64_t &value,
                                         __unused NSString *key,
                                         uint64_t allowedMask) {
    EnsureFeatureSettingsLoaded();
    return value.load(std::memory_order_relaxed) & allowedMask;
}

static inline void StoreUInt64Feature(std::atomic_uint_fast64_t &value,
                                      NSString *key,
                                      uint64_t storedValue,
                                      uint64_t allowedMask) {
    EnsureFeatureSettingsLoaded();
    const uint64_t clamped = storedValue & allowedMask;
    value.store(clamped, std::memory_order_relaxed);
    [[NSUserDefaults standardUserDefaults] setObject:@(clamped) forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static void PostFeatureSettingsChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:ESPFeatureSettingsDidChangeNotification
                                                            object:nil];
    });
}

extern "C" bool ESPGetMasterEnabled(void) { return LoadFeature(gEspMasterEnabled, kESPFeatureMasterKey) && SDAuthFeatureAllowed("feature.master"); }
extern "C" void ESPSetMasterEnabled(bool enabled) {
    StoreFeature(gEspMasterEnabled, kESPFeatureMasterKey, enabled);
    if (!enabled) JuesheClearLootRuntimeState();
    PostFeatureSettingsChanged();
}
extern "C" void ESPSetInterfaceOrientation(int orientation) {
    if (orientation == UIInterfaceOrientationPortrait ||
        orientation == UIInterfaceOrientationPortraitUpsideDown ||
        orientation == UIInterfaceOrientationLandscapeLeft ||
        orientation == UIInterfaceOrientationLandscapeRight) {
        gEspInterfaceOrientation.store(orientation, std::memory_order_release);
    }
}

static inline float LoadFloatFeature(std::atomic<float> &value,
                                     __unused NSString *key,
                                     float minValue,
                                     float maxValue) {
    EnsureFeatureSettingsLoaded();
    return ClampFloatValue(value.load(std::memory_order_relaxed), minValue, maxValue);
}

static inline void StoreFloatFeature(std::atomic<float> &value,
                                     NSString *key,
                                     float storedValue,
                                     float minValue,
                                     float maxValue) {
    EnsureFeatureSettingsLoaded();
    const float clamped = ClampFloatValue(storedValue, minValue, maxValue);
    value.store(clamped, std::memory_order_relaxed);
    [[NSUserDefaults standardUserDefaults] setDouble:clamped forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static inline uint32_t LoadColorFeature(std::atomic<uint32_t> &value,
                                        __unused NSString *key) {
    EnsureFeatureSettingsLoaded();
    return value.load(std::memory_order_relaxed);
}

static inline void StoreColorFeature(std::atomic<uint32_t> &value,
                                     NSString *key,
                                     uint32_t color) {
    EnsureFeatureSettingsLoaded();
    value.store(color, std::memory_order_relaxed);
    [[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)color forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
extern "C" int ESPGetInterfaceOrientation(void) {
    return gEspInterfaceOrientation.load(std::memory_order_acquire);
}

extern "C" bool ESPGetRayEnabled(void) { return LoadFeature(gEspRayEnabled, kESPFeatureRayKey); }
extern "C" void ESPSetRayEnabled(bool enabled) { StoreFeature(gEspRayEnabled, kESPFeatureRayKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetBackEnemyEnabled(void) { return LoadFeature(gEspBackEnemyEnabled, kESPFeatureBackEnemyKey); }
extern "C" void ESPSetBackEnemyEnabled(bool enabled) { StoreFeature(gEspBackEnemyEnabled, kESPFeatureBackEnemyKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetFilterAIEnabled(void) { return LoadFeature(gEspFilterAIEnabled, kESPFeatureFilterAIKey); }
extern "C" void ESPSetFilterAIEnabled(bool enabled) { StoreFeature(gEspFilterAIEnabled, kESPFeatureFilterAIKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetBoxEnabled(void) { return LoadFeature(gEspBoxEnabled, kESPFeatureBoxKey); }
extern "C" void ESPSetBoxEnabled(bool enabled) { StoreFeature(gEspBoxEnabled, kESPFeatureBoxKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetHealthEnabled(void) { return LoadFeature(gEspHealthEnabled, kESPFeatureHealthKey); }
extern "C" void ESPSetHealthEnabled(bool enabled) { StoreFeature(gEspHealthEnabled, kESPFeatureHealthKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetDistanceEnabled(void) { return LoadFeature(gEspDistanceEnabled, kESPFeatureDistanceKey); }
extern "C" void ESPSetDistanceEnabled(bool enabled) { StoreFeature(gEspDistanceEnabled, kESPFeatureDistanceKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetSkeletonEnabled(void) { return LoadFeature(gEspSkeletonEnabled, kESPFeatureSkeletonKey); }
extern "C" void ESPSetSkeletonEnabled(bool enabled) { StoreFeature(gEspSkeletonEnabled, kESPFeatureSkeletonKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetNameEnabled(void) { return LoadFeature(gEspNameEnabled, kESPFeatureNameKey); }
extern "C" void ESPSetNameEnabled(bool enabled) { StoreFeature(gEspNameEnabled, kESPFeatureNameKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetHeroInfoEnabled(void) { return LoadFeature(gEspHeroInfoEnabled, kESPFeatureHeroInfoKey); }
extern "C" void ESPSetHeroInfoEnabled(bool enabled) { StoreFeature(gEspHeroInfoEnabled, kESPFeatureHeroInfoKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetHeadArmorEnabled(void) { return LoadFeature(gEspHeadArmorEnabled, kESPFeatureHeadArmorKey); }
extern "C" void ESPSetHeadArmorEnabled(bool enabled) { StoreFeature(gEspHeadArmorEnabled, kESPFeatureHeadArmorKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetHeldWeaponEnabled(void) { return LoadFeature(gEspHeldWeaponEnabled, kESPFeatureHeldWeaponKey); }
extern "C" void ESPSetHeldWeaponEnabled(bool enabled) { StoreFeature(gEspHeldWeaponEnabled, kESPFeatureHeldWeaponKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetStatsEnabled(void) { return LoadFeature(gEspStatsEnabled, kESPFeatureStatsKey); }
extern "C" void ESPSetStatsEnabled(bool enabled) { StoreFeature(gEspStatsEnabled, kESPFeatureStatsKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetDeathSoundEnabled(void) { return LoadFeature(gEspDeathSoundEnabled, kESPFeatureDeathSoundKey); }
extern "C" void ESPSetDeathSoundEnabled(bool enabled) { StoreFeature(gEspDeathSoundEnabled, kESPFeatureDeathSoundKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetScreenCaptureProtectionEnabled(void) {
    return LoadFeature(gEspScreenCaptureProtectionEnabled,
                       kESPFeatureScreenCaptureProtectionKey);
}
extern "C" void ESPSetScreenCaptureProtectionEnabled(bool enabled) {
    StoreFeature(gEspScreenCaptureProtectionEnabled,
                 kESPFeatureScreenCaptureProtectionKey,
                 enabled);
    PostFeatureSettingsChanged();
}

extern "C" bool ESPGetAimEnabled(void) {
    return LoadFeature(gEspAimEnabled, kESPFeatureAimKey) && SDAuthFeatureAllowed("feature.aim");
}
extern "C" void ESPSetAimEnabled(bool enabled) {
    StoreFeature(gEspAimEnabled, kESPFeatureAimKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" int ESPGetAimPart(void) {
    return LoadIntFeature(gEspAimPart,
                          kESPFeatureAimPartKey,
                          DSAimPart::Head,
                          DSAimPart::Pelvis);
}
extern "C" void ESPSetAimPart(int part) {
    StoreIntFeature(gEspAimPart,
                    kESPFeatureAimPartKey,
                    part,
                    DSAimPart::Head,
                    DSAimPart::Pelvis);
    PostFeatureSettingsChanged();
}
extern "C" bool ESPGetAimHumanEnabled(void) {
    return LoadFeature(gEspAimHumanEnabled, kESPFeatureAimHumanKey);
}
extern "C" void ESPSetAimHumanEnabled(bool enabled) {
    StoreFeature(gEspAimHumanEnabled, kESPFeatureAimHumanKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" bool ESPGetAimAIEnabled(void) {
    return LoadFeature(gEspAimAIEnabled, kESPFeatureAimAIKey);
}
extern "C" void ESPSetAimAIEnabled(bool enabled) {
    StoreFeature(gEspAimAIEnabled, kESPFeatureAimAIKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" bool ESPGetAimADSEnabled(void) {
    return LoadFeature(gEspAimADSEnabled, kESPFeatureAimADSKey);
}
extern "C" void ESPSetAimADSEnabled(bool enabled) {
    StoreFeature(gEspAimADSEnabled, kESPFeatureAimADSKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" bool ESPGetAimHipEnabled(void) {
    return LoadFeature(gEspAimHipEnabled, kESPFeatureAimHipKey);
}
extern "C" void ESPSetAimHipEnabled(bool enabled) {
    StoreFeature(gEspAimHipEnabled, kESPFeatureAimHipKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" bool ESPGetAimCircleEnabled(void) {
    return LoadFeature(gEspAimCircleEnabled, kESPFeatureAimCircleKey);
}
extern "C" void ESPSetAimCircleEnabled(bool enabled) {
    StoreFeature(gEspAimCircleEnabled, kESPFeatureAimCircleKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" float ESPGetAimFovRange(void) {
    return LoadFloatFeature(gEspAimFovRange,
                            kESPFeatureAimFovRangeKey,
                            5.0f,
                            300.0f);
}
extern "C" void ESPSetAimFovRange(float range) {
    StoreFloatFeature(gEspAimFovRange,
                      kESPFeatureAimFovRangeKey,
                      range,
                      5.0f,
                      300.0f);
    PostFeatureSettingsChanged();
}
extern "C" float ESPGetAimStrength(void) {
    return LoadFloatFeature(gEspAimStrength,
                            kESPFeatureAimStrengthKey,
                            0.10f,
                            5.00f);
}
extern "C" void ESPSetAimStrength(float strength) {
    StoreFloatFeature(gEspAimStrength,
                      kESPFeatureAimStrengthKey,
                      strength,
                      0.10f,
                      5.00f);
    PostFeatureSettingsChanged();
}



extern "C" bool ESPGetLootEnabled(void) { return LoadFeature(gEspLootEnabled, kESPFeatureLootKey) && SDAuthFeatureAllowed("feature.loot"); }
extern "C" void ESPSetLootEnabled(bool enabled) {
    StoreFeature(gEspLootEnabled, kESPFeatureLootKey, enabled);
    if (!enabled) JuesheClearLootRuntimeState();
    PostFeatureSettingsChanged();
}

extern "C" bool ESPGetLootValuePanelEnabled(void) { return LoadFeature(gEspLootValuePanelEnabled, kESPFeatureLootValuePanelKey); }
extern "C" void ESPSetLootValuePanelEnabled(bool enabled) {
    StoreFeature(gEspLootValuePanelEnabled, kESPFeatureLootValuePanelKey, enabled);
    if (!enabled) JuesheClearLootPanelSnapshot();
    PostFeatureSettingsChanged();
}

extern "C" bool ESPGetLootShowRarityEnabled(void) { return LoadFeature(gEspLootShowRarityEnabled, kESPFeatureLootShowRarityKey); }
extern "C" void ESPSetLootShowRarityEnabled(bool enabled) { StoreFeature(gEspLootShowRarityEnabled, kESPFeatureLootShowRarityKey, enabled); PostFeatureSettingsChanged(); }

extern "C" bool ESPGetContainerEnabled(void) {
    return LoadFeature(gEspContainerEnabled, kESPFeatureContainerKey) && SDAuthFeatureAllowed("feature.container");
}
extern "C" void ESPSetContainerEnabled(bool enabled) {
    StoreFeature(gEspContainerEnabled, kESPFeatureContainerKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" bool ESPGetDeathBoxEnabled(void) {
    return LoadFeature(gEspDeathBoxEnabled, kESPFeatureDeathBoxKey);
}
extern "C" void ESPSetDeathBoxEnabled(bool enabled) {
    StoreFeature(gEspDeathBoxEnabled, kESPFeatureDeathBoxKey, enabled);
    PostFeatureSettingsChanged();
}
extern "C" uint64_t ESPGetContainerTypeMask(void) {
    return LoadUInt64Feature(gEspContainerTypeMask,
                             kESPFeatureContainerTypeMaskKey,
                             kDeltaForceContainerAllTypesMask);
}
extern "C" void ESPSetContainerTypeMask(uint64_t mask) {
    StoreUInt64Feature(gEspContainerTypeMask,
                       kESPFeatureContainerTypeMaskKey,
                       mask,
                       kDeltaForceContainerAllTypesMask);
    PostFeatureSettingsChanged();
}
extern "C" bool ESPGetContainerTypeEnabled(int type) {
    if (type < 0 || type >= static_cast<int>(DeltaForceContainerType::Count)) {
        return false;
    }
    return (ESPGetContainerTypeMask() &
            (1ULL << static_cast<uint8_t>(type))) != 0;
}
extern "C" void ESPSetContainerTypeEnabled(int type, bool enabled) {
    if (type < 0 || type >= static_cast<int>(DeltaForceContainerType::Count)) {
        return;
    }
    const uint64_t bit = 1ULL << static_cast<uint8_t>(type);
    const uint64_t oldMask = ESPGetContainerTypeMask();
    ESPSetContainerTypeMask(enabled ? (oldMask | bit) : (oldMask & ~bit));
}
extern "C" int ESPGetLootMinValue(void) { return LoadIntFeature(gEspLootMinValue, kESPFeatureLootMinValueKey, 0, 50000000); }
extern "C" void ESPSetLootMinValue(int value) { StoreIntFeature(gEspLootMinValue, kESPFeatureLootMinValueKey, value, 0, 50000000); PostFeatureSettingsChanged(); }

extern "C" int ESPGetLootMinRarity(void) { return LoadIntFeature(gEspLootMinRarity, kESPFeatureLootMinRarityKey, 1, 6); }
extern "C" void ESPSetLootMinRarity(int rarity) { StoreIntFeature(gEspLootMinRarity, kESPFeatureLootMinRarityKey, rarity, 1, 6); PostFeatureSettingsChanged(); }

extern "C" int ESPGetLootDistanceMeters(void) { return LoadIntFeature(gEspLootDistanceMeters, kESPFeatureLootDistanceKey, 20, 800); }
extern "C" void ESPSetLootDistanceMeters(int meters) { StoreIntFeature(gEspLootDistanceMeters, kESPFeatureLootDistanceKey, meters, 20, 800); PostFeatureSettingsChanged(); }

extern "C" float ESPGetSkeletonThickness(void) {
    return LoadFloatFeature(gEspSkeletonThickness, kESPFeatureSkeletonThicknessKey, 0.5f, 5.0f);
}
extern "C" void ESPSetSkeletonThickness(float thickness) {
    StoreFloatFeature(gEspSkeletonThickness,
                      kESPFeatureSkeletonThicknessKey,
                      thickness,
                      0.5f,
                      5.0f);
    PostFeatureSettingsChanged();
}

extern "C" float ESPGetBoxThickness(void) {
    return LoadFloatFeature(gEspBoxThickness, kESPFeatureBoxThicknessKey, 0.5f, 5.0f);
}
extern "C" void ESPSetBoxThickness(float thickness) {
    StoreFloatFeature(gEspBoxThickness,
                      kESPFeatureBoxThicknessKey,
                      thickness,
                      0.5f,
                      5.0f);
    PostFeatureSettingsChanged();
}

extern "C" float ESPGetLootTextScale(void) {
    return LoadFloatFeature(gEspLootTextScale, kESPFeatureLootTextScaleKey, 0.65f, 2.0f);
}
extern "C" void ESPSetLootTextScale(float scale) {
    StoreFloatFeature(gEspLootTextScale,
                      kESPFeatureLootTextScaleKey,
                      scale,
                      0.65f,
                      2.0f);
    PostFeatureSettingsChanged();
}

extern "C" float ESPGetLootValuePanelScale(void) {
    return LoadFloatFeature(gEspLootValuePanelScale,
                            kESPFeatureLootValuePanelScaleKey,
                            0.65f,
                            2.0f);
}
extern "C" void ESPSetLootValuePanelScale(float scale) {
    StoreFloatFeature(gEspLootValuePanelScale,
                      kESPFeatureLootValuePanelScaleKey,
                      scale,
                      0.65f,
                      2.0f);
    PostFeatureSettingsChanged();
}

extern "C" float ESPGetPlayerTextScale(void) {
    return LoadFloatFeature(gEspPlayerTextScale,
                            kESPFeaturePlayerTextScaleKey,
                            0.65f,
                            2.0f);
}
extern "C" void ESPSetPlayerTextScale(float scale) {
    StoreFloatFeature(gEspPlayerTextScale,
                      kESPFeaturePlayerTextScaleKey,
                      scale,
                      0.65f,
                      2.0f);
    PostFeatureSettingsChanged();
}

extern "C" uint32_t ESPGetHumanBoxColor(void) {
    return LoadColorFeature(gEspHumanBoxColor, kESPFeatureHumanBoxColorKey);
}
extern "C" void ESPSetHumanBoxColor(uint32_t color) {
    StoreColorFeature(gEspHumanBoxColor, kESPFeatureHumanBoxColorKey, color);
    PostFeatureSettingsChanged();
}

extern "C" uint32_t ESPGetAIBoxColor(void) {
    return LoadColorFeature(gEspAIBoxColor, kESPFeatureAIBoxColorKey);
}
extern "C" void ESPSetAIBoxColor(uint32_t color) {
    StoreColorFeature(gEspAIBoxColor, kESPFeatureAIBoxColorKey, color);
    PostFeatureSettingsChanged();
}

extern "C" uint32_t ESPGetHumanSkeletonColor(void) {
    return LoadColorFeature(gEspHumanSkeletonColor, kESPFeatureHumanSkeletonColorKey);
}
extern "C" void ESPSetHumanSkeletonColor(uint32_t color) {
    StoreColorFeature(gEspHumanSkeletonColor, kESPFeatureHumanSkeletonColorKey, color);
    PostFeatureSettingsChanged();
}

extern "C" uint32_t ESPGetAISkeletonColor(void) {
    return LoadColorFeature(gEspAISkeletonColor, kESPFeatureAISkeletonColorKey);
}
extern "C" void ESPSetAISkeletonColor(uint32_t color) {
    StoreColorFeature(gEspAISkeletonColor, kESPFeatureAISkeletonColorKey, color);
    PostFeatureSettingsChanged();
}

static void PublishEspStats(int humanCount, int aiCount, int blindCount, float nearestDistance) {
    const int nearestMeters = (nearestDistance < FLT_MAX) ? (int)std::round(nearestDistance) : -1;
    const BOOL valid = (humanCount > 0 || aiCount > 0 || nearestMeters >= 0);

    static NSTimeInterval sLastPostTime = 0;
    static int sLastHuman = -1;
    static int sLastAI = -1;
    static int sLastBlind = -1;
    static int sLastNearest = -2;

    const NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    const BOOL unchanged = (sLastHuman == humanCount &&
                            sLastAI == aiCount &&
                            sLastBlind == blindCount &&
                            sLastNearest == nearestMeters);
    if (unchanged && now - sLastPostTime < 0.20) {
        return;
    }

    sLastPostTime = now;
    sLastHuman = humanCount;
    sLastAI = aiCount;
    sLastBlind = blindCount;
    sLastNearest = nearestMeters;

    notify_post(HudRenderHeartbeatNotify);
    NSDictionary *userInfo = @{
        @"human": @(humanCount),
        @"ai": @(aiCount),
        @"blind": @(blindCount),
        @"nearest": @(nearestMeters),
        @"valid": @(valid)
    };

    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:EspStatsNotification
                                                            object:nil
                                                          userInfo:userInfo];
    });
}

struct BoneSegment {
    uint16_t child;
    uint16_t parent;
};

struct TransformBlock {
    FVector4D rot;       // 0x00 FQuat
    float transX;        // 0x10 FVector.X
    float transY;        // 0x14 FVector.Y
    float transZ;        // 0x18 FVector.Z
    float scaleX;        // 0x1C FVector.X
    float scaleY;        // 0x20 FVector.Y
    float scaleZ;        // 0x24 FVector.Z
    uint8_t pad[0x8];    // 0x28..0x2F
};
static_assert(sizeof(TransformBlock) == DFMOffsets::FTransform::Size_C, "FTransform layout must match dump");
static_assert(offsetof(FMinimalViewInfo, Location) == DFMOffsets::FMinimalViewInfo::Location_C);
static_assert(offsetof(FMinimalViewInfo, LocationEncHandler) == DFMOffsets::FEncVector::EncHandler_C);
static_assert(offsetof(FMinimalViewInfo, Rotation) == DFMOffsets::FMinimalViewInfo::Rotation_C);
static_assert(offsetof(FMinimalViewInfo, FOV) == DFMOffsets::FMinimalViewInfo::FOV_C);
struct DetailFrameStats {
    int names=0, heroes=0, weapons=0, armor=0, equipmentRows=0, armorRows=0;
    int skeletons=0, poses=0, segments=0, nativeWorld=0;
    int poseSources[5]{};
    int containerPositionFailed=0, containerRangeFailed=0, containerProjectionFailed=0, containersDrawn=0;
    uint64_t lastWeaponID=0;
    dfmdetails::HeroTrace lastHero;
    int heroSources[4]{};
};
static thread_local DetailFrameStats gDetailStats;
static bool ReadComponentTransform(uint64_t component, TransformBlock &out) {
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    dfmreader::Transform value{};
    bool native=false;
    if(!dfmdetails::ComponentWorld(read,component,value,&native))return false;
    if(native)++gDetailStats.nativeWorld;
    out={};out.rot.X=value.q.x;out.rot.Y=value.q.y;out.rot.Z=value.q.z;out.rot.W=value.q.w;
    out.transX=value.t.x;out.transY=value.t.y;out.transZ=value.t.z;
    out.scaleX=value.s.x;out.scaleY=value.s.y;out.scaleZ=value.s.z;return true;
}



static inline FVector4D TransformTranslation(const TransformBlock &t) {
    FVector4D v;
    v.X = t.transX;
    v.Y = t.transY;
    v.Z = t.transZ;
    v.W = 0.0f;
    return v;
}

static inline FVector4D TransformScale(const TransformBlock &t) {
    FVector4D v;
    v.X = std::isfinite(t.scaleX) && std::fabs(t.scaleX) > 0.0001f ? t.scaleX : 1.0f;
    v.Y = std::isfinite(t.scaleY) && std::fabs(t.scaleY) > 0.0001f ? t.scaleY : 1.0f;
    v.Z = std::isfinite(t.scaleZ) && std::fabs(t.scaleZ) > 0.0001f ? t.scaleZ : 1.0f;
    v.W = 0.0f;
    return v;
}

static inline TransformBlock MirrorTransformY(TransformBlock t) {
    // 鍙慨姝ｉ楠肩偣浣嶇殑鏈湴渚у悜 Y 杞淬€傜粯鍒跺彧鐢ㄩ楠间綅缃紝涓嶉渶瑕佹敼鍥涘厓鏁帮紱
    // 鏀规棆杞細鍦ㄧ埗瀛愰楠煎悎鎴愭椂鎶婃帰澶?鎽嗚噦鍔ㄤ綔鍐嶆缈昏浆锛屽鑷村乏鎺㈠ご鏄剧ず鎴愬彸鎺㈠ご銆?
    t.transY = -t.transY;
    return t;
}

struct BoneInfoRecord {
    uint32_t nameId;
    uint32_t pad0;
    int32_t parentIndex;
    uint32_t pad1;
};
static_assert(sizeof(BoneInfoRecord)==DFMOffsets::FBoneNode::Stride_C);
static_assert(offsetof(BoneInfoRecord,nameId)==DFMOffsets::FBoneNode::Name_C);
static_assert(offsetof(BoneInfoRecord,parentIndex)==DFMOffsets::FBoneNode::ParentIndex_C);

struct BoneLayout {
    uint64_t skeletalMesh = 0;
    uint64_t boneNamePtr = 0;
    int boneCount = 0;
    std::vector<BoneSegment> segments;
    std::vector<uint16_t> usedIndices;
};

static std::atomic<float> g_uiScaleFactor{1.0f};
static thread_local ImVec2 gEspRenderDisplaySize(0.0f, 0.0f);
static thread_local ImFont *gEspRenderFont = nullptr;
static std::unordered_map<uint64_t, BoneLayout> gBoneLayoutCache;
static std::unordered_map<uint32_t, std::string> gBoneNameCache;
static std::unordered_map<uint64_t, bool> gLootClassCache;
static std::mutex gDirectReadCacheMutex;
static constexpr bool kSkeletonScreenMirrorX = false;
static constexpr bool kSkeletonMirrorY = false;

// Recovered from desktop "绝色 1.0" / Payload/Sakura.app/Sakura.
// Historical pose helpers below are inactive; the frame builder uses the
// reflected component-space cache and bone tree.
static constexpr int kRecoveredSkeletonBoneCount = 18;
static constexpr int kRecoveredSkeletonBoneIds[kRecoveredSkeletonBoneCount] = {
    31, 30, 5, 3, 2, 1, 6, 7, 8, 34, 35, 36, 58, 59, 60, 62, 63, 64
};
static constexpr uint8_t kRecoveredSkeletonPairs[][2] = {
    {1, 2}, {2, 3}, {3, 4}, {4, 5},
    {2, 6}, {6, 7}, {7, 8},
    {1, 9}, {9, 10}, {10, 11},
    {5, 12}, {12, 13}, {13, 14},
    {5, 15}, {15, 16}, {16, 17},
};
static constexpr size_t kRecoveredSkeletonPairCount =
    sizeof(kRecoveredSkeletonPairs) / sizeof(kRecoveredSkeletonPairs[0]);
static constexpr double kJuesheSkeletonMeshTtlSeconds = 3.00;
static constexpr double kJuesheSkeletonFailureRetrySeconds = 1.50;
static constexpr double kJuesheSkeletonMeshKeepSeconds = 8.00;
static constexpr double kJuesheSkeletonFailureKeepSeconds = 8.00;
static constexpr double kJuesheHealthPathTtlSeconds = 6.00;
static constexpr double kJuesheHealthFailureRetrySeconds = 0.75;
static constexpr double kJuesheHealthCacheKeepSeconds = 10.00;
static constexpr double kJuesheAIClassificationTtlSeconds = 5.00;
static constexpr double kJuesheAIClassificationKeepSeconds = 10.00;
static constexpr double kJuesheDeathSoundAliveKeepSeconds = 30.0;

struct JuesheSkeletonMeshCacheEntry {
    uint64_t mesh = 0;
    double timestamp = 0.0;
};

struct JuesheHealthPathCacheEntry {
    uint64_t healthComponent = 0;
    uint64_t healthSet = 0;
    double timestamp = 0.0;
};

struct JuesheAIClassificationCacheEntry {
    bool isAI = false;
    double timestamp = 0.0;
};

static std::unordered_map<uint64_t, JuesheSkeletonMeshCacheEntry> gJuesheSkeletonMeshCache;
static std::unordered_map<uint64_t, double> gJuesheSkeletonFailureCache;
static std::unordered_map<uint64_t, JuesheHealthPathCacheEntry> gJuesheHealthPathCache;
static std::unordered_map<uint64_t, double> gJuesheHealthFailureCache;
static std::unordered_map<uint64_t, JuesheAIClassificationCacheEntry> gJuesheAIClassificationCache;
static std::unordered_map<uint64_t, double> gJuesheDeathSoundAliveActors;
static std::recursive_mutex gJuesheCacheMutex;
static double gJuesheLastSkeletonCachePrune = 0.0;

static inline double JuesheNowSeconds() {
    return CFAbsoluteTimeGetCurrent();
}

static void JuesheTrackHumanDeathSound(uint64_t actor,
                                       bool isDead,
                                       double now) {
    bool transitionedToDead = false;
    {
        std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
        if (!isDead) {
            gJuesheDeathSoundAliveActors[actor] = now;
            return;
        }

        const auto it = gJuesheDeathSoundAliveActors.find(actor);
        if (it != gJuesheDeathSoundAliveActors.end()) {
            transitionedToDead = std::isfinite(now) &&
                                 (now - it->second) <=
                                     kJuesheDeathSoundAliveKeepSeconds;
            gJuesheDeathSoundAliveActors.erase(it);
        }
    }

    if (transitionedToDead && ESPGetDeathSoundEnabled()) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter]
                postNotificationName:ESPHumanDeathDidOccurNotification
                              object:nil];
        });
    }
}

static void ClearJuesheSkeletonCaches() {
    std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
    gJuesheSkeletonMeshCache.clear();
    gJuesheSkeletonFailureCache.clear();
    gJuesheHealthPathCache.clear();
    gJuesheHealthFailureCache.clear();
    gJuesheAIClassificationCache.clear();
    gJuesheDeathSoundAliveActors.clear();
    gJuesheLastSkeletonCachePrune = 0.0;
}

static void PruneJuesheSkeletonCaches(double now) {
    std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
    if (!std::isfinite(now) || (now - gJuesheLastSkeletonCachePrune) < 2.0) {
        return;
    }
    gJuesheLastSkeletonCachePrune = now;

    for (auto it = gJuesheSkeletonMeshCache.begin(); it != gJuesheSkeletonMeshCache.end();) {
        if ((now - it->second.timestamp) > kJuesheSkeletonMeshKeepSeconds) {
            it = gJuesheSkeletonMeshCache.erase(it);
        } else {
            ++it;
        }
    }
    for (auto it = gJuesheSkeletonFailureCache.begin();
         it != gJuesheSkeletonFailureCache.end();) {
        if ((now - it->second) > kJuesheSkeletonFailureKeepSeconds) {
            it = gJuesheSkeletonFailureCache.erase(it);
        } else {
            ++it;
        }
    }
    for (auto it = gJuesheHealthPathCache.begin();
         it != gJuesheHealthPathCache.end();) {
        if ((now - it->second.timestamp) > kJuesheHealthCacheKeepSeconds) {
            it = gJuesheHealthPathCache.erase(it);
        } else {
            ++it;
        }
    }
    for (auto it = gJuesheHealthFailureCache.begin();
         it != gJuesheHealthFailureCache.end();) {
        if ((now - it->second) > kJuesheHealthCacheKeepSeconds) {
            it = gJuesheHealthFailureCache.erase(it);
        } else {
            ++it;
        }
    }
    for (auto it = gJuesheAIClassificationCache.begin();
         it != gJuesheAIClassificationCache.end();) {
        if ((now - it->second.timestamp) > kJuesheAIClassificationKeepSeconds) {
            it = gJuesheAIClassificationCache.erase(it);
        } else {
            ++it;
        }
    }

    for (auto it = gJuesheDeathSoundAliveActors.begin();
         it != gJuesheDeathSoundAliveActors.end();) {
        if ((now - it->second) > kJuesheDeathSoundAliveKeepSeconds) {
            it = gJuesheDeathSoundAliveActors.erase(it);
        } else {
            ++it;
        }
    }

    if (gJuesheSkeletonMeshCache.size() > 4096) {
        gJuesheSkeletonMeshCache.clear();
    }
    if (gJuesheSkeletonFailureCache.size() > 4096) {
        gJuesheSkeletonFailureCache.clear();
    }
    if (gJuesheHealthPathCache.size() > 4096) {
        gJuesheHealthPathCache.clear();
    }
    if (gJuesheHealthFailureCache.size() > 4096) {
        gJuesheHealthFailureCache.clear();
    }
    if (gJuesheAIClassificationCache.size() > 4096) {
        gJuesheAIClassificationCache.clear();
    }

    if (gJuesheDeathSoundAliveActors.size() > 4096) {
        gJuesheDeathSoundAliveActors.clear();
    }
}

struct RecoveredLootOffsets {
    static inline uint64_t CameraPOV = DFMOffsets::APlayerCameraManager::POV;
    static inline uint64_t InventoryName = DFMOffsets::APickupBase::InventoryIdName;
};

static constexpr ImU32 kRecoveredLootColors[] = {
    0xffffffff, 0xffffffff, 0xff00ff00, 0xffff0000,
    0xffee677a, 0xff32c8ff, 0xff0000ff
};
static constexpr ImU32 kRecoveredLootFallbackColor = 0xff908070;

static bool ShouldSkipBoneName(const std::string &name) {
    if (name.empty()) {
        return true;
    }

    std::string lower = name;
    std::transform(lower.begin(), lower.end(), lower.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });

    if (lower.rfind("ik_", 0) == 0 || lower.find("ik") != std::string::npos) return true;
    if (lower.rfind("vb_", 0) == 0 || lower.find("twist") != std::string::npos) return true;
    if (lower.rfind("thumb_", 0) == 0 || lower.rfind("index_", 0) == 0 || lower.rfind("middle_", 0) == 0) return true;
    if (lower.rfind("ring_", 0) == 0 || lower.rfind("pinky_", 0) == 0) return true;
    if (lower.rfind("ball_", 0) == 0 || lower.find("toe") != std::string::npos) return true;
    if (lower.find("eye") != std::string::npos || lower.find("hair") != std::string::npos) return true;
    if (lower.find("cloth") != std::string::npos || lower.find("cape") != std::string::npos) return true;
    if (lower.find("weapon") != std::string::npos || lower.find("gun") != std::string::npos) return true;
    if (lower.find("attach") != std::string::npos || lower.find("socket") != std::string::npos) return true;
    if (lower.find("facial") != std::string::npos || lower.find("jaw") != std::string::npos) return true;
    return false;
}

static std::string ResolveBoneName(uint64_t baseAddress, uint32_t nameId) {
    const uint64_t generation = DSTargetGetGeneration();
    {
        std::lock_guard<std::mutex> lock(gDirectReadCacheMutex);
        auto cached = gBoneNameCache.find(nameId);
        if (cached != gBoneNameCache.end()) return cached->second;
    }
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    std::string value=dfmreader::Name(read,baseAddress,nameId);
    if (!value.empty()) {
        std::lock_guard<std::mutex> lock(gDirectReadCacheMutex);
        if (generation == DSTargetGetGeneration()) {
            if (gBoneNameCache.size() >= 16384) gBoneNameCache.clear();
            gBoneNameCache[nameId]=value;
        }
    }
    return value;
}

static inline std::string LowerCopy(std::string value) {
    std::transform(value.begin(), value.end(), value.begin(), [](unsigned char c) {
        return static_cast<char>(std::tolower(c));
    });
    return value;
}

// Object pointers read from the arm64e target can retain PAC/TBI bits. Keep
// the raw value for diagnostics and normalize values used as pointers.
static inline uint64_t CanonicalObjectPointer(uint64_t value) {
    return value & 0x0000FFFFFFFFFFFFULL;
}

static inline std::string ResolveObjectName(uint64_t object, uint64_t baseAddress) {
    if (!IS_VALID_UVA(object)) {
        return std::string();
    }

    const uint32_t nameId = Read<uint32_t>(object + DFMOffsets::UObject::NamePrivate);
    return ResolveBoneName(baseAddress, nameId);
}

static inline std::string ResolveObjectClassName(uint64_t object, uint64_t baseAddress) {
    if (!IS_VALID_UVA(object)) {
        return std::string();
    }

    const uint64_t cls = CanonicalObjectPointer(Read<uint64_t>(object + DFMOffsets::UObject::ClassPrivate));
    return ResolveObjectName(cls, baseAddress);
}

static const BoneLayout *ResolveBoneLayout(uint64_t baseAddress, uint64_t skeletalMesh, uint64_t boneNamePtr, int boneCount, int boneInfoNum) {
    if (!IS_VALID_UVA(skeletalMesh) || !IS_VALID_UVA(boneNamePtr) || boneCount <= 0 || boneInfoNum <= 0) {
        return nullptr;
    }

    boneCount = std::min(boneCount, boneInfoNum);
    boneCount = std::min(boneCount, 256);
    if (boneCount <= 1) {
        return nullptr;
    }

    const auto found = gBoneLayoutCache.find(skeletalMesh);
    if (found != gBoneLayoutCache.end() && found->second.boneNamePtr == boneNamePtr && found->second.boneCount == boneCount) {
        return &found->second;
    }

    if (gBoneLayoutCache.size() > 96) {
        gBoneLayoutCache.clear();
    }

    std::vector<BoneInfoRecord> infoRecords(boneCount);
    for (int i = 0; i < boneCount; i++) {
        infoRecords[i] = Read<BoneInfoRecord>(boneNamePtr + i * sizeof(BoneInfoRecord));
    }
    BoneLayout layout;
    layout.skeletalMesh = skeletalMesh;
    layout.boneNamePtr = boneNamePtr;
    layout.boneCount = boneCount;
    layout.segments.reserve(boneCount);
    layout.usedIndices.reserve(boneCount);

    std::array<uint8_t, 256> drawMask{};
    std::array<uint8_t, 256> usedMask{};
    int namedBoneCount = 0;

    for (int i = 0; i < boneCount; ++i) {
        const std::string boneName = ResolveBoneName(baseAddress, infoRecords[i].nameId);
        if (!boneName.empty()) {
            ++namedBoneCount;
        }
        drawMask[i] = (!boneName.empty() && ShouldSkipBoneName(boneName)) ? 0 : 1;
    }

    if (namedBoneCount < 4) {
        // FNamePool can fail after an update, but the SDK BoneTree parent index is still usable.
        // In that case draw the SDK hierarchy directly instead of dropping all bones.
        for (int i = 0; i < boneCount; ++i) {
            drawMask[i] = 1;
        }
    }

    for (int i = 0; i < boneCount; ++i) {
        const int parentIndex = infoRecords[i].parentIndex;
        if (parentIndex <= 0 || parentIndex >= boneCount || parentIndex == i) {
            continue;
        }
        if (!drawMask[i] || !drawMask[parentIndex]) {
            continue;
        }

        layout.segments.push_back(BoneSegment{static_cast<uint16_t>(i), static_cast<uint16_t>(parentIndex)});
        if (!usedMask[i]) {
            usedMask[i] = 1;
            layout.usedIndices.push_back(static_cast<uint16_t>(i));
        }
        if (!usedMask[parentIndex]) {
            usedMask[parentIndex] = 1;
            layout.usedIndices.push_back(static_cast<uint16_t>(parentIndex));
        }
    }

    if (layout.segments.empty()) {
        return nullptr;
    }

    gBoneLayoutCache[skeletalMesh] = std::move(layout);
    return &gBoneLayoutCache[skeletalMesh];
}

static inline D3DXMATRIX TransformToMatrix(const TransformBlock &transform) {
    FVector4D rotation = transform.rot;
    const float length = std::sqrt(rotation.X * rotation.X +
                                   rotation.Y * rotation.Y +
                                   rotation.Z * rotation.Z +
                                   rotation.W * rotation.W);
    if (std::isfinite(length) && length > 0.0001f) {
        rotation.X /= length;
        rotation.Y /= length;
        rotation.Z /= length;
        rotation.W /= length;
    } else {
        rotation = FVector4D{0.0f, 0.0f, 0.0f, 1.0f};
    }
    return QuatToMatrix(rotation,
                        TransformTranslation(transform),
                        TransformScale(transform));
}

static inline FVector3D ProjectBoneToWorld(const TransformBlock &boneTransform, const D3DXMATRIX &componentMatrix) {
    const D3DXMATRIX boneMatrix = TransformToMatrix(boneTransform);
    const D3DXMATRIX worldMatrix = matrixMultiplication(boneMatrix, componentMatrix);
    return FVector3D(worldMatrix._41, worldMatrix._42, worldMatrix._43);
}

struct TArrayView64 {
    uint64_t data = 0;
    int32_t count = 0;
    int32_t max = 0;
};

struct FStringView64 {
    uint64_t data = 0;
    int32_t count = 0;
    int32_t max = 0;
};

static inline bool TryReadTransformY(const TArrayView64 &transforms, int boneId, float &outY) {
    if (!IS_VALID_UVA(transforms.data) || boneId < 0 || boneId >= transforms.count) {
        return false;
    }
    const TransformBlock transform = Read<TransformBlock>(
        transforms.data + static_cast<uint64_t>(boneId) * sizeof(TransformBlock));
    if (!std::isfinite(transform.transY)) {
        return false;
    }
    outY = transform.transY;
    return true;
}

static bool ShouldMirrorSkeletonY(const TArrayView64 &transforms) {
    int votes = 0;
    auto votePair = [&votes, &transforms](int leftBone, int rightBone) {
        float leftY = 0.0f;
        float rightY = 0.0f;
        if (!TryReadTransformY(transforms, leftBone, leftY) ||
            !TryReadTransformY(transforms, rightBone, rightY)) {
            return;
        }
        const float delta = rightY - leftY;
        if (!std::isfinite(delta) || std::fabs(delta) < 1.0f) {
            return;
        }
        // UE 浜哄舰楠ㄦ灦閫氬父宸︿晶涓鸿礋 Y銆佸彸渚т负姝?Y锛涜嫢 dump/缂撳瓨閲屽弽杩囨潵锛?
        // 鎵嶅仛鏈湴 Y 闀滃儚锛岄伩鍏嶄竴鐩村己鍒堕暅鍍忛€犳垚宸︽帰澶存樉绀烘垚鍙虫帰澶淬€?
        votes += (leftY > rightY) ? 1 : -1;
    };

    votePair(6, 34);   // left/right shoulder
    votePair(7, 35);   // left/right elbow
    votePair(8, 36);   // left/right hand
    votePair(58, 62);  // left/right thigh
    votePair(59, 63);  // left/right knee
    votePair(60, 64);  // left/right foot
    return false;
}

struct EspBoxRect {
    float left = 0.0f;
    float top = 0.0f;
    float right = 0.0f;
    float bottom = 0.0f;
};

static inline ImU32 EspActorColor(bool isAI) {
    return isAI ? ESPGetAIBoxColor() : ESPGetHumanBoxColor();
}

static inline ImU32 EspSkeletonColor(bool isAI) {
    return isAI ? ESPGetAISkeletonColor() : ESPGetHumanSkeletonColor();
}

static inline ImU32 EspDistanceColor(bool isAI) {
    return isAI ? IM_COL32(245, 211, 132, 250)
                : IM_COL32(112, 232, 169, 250);
}

static inline ImU32 EspNameColor(bool isAI) {
    return isAI ? IM_COL32(222, 225, 230, 250)
                : IM_COL32(255, 255, 255, 255);
}

static void DrawEspCornerBox(ESPDrawList *drawList,
                             const EspBoxRect &rect,
                             ImU32 color,
                             float thickness,
                             bool drawShadow) {
    if (!drawList) return;
    const float width = std::max(0.0f, rect.right - rect.left);
    const float height = std::max(0.0f, rect.bottom - rect.top);
    if (width < 4.0f || height < 5.0f) return;

    const float horizontal = std::min(width * 0.5f,
                                      std::max(5.0f, width * 0.28f));
    const float vertical = std::min(height * 0.5f,
                                    std::max(7.0f, height * 0.18f));
    auto drawCorners = [&](float offsetX,
                           float offsetY,
                           ImU32 lineColor,
                           float lineThickness) {
        const float left = rect.left + offsetX;
        const float right = rect.right + offsetX;
        const float top = rect.top + offsetY;
        const float bottom = rect.bottom + offsetY;

        drawList->AddLine(ImVec2(left, top),
                          ImVec2(left + horizontal, top),
                          lineColor, lineThickness);
        drawList->AddLine(ImVec2(left, top),
                          ImVec2(left, top + vertical),
                          lineColor, lineThickness);
        drawList->AddLine(ImVec2(right - horizontal, top),
                          ImVec2(right, top),
                          lineColor, lineThickness);
        drawList->AddLine(ImVec2(right, top),
                          ImVec2(right, top + vertical),
                          lineColor, lineThickness);
        drawList->AddLine(ImVec2(left, bottom - vertical),
                          ImVec2(left, bottom),
                          lineColor, lineThickness);
        drawList->AddLine(ImVec2(left, bottom),
                          ImVec2(left + horizontal, bottom),
                          lineColor, lineThickness);
        drawList->AddLine(ImVec2(right, bottom - vertical),
                          ImVec2(right, bottom),
                          lineColor, lineThickness);
        drawList->AddLine(ImVec2(right - horizontal, bottom),
                          ImVec2(right, bottom),
                          lineColor, lineThickness);
    };

    if (drawShadow) {
        drawCorners(1.0f,
                    1.0f,
                    IM_COL32(0, 0, 0, 185),
                    thickness + 1.1f);
    }
    drawCorners(0.0f, 0.0f, color, thickness);
}

static inline float JuesheBoxWidth(const EspBoxRect &rect) {
    return rect.right - rect.left;
}

static inline float JuesheBoxHeight(const EspBoxRect &rect) {
    return rect.bottom - rect.top;
}

static inline bool JuesheBoxRectUsable(const EspBoxRect &rect) {
    const float width = JuesheBoxWidth(rect);
    const float height = JuesheBoxHeight(rect);
    return std::isfinite(rect.left) && std::isfinite(rect.top) &&
           std::isfinite(rect.right) && std::isfinite(rect.bottom) &&
           std::isfinite(width) && std::isfinite(height) &&
           width >= 0.5f && height >= 1.2f &&
           rect.right > rect.left && rect.bottom > rect.top;
}

struct SkeletonDrawResult {
    bool hasPose = false;
    bool hasHeadFoot = false;
    FVector2D headScreen;
    FVector2D footScreen;
    bool hasBox = false;
    bool drewDynamic = false;
    int failCode = 0;
    EspBoxRect boxRect;
    std::array<FVector2D, kRecoveredSkeletonBoneCount> fixedScreenPoints{};
    std::array<uint8_t, kRecoveredSkeletonBoneCount> fixedValid{};
    std::array<uint8_t, kRecoveredSkeletonPairCount> fixedSegmentValid{};
    int fixedValidCount = 0;
};

static inline bool ReadTArrayView(uint64_t arrayAddress, TArrayView64 &out, int32_t maxReasonableCount = 1024) {
    out = {};
    if (!DSReadTargetValue(arrayAddress, out)) {
        return false;
    }
    if (!IS_VALID_UVA(out.data) || out.count <= 0 || out.count > maxReasonableCount) {
        return false;
    }
    if (out.max > 0 && out.count > out.max) {
        return false;
    }
    return true;
}

static inline bool ReadRecoveredBoneTransforms(uint64_t mesh, TArrayView64 &out);

static inline bool MeshHasCachedComponentTransforms(uint64_t mesh) {
    TArrayView64 tmp;
    return IS_VALID_UVA(mesh) &&
           ReadTArrayView(mesh + DFMOffsets::USkeletalMeshComponent::CachedComponentSpaceTransforms, tmp, 4096);
}

static inline bool MeshHasJuesheComponentTransforms(uint64_t mesh) {
    TArrayView64 tmp;
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    dfmdetails::Pose pose;
    return IS_VALID_UVA(mesh) && dfmdetails::ReadPose(read,mesh,pose);
}

static inline bool MeshHasCachedBoneTransforms(uint64_t mesh) {
    TArrayView64 tmp;
    return IS_VALID_UVA(mesh) &&
           ReadTArrayView(mesh + DFMOffsets::USkeletalMeshComponent::CachedBoneSpaceTransforms, tmp, 4096);
}

static inline bool ReadAndroidStyleBoneArray(uint64_t mesh, TArrayView64 &outTransforms);

static inline bool MeshHasAnyCachedTransforms(uint64_t mesh) {
    TArrayView64 androidStyle;
    return MeshHasCachedComponentTransforms(mesh) ||
           MeshHasCachedBoneTransforms(mesh) ||
           ReadAndroidStyleBoneArray(mesh, androidStyle);
}

static inline bool ReadAndroidStyleBoneArray(uint64_t mesh, TArrayView64 &outTransforms) {
    return IS_VALID_UVA(mesh) && ReadTArrayView(
        mesh+DFMOffsets::USkeletalMeshComponent::CachedComponentSpaceTransforms,outTransforms,4096);
}

static uint64_t FindBestCharacterMeshComponent(uint64_t character, uint64_t defaultMesh) {
    const uint64_t kActorInstanceComponents = DFMOffsets::AActor::InstanceComponents;
    const uint64_t kActorBlueprintCreatedComponents = DFMOffsets::AActor::BlueprintCreatedComponents;
    const uint64_t arraysToScan[2] = {
        character + kActorInstanceComponents,
        character + kActorBlueprintCreatedComponents
    };

    auto usableMeshComponent = [&](uint64_t component) -> uint64_t {
        if (!IS_VALID_UVA(component) || component == defaultMesh) {
            return 0;
        }
        uint64_t skeletalMesh = 0;
        if (!DSReadTargetValue(
                component + DFMOffsets::USkinnedMeshComponent::SkeletalMesh,
                skeletalMesh) ||
            !IS_VALID_UVA(skeletalMesh)) {
            return 0;
        }
        return MeshHasJuesheComponentTransforms(component) ? component : 0;
    };

    for (uint64_t arrayAddress : arraysToScan) {
        TArrayView64 components;
        if (!ReadTArrayView(arrayAddress, components, 128)) {
            continue;
        }
        const int count = std::min<int>(components.count, 24);
        for (int i = 0; i < count; ++i) {
            uint64_t component = 0;
            if (!DSReadTargetValue(
                    components.data + static_cast<uint64_t>(i) * sizeof(uint64_t),
                    component)) {
                continue;
            }
            const uint64_t usableMesh = usableMeshComponent(component);
            if (usableMesh) {
                return usableMesh;
            }
        }
    }

    return 0;
}

static uint64_t FindAIMeshFromController(uint64_t character) {
    if (!IS_VALID_UVA(character)) {
        return 0;
    }
    uint64_t controller = 0;
    if (!DSReadTargetValue(character + DFMOffsets::APawn::Controller,
                            controller) ||
        !IS_VALID_UVA(controller)) {
        return 0;
    }

    const uint64_t candidateOffsets[] = {
        DFMOffsets::ADFMAIController::DFMAICharacter,
        DFMOffsets::ADFMAIController::DFMCharacter,
        DFMOffsets::AController::Pawn,
        DFMOffsets::AController::CHARACTER
    };
    for (uint64_t offset : candidateOffsets) {
        uint64_t candidate = 0;
        if (!DSReadTargetValue(controller + offset, candidate)) {
            continue;
        }
        if (!IS_VALID_UVA(candidate)) {
            continue;
        }
        uint64_t mesh = 0;
        if (!DSReadTargetValue(candidate + DFMOffsets::ACharacter::Mesh,
                                mesh) ||
            !IS_VALID_UVA(mesh)) {
            continue;
        }
        if (MeshHasJuesheComponentTransforms(mesh)) {
            return mesh;
        }
    }
    return 0;
}

static inline bool IsValidNameText(const std::string &name) {
    if (name.empty() || name.size() > 256) {
        return false;
    }

    bool hasVisible = false;
    for (unsigned char c : name) {
        if (c == 0) {
            return false;
        }
        if (c > 0x20 && c != 0x7F) {
            hasVisible = true;
        }
    }
    return hasVisible;
}

static std::string ReadFStringUtf8(uint64_t stringAddress, int32_t maxChars = 64) {
    FStringView64 view = Read<FStringView64>(stringAddress);
    if (!IS_VALID_UVA(view.data) || view.count <= 0 || view.count > maxChars || (view.max > 0 && view.count > view.max)) {
        return std::string();
    }

    const int32_t charCount = std::min(view.count, maxChars);

    std::string wideDecoded;
    wideDecoded.reserve(charCount * 3);
    for (int32_t i = 0; i < charCount; ++i) {
        const uint16_t wc = Read<uint16_t>(view.data + static_cast<uint64_t>(i) * 2);
        if (wc == 0) {
            break;
        }
        if (wc < 0x80) {
            wideDecoded.push_back(static_cast<char>(wc));
        } else if (wc < 0x800) {
            wideDecoded.push_back(static_cast<char>(0xC0 | (wc >> 6)));
            wideDecoded.push_back(static_cast<char>(0x80 | (wc & 0x3F)));
        } else {
            wideDecoded.push_back(static_cast<char>(0xE0 | (wc >> 12)));
            wideDecoded.push_back(static_cast<char>(0x80 | ((wc >> 6) & 0x3F)));
            wideDecoded.push_back(static_cast<char>(0x80 | (wc & 0x3F)));
        }
    }
    while (!wideDecoded.empty() && (unsigned char)wideDecoded.back() <= 0x20) {
        wideDecoded.pop_back();
    }
    if (IsValidNameText(wideDecoded)) {
        return wideDecoded;
    }

    std::string narrowDecoded;
    narrowDecoded.reserve(charCount);
    struct NameBuffer { char data[64]; };
    NameBuffer buffer = Read<NameBuffer>(view.data);
    for (int32_t i = 0; i < charCount && i < (int32_t)sizeof(buffer.data); ++i) {
        const char c = buffer.data[i];
        if (c == '\0') {
            break;
        }
        narrowDecoded.push_back(c);
    }
    while (!narrowDecoded.empty() && (unsigned char)narrowDecoded.back() <= 0x20) {
        narrowDecoded.pop_back();
    }
    return IsValidNameText(narrowDecoded) ? narrowDecoded : std::string();
}

static std::string ReadPlayerName(uint64_t character) {
    if (!IS_VALID_UVA(character)) {
        return std::string();
    }

    const uint64_t playerState = Read<uint64_t>(character + DFMOffsets::APawn::PlayerState);
    if (!IS_VALID_UVA(playerState)) {
        return std::string();
    }

    std::string name = ReadFStringUtf8(playerState + DFMOffsets::APlayerState::PlayerNamePrivate);
    if (IsValidNameText(name)) {
        return name;
    }

    name = ReadFStringUtf8(playerState + DFMOffsets::APlayerState::PlayerName);
    if (IsValidNameText(name)) {
        return name;
    }

    return std::string();
}

static inline bool IsFiniteVector(const FVector3D &v) {
    return std::isfinite(v.X) && std::isfinite(v.Y) && std::isfinite(v.Z);
}

static inline int32_t ReadBoneParentIndex(const TArrayView64 &boneTree, int32_t boneIndex) {
    if (!IS_VALID_UVA(boneTree.data) || boneIndex < 0 || boneIndex >= boneTree.count) {
        return -1;
    }
    return Read<int32_t>(boneTree.data +
                         static_cast<uint64_t>(boneIndex) * DFMOffsets::FBoneNode::Stride +
                         DFMOffsets::FBoneNode::ParentIndex);
}

static bool ComposeBoneSpaceToWorld(uint64_t transformData,
                                    int32_t transformCount,
                                    const TArrayView64 &boneTree,
                                    int32_t boneId,
                                    const D3DXMATRIX &componentMatrix,
                                    FVector3D &outWorld,
                                    bool mirrorY = false)
{
    if (!IS_VALID_UVA(transformData) || transformCount <= 0 ||
        !IS_VALID_UVA(boneTree.data) || boneTree.count <= 0 ||
        boneId < 0 || boneId >= transformCount || boneId >= boneTree.count) {
        return false;
    }

    int32_t chain[32] = {};
    int chainCount = 0;
    int32_t current = boneId;
    while (current >= 0 &&
           current < transformCount &&
           current < boneTree.count &&
           chainCount < 32) {
        chain[chainCount++] = current;
        const int32_t parent = ReadBoneParentIndex(boneTree, current);
        if (parent < 0 || parent == current) {
            break;
        }
        current = parent;
    }

    if (chainCount <= 0) {
        return false;
    }

    TransformBlock rootTransform = Read<TransformBlock>(
        transformData + static_cast<uint64_t>(chain[chainCount - 1]) * sizeof(TransformBlock));
    if (mirrorY) {
        rootTransform = MirrorTransformY(rootTransform);
    }
    D3DXMATRIX composed = TransformToMatrix(rootTransform);
    for (int i = chainCount - 2; i >= 0; --i) {
        TransformBlock localTransform = Read<TransformBlock>(
            transformData + static_cast<uint64_t>(chain[i]) * sizeof(TransformBlock));
        if (mirrorY) {
            localTransform = MirrorTransformY(localTransform);
        }
        composed = matrixMultiplication(TransformToMatrix(localTransform), composed);
    }

    const D3DXMATRIX worldMatrix = matrixMultiplication(composed, componentMatrix);
    outWorld = FVector3D(worldMatrix._41, worldMatrix._42, worldMatrix._43);
    return IsFiniteVector(outWorld);
}

static inline bool IsFinitePoint(const FVector2D &p) {
    return std::isfinite(p.X) && std::isfinite(p.Y);
}

static inline bool IsScreenPointDrawable(const FVector2D &p, const FVector2D &canvas, float margin = 160.0f) {
    return IsFinitePoint(p) &&
           p.X >= -margin && p.X <= canvas.X + margin &&
           p.Y >= -margin && p.Y <= canvas.Y + margin;
}

static inline float ReadCapsuleHalfHeight(uint64_t character) {
    float halfHeight = Read<float>(character + DFMOffsets::AGPCharacterBase::CapsuleHalfHeight);
    if (!std::isfinite(halfHeight) || halfHeight < 45.0f || halfHeight > 180.0f) {
        halfHeight = kCharacterFootOffsetZ;
    }
    return halfHeight;
}

static inline float ReadCapsuleRadius(uint64_t character) {
    float radius = Read<float>(character + DFMOffsets::AGPCharacterBase::CapsuleRadius);
    if (!std::isfinite(radius) || radius < 18.0f || radius > 95.0f) {
        radius = 42.0f;
    }
    return radius;
}

static bool BuildSdkCapsuleBox(uint64_t character,
                               const FVector3D &actorLocation,
                               const FMinimalViewInfo &pov,
                               const FVector2D &canvas,
                               EspBoxRect &outRect,
                               FVector2D *outHeadScreen,
                               FVector2D *outFootScreen)
{
    if (!IS_VALID_UVA(character)) {
        return false;
    }

    const float halfHeight = ReadCapsuleHalfHeight(character);
    const float radius = ReadCapsuleRadius(character);
    if (!std::isfinite(halfHeight) || !std::isfinite(radius)) {
        return false;
    }

    FMatrix viewMatrix = RotatorToMatrix(pov.Rotation);
    FVector3D camRight(viewMatrix[1][0], viewMatrix[1][1], viewMatrix[1][2]);
    FVector3D camUp(viewMatrix[2][0], viewMatrix[2][1], viewMatrix[2][2]);
    const float sideRadius = radius * 1.10f;
    const float topPad = std::max(5.0f, radius * 0.18f);
    const float bottomPad = std::max(4.0f, radius * 0.12f);

    const FVector3D topCenter(actorLocation.X, actorLocation.Y, actorLocation.Z + halfHeight + topPad);
    const FVector3D bottomCenter(actorLocation.X, actorLocation.Y, actorLocation.Z - halfHeight - bottomPad);

    FVector3D points[10] = {
        topCenter,
        bottomCenter,
        topCenter + camRight * sideRadius,
        topCenter - camRight * sideRadius,
        bottomCenter + camRight * sideRadius,
        bottomCenter - camRight * sideRadius,
        topCenter + camUp * (radius * 0.18f),
        bottomCenter - camUp * (radius * 0.18f),
        actorLocation + camRight * sideRadius,
        actorLocation - camRight * sideRadius
    };

    float minX = FLT_MAX;
    float maxX = -FLT_MAX;
    float minY = FLT_MAX;
    float maxY = -FLT_MAX;
    int validCount = 0;
    for (const FVector3D &point : points) {
        const FVector2D screen = WorldToScreen(point, pov, (int)canvas.X, (int)canvas.Y);
        if (!IsScreenPointDrawable(screen, canvas, 360.0f)) {
            continue;
        }
        minX = std::min(minX, screen.X);
        maxX = std::max(maxX, screen.X);
        minY = std::min(minY, screen.Y);
        maxY = std::max(maxY, screen.Y);
        ++validCount;
    }

    if (validCount < 2 || minX >= maxX || minY >= maxY) {
        return false;
    }

    float width = maxX - minX;
    float height = maxY - minY;
    if (!std::isfinite(width) || !std::isfinite(height) ||
        height < 5.0f || height > 820.0f ||
        width < 3.0f || width > canvas.X * 0.80f) {
        return false;
    }

    const float minWidth = std::max(7.0f, height * 0.22f);
    if (width < minWidth) {
        const float centerX = (minX + maxX) * 0.5f;
        minX = centerX - minWidth * 0.5f;
        maxX = centerX + minWidth * 0.5f;
        width = minWidth;
    }

    const float padX = std::max(3.0f, width * 0.08f);
    const float padY = std::max(2.0f, height * 0.03f);
    outRect.left = minX - padX;
    outRect.right = maxX + padX;
    outRect.top = minY - padY;
    outRect.bottom = maxY + padY;

    if (outHeadScreen) {
        *outHeadScreen = WorldToScreen(topCenter, pov, (int)canvas.X, (int)canvas.Y);
    }
    if (outFootScreen) {
        *outFootScreen = WorldToScreen(bottomCenter, pov, (int)canvas.X, (int)canvas.Y);
    }

    return true;
}

static FVector3D ProjectFixedBoneWorld(const TransformBlock &boneTransform,
                                       const D3DXMATRIX &componentMatrix,
                                       const FVector3D &actorLocation,
                                       float meshZCorrection)
{
    FVector3D world = ProjectBoneToWorld(boneTransform, componentMatrix);
    if (IsFiniteVector(world)) {
        world.Z += meshZCorrection;
    }

    const float worldDistance = getDistance(world, actorLocation);
    if (IsFiniteVector(world) && std::isfinite(worldDistance) && worldDistance <= 2000.0f) {
        return world;
    }

    const FVector4D local = TransformTranslation(boneTransform);
    FVector3D fallback(actorLocation.X + local.X,
                       actorLocation.Y + local.Y,
                       actorLocation.Z + local.Z + meshZCorrection);
    const float fallbackDistance = getDistance(fallback, actorLocation);
    if (IsFiniteVector(fallback) && std::isfinite(fallbackDistance) && fallbackDistance <= 2000.0f) {
        return fallback;
    }

    return world;
}

static inline void ApplyActorAnchorIfNeeded(FVector3D &boneWorld,
                                            const FVector3D &actorLocation,
                                            const FVector3D &meshActorAnchorOffset,
                                            bool canApplyActorAnchor)
{
    if (!canApplyActorAnchor || !IsFiniteVector(boneWorld)) {
        return;
    }

    const float rawDistance = getDistance(boneWorld, actorLocation);
    if (std::isfinite(rawDistance) && rawDistance <= 450.0f) {
        return;
    }

    FVector3D anchored(boneWorld.X + meshActorAnchorOffset.X,
                       boneWorld.Y + meshActorAnchorOffset.Y,
                       boneWorld.Z);
    const float anchoredDistance = getDistance(anchored, actorLocation);
    if (IsFiniteVector(anchored) &&
        std::isfinite(anchoredDistance) &&
        anchoredDistance < rawDistance &&
        anchoredDistance <= 2200.0f) {
        boneWorld = anchored;
    }
}

static SkeletonDrawResult DrawFixedSdkSkeletonFromTransforms(ESPDrawList *drawList,
                                                            uint64_t character,
                                                            uint64_t mesh,
                                                            const TArrayView64 &componentTransforms,
                                                            const TArrayView64 *boneTreeForLocalSpace,
                                                            const FVector3D &actorLocation,
                                                            const FMinimalViewInfo &pov,
                                                            const FVector2D &canvas,
                                                            bool isAI,
                                                            bool drawSkeleton)
{
    SkeletonDrawResult result;
    (void)character;
    if (!IS_VALID_UVA(mesh) || !IS_VALID_UVA(componentTransforms.data) || componentTransforms.count <= 0) {
        result.failCode = 101;
        return result;
    }
    const bool composeFromBoneSpace = boneTreeForLocalSpace &&
                                      IS_VALID_UVA(boneTreeForLocalSpace->data) &&
                                      boneTreeForLocalSpace->count > 0;
    const bool mirrorY = kSkeletonMirrorY;

    TransformBlock componentTransform{};
    if(!ReadComponentTransform(mesh, componentTransform))return result;
    const D3DXMATRIX componentMatrix = TransformToMatrix(componentTransform);
    const float meshZCorrection = 0.0f;

    std::array<FVector3D, kRecoveredSkeletonBoneCount> worldPoints{};
    std::array<FVector2D, kRecoveredSkeletonBoneCount> screenPoints{};
    std::array<uint8_t, kRecoveredSkeletonBoneCount> valid{};
    const FVector2D actorScreenCenter = WorldToScreen(actorLocation, pov, (int)canvas.X, (int)canvas.Y);
    const bool canMirrorScreenX = kSkeletonScreenMirrorX && IsFinitePoint(actorScreenCenter);

    int validCount = 0;
    float highestZ = -FLT_MAX;
    float lowestZ = FLT_MAX;
    FVector3D highestWorld;
    FVector3D lowestWorld;

    for (int i = 0; i < kRecoveredSkeletonBoneCount; ++i) {
        const int boneId = kRecoveredSkeletonBoneIds[i];
        if (boneId < 0 || boneId >= componentTransforms.count) {
            continue;
        }

        FVector3D boneWorld;
        if (composeFromBoneSpace) {
            if (!ComposeBoneSpaceToWorld(componentTransforms.data,
                                         componentTransforms.count,
                                         *boneTreeForLocalSpace,
                                         boneId,
                                         componentMatrix,
                                         boneWorld,
                                         mirrorY)) {
                continue;
            }
            if (IsFiniteVector(boneWorld)) {
                boneWorld.Z += meshZCorrection;
            }
        } else {
            const uint64_t transformAddress = componentTransforms.data + static_cast<uint64_t>(boneId) * sizeof(TransformBlock);
            TransformBlock boneTransform = Read<TransformBlock>(transformAddress);
            if (mirrorY) {
                boneTransform = MirrorTransformY(boneTransform);
            }
            boneWorld = ProjectBoneToWorld(boneTransform, componentMatrix);
        }
        if (!IsFiniteVector(boneWorld)) {
            continue;
        }

        const float boneDistance = getDistance(boneWorld, actorLocation);
        if (!std::isfinite(boneDistance) || boneDistance > 2200.0f) {
            continue;
        }

        FVector2D boneScreen = WorldToScreen(boneWorld, pov, (int)canvas.X, (int)canvas.Y);
        if (canMirrorScreenX) {
            boneScreen.X = actorScreenCenter.X * 2.0f - boneScreen.X;
        }
        if (!IsScreenPointDrawable(boneScreen, canvas, 650.0f)) {
            continue;
        }

        worldPoints[i] = boneWorld;
        screenPoints[i] = boneScreen;
        valid[i] = 1;
        ++validCount;

        if (boneWorld.Z > highestZ) {
            highestZ = boneWorld.Z;
            highestWorld = boneWorld;
        }
        if (boneWorld.Z < lowestZ) {
            lowestZ = boneWorld.Z;
            lowestWorld = boneWorld;
        }
    }

    if (validCount < 4) {
        result.failCode = 102;
        return result;
    }

    std::array<uint8_t, kRecoveredSkeletonBoneCount> drawValid{};
    std::array<uint8_t, kRecoveredSkeletonPairCount> segmentValid{};
    int drawValidCount = 0;
    for (size_t segIndex = 0; segIndex < kRecoveredSkeletonPairCount; ++segIndex) {
        const int aIdx = kRecoveredSkeletonPairs[segIndex][0];
        const int bIdx = kRecoveredSkeletonPairs[segIndex][1];
        if (!valid[aIdx] || !valid[bIdx]) {
            continue;
        }

        const float worldLen = getDistance(worldPoints[aIdx], worldPoints[bIdx]);
        if (!std::isfinite(worldLen) || worldLen < 2.0f || worldLen > 280.0f) {
            continue;
        }

        const float screenLen = FVector2D::Distance(screenPoints[aIdx], screenPoints[bIdx]);
        const float maxScreenLen = std::max(canvas.X, canvas.Y) * 1.25f;
        if (!std::isfinite(screenLen) || screenLen < 1.0f || screenLen > maxScreenLen) {
            continue;
        }

        segmentValid[segIndex] = 1;
        if (!drawValid[aIdx]) {
            drawValid[aIdx] = 1;
            ++drawValidCount;
        }
        if (!drawValid[bIdx]) {
            drawValid[bIdx] = 1;
            ++drawValidCount;
        }
    }

    if (drawValidCount < 4) {
        result.failCode = 103;
        return result;
    }

    result.fixedScreenPoints = screenPoints;
    result.fixedValid = drawValid;
    result.fixedSegmentValid = segmentValid;
    result.fixedValidCount = drawValidCount;

    float minX = FLT_MAX;
    float maxX = -FLT_MAX;
    float minY = FLT_MAX;
    float maxY = -FLT_MAX;
    highestZ = -FLT_MAX;
    lowestZ = FLT_MAX;
    for (int i = 0; i < kRecoveredSkeletonBoneCount; ++i) {
        if (!drawValid[i]) {
            continue;
        }
        const FVector2D &p = screenPoints[i];
        minX = std::min(minX, p.X);
        maxX = std::max(maxX, p.X);
        minY = std::min(minY, p.Y);
        maxY = std::max(maxY, p.Y);

        if (worldPoints[i].Z > highestZ) {
            highestZ = worldPoints[i].Z;
            highestWorld = worldPoints[i];
        }
        if (worldPoints[i].Z < lowestZ) {
            lowestZ = worldPoints[i].Z;
            lowestWorld = worldPoints[i];
        }
    }
    if (minX < maxX && minY < maxY) {
        const float boxW = maxX - minX;
        const float boxH = maxY - minY;
        if (std::isfinite(boxW) && std::isfinite(boxH) &&
            boxH >= 8.0f && boxH <= canvas.Y * 1.25f &&
            boxW >= 4.0f && boxW <= canvas.X * 0.80f) {
            const float padX = std::max(4.0f, boxW * 0.16f);
            const float padTop = std::max(4.0f, boxH * 0.08f);
            const float padBottom = std::max(4.0f, boxH * 0.10f);
            result.boxRect.left = minX - padX;
            result.boxRect.right = maxX + padX;
            result.boxRect.top = minY - padTop;
            result.boxRect.bottom = maxY + padBottom;
            result.hasBox = (result.boxRect.right - result.boxRect.left) >= 6.0f &&
                            (result.boxRect.bottom - result.boxRect.top) >= 8.0f;
        }
    }

    result.hasPose = true;
    if (highestZ > -FLT_MAX && lowestZ < FLT_MAX && highestZ > lowestZ) {
        result.headScreen = WorldToScreen(highestWorld, pov, (int)canvas.X, (int)canvas.Y);
        result.footScreen = WorldToScreen(lowestWorld, pov, (int)canvas.X, (int)canvas.Y);
        const float height = std::fabs(result.footScreen.Y - result.headScreen.Y);
        result.hasHeadFoot = IsScreenPointDrawable(result.headScreen, canvas, 650.0f) &&
                             IsScreenPointDrawable(result.footScreen, canvas, 650.0f) &&
                             height >= 5.0f && height <= 820.0f;
    }

    if (!drawSkeleton || !drawList) {
        return result;
    }

    const ImU32 color = EspSkeletonColor(isAI);
    const ImU32 shadow = IM_COL32(0, 0, 0, 180);
    const float thickness = ESPGetSkeletonThickness() * g_uiScaleFactor.load(std::memory_order_relaxed);

    for (size_t segIndex = 0; segIndex < kRecoveredSkeletonPairCount; ++segIndex) {
        const int aIdx = kRecoveredSkeletonPairs[segIndex][0];
        const int bIdx = kRecoveredSkeletonPairs[segIndex][1];
        if (!segmentValid[segIndex] || !drawValid[aIdx] || !drawValid[bIdx]) {
            continue;
        }

        const float worldLen = getDistance(worldPoints[aIdx], worldPoints[bIdx]);
        if (!std::isfinite(worldLen) || worldLen < 2.0f || worldLen > 280.0f) {
            continue;
        }

        const FVector2D &a = screenPoints[aIdx];
        const FVector2D &b = screenPoints[bIdx];
        const float len = FVector2D::Distance(a, b);
        if (!std::isfinite(len) || len < 1.0f || len > std::max(canvas.X, canvas.Y) * 1.25f) {
            continue;
        }

        drawList->AddLine(ImVec2(a.X + 1.0f, a.Y + 1.0f),
                          ImVec2(b.X + 1.0f, b.Y + 1.0f),
                          shadow,
                          thickness + 1.0f);
        drawList->AddLine(ImVec2(a.X, a.Y), ImVec2(b.X, b.Y), color, thickness);
    }

    if (result.failCode == 0 && !result.hasPose) {
        result.failCode = 299;
    }
    return result;
}

static void DrawStableFixedSkeleton(ESPDrawList *drawList, const SkeletonDrawResult &pose, bool isAI) {
    if (!drawList || !pose.hasPose || pose.fixedValidCount < 4) {
        return;
    }

    const ImU32 color = EspSkeletonColor(isAI);
    const ImU32 shadow = IM_COL32(0, 0, 0, 180);
    const float thickness = ESPGetSkeletonThickness() * g_uiScaleFactor.load(std::memory_order_relaxed);
    for (size_t segIndex = 0; segIndex < kRecoveredSkeletonPairCount; ++segIndex) {
        const int aIdx = kRecoveredSkeletonPairs[segIndex][0];
        const int bIdx = kRecoveredSkeletonPairs[segIndex][1];
        if (!pose.fixedSegmentValid[segIndex] || !pose.fixedValid[aIdx] || !pose.fixedValid[bIdx]) {
            continue;
        }
        const FVector2D &a = pose.fixedScreenPoints[aIdx];
        const FVector2D &b = pose.fixedScreenPoints[bIdx];
        const float len = FVector2D::Distance(a, b);
        const float maxLen = std::max(gEspRenderDisplaySize.x,
                                      gEspRenderDisplaySize.y) * 1.25f;
        if (!std::isfinite(len) || len < 1.0f || len > maxLen) {
            continue;
        }
        drawList->AddLine(ImVec2(a.X + 1.0f, a.Y + 1.0f), ImVec2(b.X + 1.0f, b.Y + 1.0f), shadow, thickness + 1.0f);
        drawList->AddLine(ImVec2(a.X, a.Y), ImVec2(b.X, b.Y), color, thickness);
    }
}

static inline bool SkeletonPoseHasFixedSegments(const SkeletonDrawResult &pose) {
    if (!pose.hasPose || pose.fixedValidCount < 4) {
        return false;
    }
    for (uint8_t valid : pose.fixedSegmentValid) {
        if (valid) {
            return true;
        }
    }
    return false;
}

static inline bool SkeletonPoseHasDrawableSegments(const SkeletonDrawResult &pose) {
    return pose.drewDynamic || SkeletonPoseHasFixedSegments(pose);
}

static inline bool ReadMeshBoneTree(uint64_t mesh, TArrayView64 &outBoneTree) {
    outBoneTree = {};
    if (!IS_VALID_UVA(mesh)) {
        return false;
    }

    const uint64_t skeletalMesh = Read<uint64_t>(mesh + DFMOffsets::USkinnedMeshComponent::SkeletalMesh);
    if (!IS_VALID_UVA(skeletalMesh)) {
        return false;
    }

    const uint64_t skeleton = Read<uint64_t>(skeletalMesh + DFMOffsets::USkeletalMesh::Skeleton);
    if (!IS_VALID_UVA(skeleton)) {
        return false;
    }

    return ReadTArrayView(skeleton + DFMOffsets::USkeleton::BoneTree, outBoneTree, 4096);
}

static bool DrawDynamicSdkSkeletonFromTransforms(ESPDrawList *drawList,
                                                 uint64_t baseAddress,
                                                 uint64_t mesh,
                                                 const TArrayView64 &transforms,
                                                 const TArrayView64 &boneTree,
                                                 bool transformsAreLocalBoneSpace,
                                                 const FVector3D &actorLocation,
                                                 const FMinimalViewInfo &pov,
                                                 const FVector2D &canvas,
                                                 bool isAI)
{
    if (!drawList ||
        !IS_VALID_UVA(mesh) ||
        !IS_VALID_UVA(transforms.data) ||
        transforms.count <= 0 ||
        !IS_VALID_UVA(boneTree.data) ||
        boneTree.count <= 1) {
        return false;
    }

    const uint64_t skeletalMesh = Read<uint64_t>(mesh + DFMOffsets::USkinnedMeshComponent::SkeletalMesh);
    const int boneCount = std::min<int>(std::min(transforms.count, boneTree.count), 256);
    const BoneLayout *layout = ResolveBoneLayout(baseAddress,
                                                 skeletalMesh,
                                                 boneTree.data,
                                                 boneCount,
                                                 boneTree.count);
    if (!layout || layout->segments.empty() || layout->usedIndices.empty()) {
        return false;
    }

    TransformBlock componentTransform{};
    if(!ReadComponentTransform(mesh, componentTransform))return false;
    const D3DXMATRIX componentMatrix = TransformToMatrix(componentTransform);
    const FVector3D meshComponentOrigin(componentMatrix._41, componentMatrix._42, componentMatrix._43);
    const FVector3D meshActorAnchorOffset(actorLocation.X - meshComponentOrigin.X,
                                          actorLocation.Y - meshComponentOrigin.Y,
                                          0.0f);
    const bool canApplyActorAnchor = IsFiniteVector(meshComponentOrigin) &&
                                     std::isfinite(meshActorAnchorOffset.X) &&
                                     std::isfinite(meshActorAnchorOffset.Y) &&
                                     std::fabs(meshActorAnchorOffset.X) < 10000.0f &&
                                     std::fabs(meshActorAnchorOffset.Y) < 10000.0f;
    const float meshZCorrection = -kCharacterFootOffsetZ;
    const bool mirrorY = kSkeletonMirrorY;

    std::vector<FVector3D> worldPoints(boneCount);
    std::vector<FVector2D> screenPoints(boneCount);
    std::vector<uint8_t> valid(boneCount, 0);
    const FVector2D actorScreenCenter = WorldToScreen(actorLocation, pov, (int)canvas.X, (int)canvas.Y);
    const bool canMirrorScreenX = kSkeletonScreenMirrorX && IsFinitePoint(actorScreenCenter);

    int validPointCount = 0;
    for (uint16_t boneIndex : layout->usedIndices) {
        if (boneIndex >= boneCount) {
            continue;
        }

        FVector3D boneWorld;
        if (transformsAreLocalBoneSpace) {
            if (!ComposeBoneSpaceToWorld(transforms.data,
                                         transforms.count,
                                         boneTree,
                                         boneIndex,
                                         componentMatrix,
                                         boneWorld,
                                         mirrorY)) {
                continue;
            }
            if (IsFiniteVector(boneWorld)) {
                boneWorld.Z += meshZCorrection;
            }
        } else {
            const TransformBlock boneTransform = Read<TransformBlock>(
                transforms.data + static_cast<uint64_t>(boneIndex) * sizeof(TransformBlock));
            boneWorld = ProjectFixedBoneWorld(mirrorY ? MirrorTransformY(boneTransform) : boneTransform,
                                             componentMatrix,
                                             actorLocation,
                                             meshZCorrection);
        }

        if (!IsFiniteVector(boneWorld)) {
            continue;
        }
        ApplyActorAnchorIfNeeded(boneWorld, actorLocation, meshActorAnchorOffset, canApplyActorAnchor);

        const float boneDistance = getDistance(boneWorld, actorLocation);
        if (!std::isfinite(boneDistance) || boneDistance > 2200.0f) {
            continue;
        }

        FVector2D boneScreen = WorldToScreen(boneWorld, pov, (int)canvas.X, (int)canvas.Y);
        if (canMirrorScreenX) {
            boneScreen.X = actorScreenCenter.X * 2.0f - boneScreen.X;
        }
        if (!IsScreenPointDrawable(boneScreen, canvas, 650.0f)) {
            continue;
        }

        worldPoints[boneIndex] = boneWorld;
        screenPoints[boneIndex] = boneScreen;
        valid[boneIndex] = 1;
        ++validPointCount;
    }

    if (validPointCount < 4) {
        return false;
    }

    const ImU32 color = EspSkeletonColor(isAI);
    const ImU32 shadow = IM_COL32(0, 0, 0, 180);
    const float thickness = ESPGetSkeletonThickness() * g_uiScaleFactor.load(std::memory_order_relaxed);
    int drawnSegments = 0;

    for (const BoneSegment &seg : layout->segments) {
        if (seg.child >= boneCount || seg.parent >= boneCount ||
            !valid[seg.child] || !valid[seg.parent]) {
            continue;
        }

        const float worldLen = getDistance(worldPoints[seg.child], worldPoints[seg.parent]);
        if (!std::isfinite(worldLen) || worldLen < 1.5f || worldLen > 280.0f) {
            continue;
        }

        const FVector2D &a = screenPoints[seg.child];
        const FVector2D &b = screenPoints[seg.parent];
        const float screenLen = FVector2D::Distance(a, b);
        const float maxScreenLen = std::max(canvas.X, canvas.Y) * 1.25f;
        if (!std::isfinite(screenLen) || screenLen < 1.0f || screenLen > maxScreenLen) {
            continue;
        }

        drawList->AddLine(ImVec2(a.X + 1.0f, a.Y + 1.0f),
                          ImVec2(b.X + 1.0f, b.Y + 1.0f),
                          shadow,
                          thickness + 1.0f);
        drawList->AddLine(ImVec2(a.X, a.Y), ImVec2(b.X, b.Y), color, thickness);
        ++drawnSegments;
    }

    return drawnSegments >= 3;
}

static SkeletonDrawResult DrawSdkSkeleton(ESPDrawList *drawList,
                                          uint64_t character,
                                          uint64_t baseAddress,
                                          const FVector3D &actorLocation,
                                          const FMinimalViewInfo &pov,
                                          const FVector2D &canvas,
                                          bool isAI,
                                          bool drawSkeleton)
{
    SkeletonDrawResult result;
    (void)baseAddress;
    (void)actorLocation;

    if (!IS_VALID_UVA(character)) {
        result.failCode = 201;
        return result;
    }

    const uint64_t mesh = Read<uint64_t>(character + DFMOffsets::ACharacter::Mesh);
    if (!IS_VALID_UVA(mesh)) {
        result.failCode = 202;
        return result;
    }

    TArrayView64 componentSpaceTransforms;
    if (!ReadRecoveredBoneTransforms(mesh, componentSpaceTransforms)) {
        result.failCode = 205;
        return result;
    }
    if (componentSpaceTransforms.count <= 64) {
        result.failCode = 205;
        return result;
    }

    TransformBlock componentTransform{};
    if(!ReadComponentTransform(mesh, componentTransform))return result;
    const D3DXMATRIX componentMatrix = TransformToMatrix(componentTransform);

    std::array<FVector3D, kRecoveredSkeletonBoneCount> worldPoints{};
    std::array<FVector2D, kRecoveredSkeletonBoneCount> screenPoints{};
    std::array<uint8_t, kRecoveredSkeletonBoneCount> valid{};

    int validCount = 0;
    float highestZ = -FLT_MAX;
    float lowestZ = FLT_MAX;
    FVector3D highestWorld;
    FVector3D lowestWorld;

    for (int i = 0; i < kRecoveredSkeletonBoneCount; ++i) {
        const int boneId = kRecoveredSkeletonBoneIds[i];
        if (boneId < 0 || boneId >= componentSpaceTransforms.count) {
            continue;
        }

        const TransformBlock boneTransform = Read<TransformBlock>(
            componentSpaceTransforms.data + static_cast<uint64_t>(boneId) * sizeof(TransformBlock));
        const FVector3D boneWorld = ProjectBoneToWorld(boneTransform, componentMatrix);
        if (!IsFiniteVector(boneWorld)) {
            continue;
        }

        const FVector2D boneScreen = WorldToScreen(boneWorld, pov, (int)canvas.X, (int)canvas.Y);
        if (!IsScreenPointDrawable(boneScreen, canvas, 650.0f)) {
            continue;
        }

        worldPoints[i] = boneWorld;
        screenPoints[i] = boneScreen;
        valid[i] = 1;
        ++validCount;

        if (boneWorld.Z > highestZ) {
            highestZ = boneWorld.Z;
            highestWorld = boneWorld;
        }
        if (boneWorld.Z < lowestZ) {
            lowestZ = boneWorld.Z;
            lowestWorld = boneWorld;
        }
    }

    if (validCount < 4) {
        result.failCode = 102;
        return result;
    }

    std::array<uint8_t, kRecoveredSkeletonPairCount> segmentValid{};
    std::array<uint8_t, kRecoveredSkeletonBoneCount> drawValid{};
    int drawValidCount = 0;
    for (size_t segIndex = 0; segIndex < kRecoveredSkeletonPairCount; ++segIndex) {
        const int aIdx = kRecoveredSkeletonPairs[segIndex][0];
        const int bIdx = kRecoveredSkeletonPairs[segIndex][1];
        if (!valid[aIdx] || !valid[bIdx]) {
            continue;
        }
        const FVector2D &a = screenPoints[aIdx];
        const FVector2D &b = screenPoints[bIdx];
        const float screenLen = FVector2D::Distance(a, b);
        if (!std::isfinite(screenLen) || screenLen < 1.0f ||
            screenLen > std::max(canvas.X, canvas.Y) * 1.25f) {
            continue;
        }
        segmentValid[segIndex] = 1;
        if (!drawValid[aIdx]) {
            drawValid[aIdx] = 1;
            ++drawValidCount;
        }
        if (!drawValid[bIdx]) {
            drawValid[bIdx] = 1;
            ++drawValidCount;
        }
    }

    if (drawValidCount < 4) {
        result.failCode = 103;
        return result;
    }

    result.hasPose = true;
    result.fixedScreenPoints = screenPoints;
    result.fixedValid = drawValid;
    result.fixedSegmentValid = segmentValid;
    result.fixedValidCount = drawValidCount;

    if (highestZ > -FLT_MAX && lowestZ < FLT_MAX && highestZ > lowestZ) {
        result.headScreen = WorldToScreen(highestWorld, pov, (int)canvas.X, (int)canvas.Y);
        result.footScreen = WorldToScreen(lowestWorld, pov, (int)canvas.X, (int)canvas.Y);
        result.hasHeadFoot = IsScreenPointDrawable(result.headScreen, canvas, 650.0f) &&
                             IsScreenPointDrawable(result.footScreen, canvas, 650.0f);
    }

    if (!drawSkeleton || !drawList) {
        return result;
    }

    const ImU32 color = EspSkeletonColor(isAI);
    const ImU32 shadow = IM_COL32(0, 0, 0, 180);
    const float thickness = ESPGetSkeletonThickness() * g_uiScaleFactor.load(std::memory_order_relaxed);

    for (size_t segIndex = 0; segIndex < kRecoveredSkeletonPairCount; ++segIndex) {
        const int aIdx = kRecoveredSkeletonPairs[segIndex][0];
        const int bIdx = kRecoveredSkeletonPairs[segIndex][1];
        if (!segmentValid[segIndex] || !drawValid[aIdx] || !drawValid[bIdx]) {
            continue;
        }
        const FVector2D &a = screenPoints[aIdx];
        const FVector2D &b = screenPoints[bIdx];
        drawList->AddLine(ImVec2(a.X + 1.0f, a.Y + 1.0f),
                          ImVec2(b.X + 1.0f, b.Y + 1.0f),
                          shadow,
                          thickness + 1.0f);
        drawList->AddLine(ImVec2(a.X, a.Y), ImVec2(b.X, b.Y), color, thickness);
    }
    return result;
}

static inline int32_t ReadTeamId(uint64_t character) {
    if (!IS_VALID_UVA(character)) {
        return 0;
    }

    const uint64_t teamComp = Read<uint64_t>(character + DFMOffsets::AGPCharacterBase::TeamComp);
    if (IS_VALID_UVA(teamComp)) {
        const int32_t teamId = Read<int32_t>(teamComp + DFMOffsets::UGPTeamComponent::TeamID);
        if (teamId > 0 && teamId < 10000) {
            return teamId;
        }
    }

    const uint64_t playerState = Read<uint64_t>(character + DFMOffsets::APawn::PlayerState);
    if (IS_VALID_UVA(playerState)) {
        const int32_t teamId = Read<int32_t>(playerState + DFMOffsets::AGPPlayerState::TeamID);
        if (teamId > 0 && teamId < 10000) {
            return teamId;
        }
    }

    return 0;
}

static inline bool IsCharacterDead(uint64_t character) {
    return Read<uint8_t>(character + DFMOffsets::AGPCharacterBase::LastIsDead) != 0;
}

static inline uint8_t ReadSDKBoolByte(uint64_t object, uint64_t offset) {
    if (!IS_VALID_UVA(object)) {
        return 0;
    }
    return Read<uint8_t>(object + offset);
}

static inline bool ReadReplicatedBool(uint64_t object, uint64_t offset) {
    // UEDump prints these as bitfields with Mask(0); in runtime the byte may be 1 or another non-zero bit.
    return ReadSDKBoolByte(object, offset) != 0;
}

static inline bool ReadPackedBool(uint64_t object, uint64_t offset, uint8_t mask) {
    if (!IS_VALID_UVA(object)) {
        return false;
    }
    return (Read<uint8_t>(object + offset) & mask) != 0;
}

static inline bool IsDeltaAIControllerClassName(const std::string &className) {
    const std::string lower = LowerCopy(className);
    return lower.find("dfmai") != std::string::npos ||
           lower.find("gpai") != std::string::npos ||
           lower.find("ailab") != std::string::npos ||
           lower.find("pvpaicontroller") != std::string::npos ||
           lower.find("fakeai") != std::string::npos ||
           lower.find("ai_controller") != std::string::npos;
}

static inline bool IsAIControllerClassName(const std::string &className) {
    const std::string lower = LowerCopy(className);
    return lower.find("aicontroller") != std::string::npos ||
           IsDeltaAIControllerClassName(className);
}

static inline bool IsAICharacterClassName(const std::string &className) {
    const std::string lower = LowerCopy(className);
    return lower.find("aicharacter") != std::string::npos ||
           lower.find("dfmaicharacter") != std::string::npos ||
           lower.find("dfmnpccharacter") != std::string::npos ||
           lower.find("npccharacter") != std::string::npos ||
           lower.find("virtualaicharacter") != std::string::npos ||
           lower.find("sharkcharacter") != std::string::npos ||
           lower.find("animalcharacter") != std::string::npos ||
           lower.find("botcharacter") != std::string::npos;
}

static inline bool IsAIPlayerStateClassName(const std::string &className) {
    const std::string lower = LowerCopy(className);
    return lower.find("aiplayerstate") != std::string::npos ||
           lower.find("botplayerstate") != std::string::npos ||
           lower.find("npcplayerstate") != std::string::npos ||
           lower.find("dfmaiplayerstate") != std::string::npos;
}

static inline bool ClassChainMatches(uint64_t cls, uint64_t baseAddress, bool (*predicate)(const std::string &)) {
    cls = CanonicalObjectPointer(cls);
    uint64_t previous = 0;
    for (int depth = 0; depth < 12 && IS_VALID_UVA(cls) && cls != previous; ++depth) {
        const std::string name = ResolveObjectName(cls, baseAddress);
        if (!name.empty() && predicate(name)) {
            return true;
        }

        previous = cls;
        cls = CanonicalObjectPointer(
            Read<uint64_t>(cls + DFMOffsets::UStruct::SuperStruct));
    }
    return false;
}

static inline bool ObjectClassChainMatches(uint64_t object, uint64_t baseAddress, bool (*predicate)(const std::string &)) {
    if (!IS_VALID_UVA(object)) {
        return false;
    }

    const uint64_t cls = CanonicalObjectPointer(
        Read<uint64_t>(object + DFMOffsets::UObject::ClassPrivate));
    return ClassChainMatches(cls, baseAddress, predicate);
}

struct JuesheCharacterIdentity {
    dfmreader::ClassResult classResult=dfmreader::ClassResult::Unknown;
    bool structure=false;
    bool IsCharacter() const { return classResult==dfmreader::ClassResult::Character || structure; }
};
static JuesheCharacterIdentity JuesheIdentifyCharacter(uint64_t actor,uint64_t baseAddress,uint64_t world,double now) {
    struct ClassEntry { dfmreader::ClassResult result; double until; };
    struct ActorEntry { uint64_t cls; bool structure; double until; };
    static std::mutex mutex;
    static uint64_t cachedGeneration=0,cachedWorld=0,cachedBase=0;
    static std::unordered_map<uint64_t,ClassEntry> classes;
    static std::unordered_map<uint64_t,ActorEntry> structures;
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    uint64_t cls=0;
    if (!dfmreader::Ptr(read,actor+DFMOffsets::UObject::ClassPrivate,cls)) return {};
    std::lock_guard<std::mutex> lock(mutex);
    const uint64_t generation=DSTargetGetGeneration();
    if (generation!=cachedGeneration || world!=cachedWorld || baseAddress!=cachedBase) {
        classes.clear(); structures.clear();
        cachedGeneration=generation;cachedWorld=world;cachedBase=baseAddress;
    }
    if (classes.size()>8192) classes.clear();
    if (structures.size()>8192) structures.clear();
    auto found=classes.find(cls);
    JuesheCharacterIdentity result;
    if (found!=classes.end() && now<found->second.until) result.classResult=found->second.result;
    else {
        auto resolve=[&](uint64_t object){return ResolveObjectName(object,baseAddress);};
        result.classResult=dfmreader::CharacterClass(read,cls,resolve);
        classes[cls]={result.classResult,now+(result.classResult==dfmreader::ClassResult::Unknown?0.25:2.0)};
    }
    if (result.classResult==dfmreader::ClassResult::Unknown) {
        auto previous=structures.find(actor);
        if (previous!=structures.end() && previous->second.cls==cls && now<previous->second.until)
            result.structure=previous->second.structure;
        else {
            result.structure=dfmreader::CharacterStructure(read,actor);
            structures[actor]={cls,result.structure,now+0.5};
        }
    }
    return result;
}

enum class JuesheContainerClassKind : uint8_t {
    None = 0,
    PickupContainer,
    OpenBox,
    DeadBody,
    SingleItemContainer,
    InteractorContainer,
};

// Resolve the SDK class once per UClass.  Actor+0x150 is NetUpdateFrequency in
// the current dump and must never be used as a container/death-box type id.
static JuesheContainerClassKind JuesheContainerClassForActor(
    uint64_t actor,
    uint64_t baseAddress) {
    if (!IS_VALID_UVA(actor)) {
        return JuesheContainerClassKind::None;
    }

    const uint64_t actorClass = CanonicalObjectPointer(
        Read<uint64_t>(actor + DFMOffsets::UObject::ClassPrivate));
    if (!IS_VALID_UVA(actorClass)) {
        return JuesheContainerClassKind::None;
    }

    static thread_local uint64_t cachedBaseAddress = 0, cachedGeneration = 0;
    static thread_local std::unordered_map<uint64_t, JuesheContainerClassKind>
        classCache;
    const uint64_t generation = DSTargetGetGeneration();
    if (cachedBaseAddress != baseAddress || cachedGeneration != generation) {
        cachedBaseAddress = baseAddress;
        cachedGeneration = generation;
        classCache.clear();
    }
    const auto cached = classCache.find(actorClass);
    if (cached != classCache.end()) {
        return cached->second;
    }

    bool isPickupContainer = false;
    bool isOpenBox = false;
    bool isDeadBody = false;
    bool isSingleItemContainer = false;
    bool isInteractorBase = false;
    bool completeClassNames = true;
    uint64_t cls = actorClass;
    uint64_t previous = 0;
    for (int depth = 0;
         depth < 16 && IS_VALID_UVA(cls) && cls != previous;
         ++depth) {
        const std::string lower = LowerCopy(ResolveObjectName(cls, baseAddress));
        if (!lower.empty()) {
            if (lower.find("inventorypickup_deadbody") != std::string::npos ||
                lower.find("inventorypickup_jailbreakdeadbody") != std::string::npos) {
                isDeadBody = true;
            } else if (lower.find("inventorypickup_openbox") != std::string::npos) {
                isOpenBox = true;
            } else if (lower.find("inventorypickup_container") != std::string::npos) {
                isPickupContainer = true;
            }
            if (lower.find("interactor_singleitemcontainer") != std::string::npos) {
                isSingleItemContainer = true;
            }
            if (lower == "interactorbase" || lower == "interactorbaseproxy") {
                isInteractorBase = true;
            }
        }
        if (lower.empty()) completeClassNames = false;
        previous = cls;
        uint64_t parent = 0;
        if (!DSReadTargetValue(cls + DFMOffsets::UStruct::SuperStruct, parent)) {
            completeClassNames = false;
            break;
        }
        cls = CanonicalObjectPointer(parent);
    }
    completeClassNames = completeClassNames && cls == 0;

    JuesheContainerClassKind result = JuesheContainerClassKind::None;
    if (isDeadBody) {
        result = JuesheContainerClassKind::DeadBody;
    } else if (isOpenBox) {
        result = JuesheContainerClassKind::OpenBox;
    } else if (isPickupContainer) {
        result = JuesheContainerClassKind::PickupContainer;
    } else if (isSingleItemContainer) {
        result = JuesheContainerClassKind::SingleItemContainer;
    } else if (isInteractorBase) {
        result = JuesheContainerClassKind::InteractorContainer;
    }

    if (classCache.size() > 4096) {
        classCache.clear();
    }
    // Cache negative results only after the complete named superclass chain.
    if (result != JuesheContainerClassKind::None || completeClassNames) {
        classCache.emplace(actorClass, result);
    }
    return result;
}


static inline bool IsCharacterBlsAI(uint64_t character) {
    return IS_VALID_UVA(character) && (
        ReadSDKBoolByte(character,DFMOffsets::AGPCharacterBase::bIsAILab)!=0 ||
        ReadSDKBoolByte(character,DFMOffsets::AGPCharacterBase::bIsPlayerAI)!=0 ||
        ReadSDKBoolByte(character,DFMOffsets::AGPCharacterBase::bIsPlayerAI_SOL)!=0);
}

static inline bool IsAIPlayerState(uint64_t playerState) {
    if (!IS_VALID_UVA(playerState)) return false;
    return ReadSDKBoolByte(playerState, DFMOffsets::AGPPlayerState::bIsPlayerAI) != 0 ||
           ReadSDKBoolByte(playerState, DFMOffsets::AGPPlayerState::bIsAILabAI) != 0;
}

static inline bool IsLinkedDFMAIController(uint64_t controller, uint64_t character) {
    if (!IS_VALID_UVA(controller) || !IS_VALID_UVA(character)) {
        return false;
    }

    const uint64_t aiCharacter = Read<uint64_t>(controller + DFMOffsets::ADFMAIController::DFMAICharacter);
    if (aiCharacter == character) {
        return true;
    }

    const uint64_t dfmCharacter = Read<uint64_t>(controller + DFMOffsets::ADFMAIController::DFMCharacter);
    const uint64_t pawn = Read<uint64_t>(controller + DFMOffsets::AController::Pawn);
    return dfmCharacter == character && pawn == character;
}

static inline bool IsAICharacter(uint64_t character, uint64_t baseAddress) {
    const uint64_t blackboard = Read<uint64_t>(character + DFMOffsets::AGPCharacterBase::Blackboard);
    if (IS_VALID_UVA(blackboard) &&
        ReadSDKBoolByte(blackboard, DFMOffsets::UGPBlackboardComponent::IsAI) != 0) {
        return true;
    }

    if (IsCharacterBlsAI(character)) {
        return true;
    }

    const uint64_t controller = Read<uint64_t>(character + DFMOffsets::APawn::Controller);
    if (IsLinkedDFMAIController(controller, character) ||
        ObjectClassChainMatches(controller, baseAddress, IsAIControllerClassName)) {
        return true;
    }

    const uint64_t playerState = Read<uint64_t>(character + DFMOffsets::APawn::PlayerState);
    if (IsAIPlayerState(playerState) ||
        ObjectClassChainMatches(playerState, baseAddress, IsAIPlayerStateClassName) ||
        ObjectClassChainMatches(character, baseAddress, IsAICharacterClassName)) {
        return true;
    }

    return false;
}

static inline bool JuesheIsAICharacterCached(uint64_t character,
                                             uint64_t baseAddress,
                                             double now) {
    {
        std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
        auto cachedIt = gJuesheAIClassificationCache.find(character);
        if (cachedIt != gJuesheAIClassificationCache.end() &&
            std::isfinite(now) &&
            (now - cachedIt->second.timestamp) <=
                kJuesheAIClassificationTtlSeconds) {
            return cachedIt->second.isAI;
        }
    }

    const bool isAI = IsAICharacter(character, baseAddress);
    {
        std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
        gJuesheAIClassificationCache[character] = {isAI, now};
    }
    return isAI;
}

static inline bool IsAIByPlayerName(const std::string &playerName) {
    // Bots in this build have no replicated player name; real players do.
    if (playerName.empty()) return true;
    const std::string lower = LowerCopy(playerName);
    return lower == "ai" || lower == "npc" ||
           lower.find("bot") != std::string::npos ||
           lower.find("robot") != std::string::npos ||
           lower.find("training") != std::string::npos;
}

static inline bool IsValidHealthValue(float value) {
    return std::isfinite(value) && value >= 0.0f && value < 10000.0f;
}

static inline bool IsValidMaxHealthValue(float value) {
    return std::isfinite(value) && value > 0.0f && value < 10000.0f;
}

static inline bool ReadCharacterHealth(uint64_t character, float &currentHealth, float &maxHealth) {
    currentHealth = -1.0f;
    maxHealth = -1.0f;

    if (!IS_VALID_UVA(character)) {
        return false;
    }

    const uint64_t healthComp = Read<uint64_t>(character + DFMOffsets::AGPCharacterBase::HealthComp);
    if (!IS_VALID_UVA(healthComp)) {
        return false;
    }

    const uint64_t healthSet = Read<uint64_t>(healthComp + DFMOffsets::UGPHealthDataComponent::HealthSet);
    if (IS_VALID_UVA(healthSet)) {
        const uint64_t healthAttr = healthSet + DFMOffsets::UGPAttributeSetHealth::Health;
        const uint64_t maxHealthAttr = healthSet + DFMOffsets::UGPAttributeSetHealth::MaxHealth;

        currentHealth = Read<float>(healthAttr + DFMOffsets::FGPGameplayAttributeData::CurrentValue);
        if (!IsValidHealthValue(currentHealth)) {
            currentHealth = Read<float>(healthAttr + DFMOffsets::FGPGameplayAttributeData::BaseValue);
        }

        maxHealth = Read<float>(maxHealthAttr + DFMOffsets::FGPGameplayAttributeData::CurrentValue);
        if (!IsValidMaxHealthValue(maxHealth)) {
            maxHealth = Read<float>(maxHealthAttr + DFMOffsets::FGPGameplayAttributeData::BaseValue);
        }
    }

    if (!IsValidMaxHealthValue(maxHealth)) {
        maxHealth = Read<float>(healthComp + DFMOffsets::UGPHealthDataComponent::HealthMAX);
    }
    if (!IsValidHealthValue(currentHealth) || !IsValidMaxHealthValue(maxHealth)) {
        return false;
    }

    currentHealth = std::max(0.0f, std::min(currentHealth, maxHealth));
    return true;
}

static void DrawWideSegmentedHealthBar(ESPDrawList *drawList,
                                       float boxLeft,
                                       float boxRight,
                                       float boxTop,
                                       float percent,
                                       ImU32 fillColor)
{
    if (!drawList) return;

    const float scale = g_uiScaleFactor.load(std::memory_order_relaxed);
    const float barWidth = 96.0f * scale;
    const float barHeight = 8.0f * scale;
    const float barGap = 4.0f * scale;
    const float barCenterX = (boxLeft + boxRight) * 0.5f;
    const float barLeft = barCenterX - barWidth * 0.5f;
    const float barRight = barCenterX + barWidth * 0.5f;
    const float barTop = boxTop - barHeight - barGap;
    const float barBottom = barTop + barHeight;
    const float inset = std::max(0.75f, 0.85f * scale);
    const float innerLeft = barLeft + inset;
    const float innerRight = barRight - inset;
    const float innerTop = barTop + inset;
    const float innerBottom = barBottom - inset;
    const float clampedPercent = std::max(0.0f, std::min(percent, 1.0f));

    drawList->AddRectFilled(ImVec2(barLeft, barTop),
                            ImVec2(barRight, barBottom),
                            IM_COL32(12, 13, 16, 215),
                            1.0f * scale);
    if (clampedPercent > 0.0f && innerRight > innerLeft && innerBottom > innerTop) {
        const float fillRight = innerLeft + (innerRight - innerLeft) * clampedPercent;
        drawList->AddRectFilled(ImVec2(innerLeft, innerTop),
                                ImVec2(fillRight, innerBottom),
                                fillColor,
                                0.65f * scale);
    }

    const float separatorThickness = std::max(1.0f, 1.15f * scale);
    const ImU32 separatorColor = IM_COL32(5, 6, 8, 235);
    for (int segment = 1; segment < 3; ++segment) {
        const float separatorX = barLeft + barWidth * ((float)segment / 3.0f);
        drawList->AddLine(ImVec2(separatorX, barTop + inset),
                          ImVec2(separatorX, barBottom - inset),
                          separatorColor,
                          separatorThickness);
    }
    drawList->AddRect(ImVec2(barLeft, barTop),
                      ImVec2(barRight, barBottom),
                      IM_COL32(0, 0, 0, 235),
                      1.0f * scale,
                      0,
                      std::max(1.0f, 1.0f * scale));
}

static bool DrawSimpleBoxAndHealth(ESPDrawList *drawList,
                                   const FVector2D &headScreen,
                                   const FVector2D &footScreen,
                                   const FVector2D &canvas,
                                   bool isAI,
                                   float currentHealth,
                                   float maxHealth,
                                   bool drawBox,
                                   bool drawHealth,
                                   const EspBoxRect *sdkBoxRect,
                                   EspBoxRect *outRect)
{
    if (!drawList) {
        return false;
    }

    float left = 0.0f;
    float right = 0.0f;
    float top = 0.0f;
    float bottom = 0.0f;

    if (sdkBoxRect) {
        left = sdkBoxRect->left;
        right = sdkBoxRect->right;
        top = sdkBoxRect->top;
        bottom = sdkBoxRect->bottom;
    } else {
        if (!IsFinitePoint(headScreen) || !IsFinitePoint(footScreen)) {
            return false;
        }
        top = std::min(headScreen.Y, footScreen.Y);
        bottom = std::max(headScreen.Y, footScreen.Y);
        const float height = bottom - top;
        if (!std::isfinite(height) || height < 5.0f) {
            return false;
        }
        const float width = height / 2.5f;
        const float centerX = (headScreen.X + footScreen.X) * 0.5f;
        left = centerX - width * 0.5f;
        right = centerX + width * 0.5f;
    }

    if (right < left) std::swap(right, left);
    if (bottom < top) std::swap(bottom, top);
    const float height = bottom - top;
    const float width = right - left;
    if (height < 5.0f || height > 820.0f || width < 4.0f || width > canvas.X * 0.8f) {
        return false;
    }

    const float margin = 100.0f;
    if (right < -margin || left > canvas.X + margin || bottom < -margin || top > canvas.Y + margin) {
        return false;
    }

    if (outRect) {
        outRect->left = left;
        outRect->top = top;
        outRect->right = right;
        outRect->bottom = bottom;
    }

    if (drawBox) {
        DrawEspCornerBox(drawList,
                         EspBoxRect{left, top, right, bottom},
                         EspActorColor(isAI),
                         ESPGetBoxThickness() * g_uiScaleFactor.load(std::memory_order_relaxed),
                         true);
    }

    if (drawHealth && currentHealth >= 0.0f && maxHealth > 0.0f) {
        const float percent = std::max(0.0f, std::min(currentHealth / maxHealth, 1.0f));
        const ImU32 hpColor = percent > 0.60f
            ? IM_COL32(88, 255, 96, 235)
            : (percent > 0.30f ? IM_COL32(255, 206, 64, 235) : IM_COL32(255, 70, 70, 235));
        DrawWideSegmentedHealthBar(drawList, left, right, top, percent, hpColor);
    }

    return true;
}

static void DrawOutlinedText(ESPDrawList *drawList, const char *text, ImVec2 pos, ImU32 color, float fontSize, bool centered) {
    if (!drawList || !text || !text[0]) {
        return;
    }

    ImFont *font = gEspRenderFont;
    if (!font) return;

    ImVec2 drawPos = pos;
    if (centered) {
        const ImVec2 textSize = font->CalcTextSizeA(fontSize, FLT_MAX, 0.0f, text);
        drawPos.x -= textSize.x * 0.5f;
    }

    const ImU32 outlineColor = IM_COL32(0, 0, 0, 190);
    drawList->AddText(font,
                      fontSize,
                      ImVec2(drawPos.x + 1.0f, drawPos.y + 1.0f),
                      outlineColor,
                      text);
    drawList->AddText(font, fontSize, drawPos, color, text);
}


#pragma mark - 娓告垙鏁版嵁


static inline float ScaleUI(float libbase) {
    return libbase * g_uiScaleFactor.load(std::memory_order_relaxed);
}

static inline ImVec2 EdgePointForDirection(ImVec2 dir, const FVector2D &canvas, float margin) {
    const ImVec2 center(canvas.X * 0.5f, canvas.Y * 0.5f);
    const float halfW = std::max(1.0f, canvas.X * 0.5f - margin);
    const float halfH = std::max(1.0f, canvas.Y * 0.5f - margin);

    if (std::fabs(dir.x) < 0.001f && std::fabs(dir.y) < 0.001f) {
        dir = ImVec2(0.0f, 1.0f);
    }

    const float tx = (std::fabs(dir.x) > 0.001f) ? (halfW / std::fabs(dir.x)) : FLT_MAX;
    const float ty = (std::fabs(dir.y) > 0.001f) ? (halfH / std::fabs(dir.y)) : FLT_MAX;
    const float t = std::min(tx, ty);

    return ImVec2(center.x + dir.x * t, center.y + dir.y * t);
}

static inline bool BuildOffscreenDirection(const FVector3D &worldLocation,
                                           const FMinimalViewInfo &pov,
                                           const FVector2D &screenPoint,
                                           const FVector2D &canvas,
                                           ImVec2 &outDirection)
{
    if (!std::isfinite(worldLocation.X) || !std::isfinite(worldLocation.Y) || !std::isfinite(worldLocation.Z)) {
        return false;
    }

    FMatrix viewMatrix = RotatorToMatrix(pov.Rotation);
    FVector3D camForward(viewMatrix[0][0], viewMatrix[0][1], viewMatrix[0][2]);
    FVector3D camRight(viewMatrix[1][0], viewMatrix[1][1], viewMatrix[1][2]);
    FVector3D camUp(viewMatrix[2][0], viewMatrix[2][1], viewMatrix[2][2]);
    FVector3D delta = worldLocation - pov.Location;

    const float forward = Dot(delta, camForward);
    const float right = Dot(delta, camRight);
    const float up = Dot(delta, camUp);
    const ImVec2 center(canvas.X * 0.5f, canvas.Y * 0.5f);

    if (forward > 1.0f && std::isfinite(screenPoint.X) && std::isfinite(screenPoint.Y)) {
        outDirection = ImVec2(screenPoint.X - center.x, screenPoint.Y - center.y);
    } else {
        // Behind-camera points are not reliable after ordinary W2S clamps Z.
        // Use camera-space side/elevation so the ball still points to the
        // nearest screen edge; directly-behind enemies go to the bottom edge.
        outDirection = ImVec2(right, -up);
        if (std::fabs(outDirection.x) < 1.0f && std::fabs(outDirection.y) < 1.0f) {
            outDirection = ImVec2(0.0f, 1.0f);
        }
    }

    return std::isfinite(outDirection.x) && std::isfinite(outDirection.y);
}

static void DrawBackEnemyIndicator(ESPDrawList *drawList,
                                   const FVector3D &worldLocation,
                                   const FVector2D &screenPoint,
                                   const FMinimalViewInfo &pov,
                                   const FVector2D &canvas)
{
    if (!drawList) return;
    ImVec2 direction;
    if (!BuildOffscreenDirection(worldLocation, pov, screenPoint, canvas, direction)) return;
    const float length = std::hypot(direction.x, direction.y);
    if (!std::isfinite(length) || length < 0.001f) return;
    const float dx = direction.x / length, dy = direction.y / length;
    const float arrowLength = ScaleUI(18.0f), halfWidth = ScaleUI(7.0f);
    const ImVec2 center = EdgePointForDirection(direction, canvas, ScaleUI(32.0f));
    const ImVec2 tip(center.x + dx * arrowLength, center.y + dy * arrowLength);
    const ImVec2 base(center.x - dx * arrowLength * 0.4f, center.y - dy * arrowLength * 0.4f);
    const ImVec2 left(base.x - dy * halfWidth, base.y + dx * halfWidth);
    const ImVec2 right(base.x + dy * halfWidth, base.y - dx * halfWidth);
    drawList->AddTriangleFilled(left, right, tip, IM_COL32(255, 64, 80, 245));
    drawList->AddTriangle(left, right, tip, IM_COL32(35, 12, 18, 230), ScaleUI(1.0f));
}


static inline bool IsJuesheLootActor(uint64_t actor) {
    if(!IS_VALID_UVA(actor))return false;
    return ObjectClassChainMatches(actor,libbase,[](const std::string &name){
        const std::string lower=LowerCopy(name);
        return lower=="inventorypickup" || lower=="pickupbase";
    });
}

static inline void AppendUtf8CodeUnit(std::string &out, uint32_t cp) {
    if (cp == 0) {
        return;
    }
    if (cp <= 0x7F) {
        out.push_back(static_cast<char>(cp));
    } else if (cp <= 0x7FF) {
        out.push_back(static_cast<char>(0xC0 | (cp >> 6)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        out.push_back(static_cast<char>(0xE0 | (cp >> 12)));
        out.push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

static inline bool IsBadLootDisplayName(const std::string &name);

static inline std::string TrimLootDisplayName(std::string value) {
    const size_t slashPos = value.find_last_of('/');
    if (slashPos != std::string::npos) {
        value = value.substr(slashPos + 1);
    }
    while (!value.empty() && (unsigned char)value.back() <= 0x20) {
        value.pop_back();
    }
    size_t first = 0;
    while (first < value.size() && (unsigned char)value[first] <= 0x20) {
        ++first;
    }
    if (first > 0) {
        value.erase(0, first);
    }
    return value;
}



static std::string DecodeStandardFNameFromPool(uint64_t pool, uint32_t nameId) {
    if (!IS_VALID_UVA(pool)) {
        return std::string();
    }

    const uint32_t blockIndex = nameId >> DFMOffsets::FNamePool::BlocksBit;
    const uint32_t offset = nameId & ((1u << DFMOffsets::FNamePool::BlocksBit) - 1u);
    if (blockIndex > 8192) {
        return std::string();
    }

    const uint64_t block = Read<uint64_t>(pool + DFMOffsets::FNamePool::BlocksOff + (uint64_t)blockIndex * sizeof(uint64_t));
    if (!IS_VALID_UVA(block)) {
        return std::string();
    }

    const uint64_t entry = block + static_cast<uint64_t>(offset) * DFMOffsets::FNamePool::Stride;
    if (!IS_VALID_UVA(entry)) {
        return std::string();
    }

    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    std::string value=dfmreader::NameEntry(read,entry);
    value = TrimLootDisplayName(value);
    return IsBadLootDisplayName(value) ? std::string() : value;
}

static std::string ResolveRecoveredLootFNameAt(uint64_t address, uint64_t baseAddress) {
    const uint32_t nameId=Read<uint32_t>(address);
    return nameId?DecodeStandardFNameFromPool(baseAddress+DFMOffsets::Global::FNamePool,nameId):std::string();
}

static inline bool IsReasonableLootValue(int64_t value) {
    return value >= 0 && value <= 50000000LL;
}

static inline bool IsPlausibleLootItemIdPart(uint32_t category, uint32_t sequence) {
    return category > 0 && category < 100000000U && sequence < 100000U;
}

static inline bool IsPlausibleLootItemId(uint64_t itemId) {
    return itemId > 0 && itemId < 100000000000000ULL;
}

static inline const DeltaForceLootItemInfo *LookupLootTableCandidate(uint64_t itemId, uint64_t *outItemId = nullptr) {
    if (!IsPlausibleLootItemId(itemId)) {
        return nullptr;
    }
    const DeltaForceLootItemInfo *info = LookupDeltaForceLootItem(itemId);
    if (info && info->name && info->name[0]) {
        if (outItemId) {
            *outItemId = itemId;
        }
        return info;
    }
    return nullptr;
}

static inline const DeltaForceLootItemInfo *LookupLootTableParts(uint32_t category,
                                                                 uint32_t sequence,
                                                                 uint64_t *outItemId = nullptr)
{
    if (!IsPlausibleLootItemIdPart(category, sequence)) {
        return nullptr;
    }

    // Current table keys are category * 100000 + sequence for SDK FItemID
    // (for example 110100 + 6002 => 11010006002).  Some legacy dumps used
    // category * 10000 + sequence, so keep it as a second non-primary probe.
    const uint64_t candidates[] = {
        static_cast<uint64_t>(category) * 100000ULL + static_cast<uint64_t>(sequence),
        static_cast<uint64_t>(category) * 10000ULL + static_cast<uint64_t>(sequence),
        static_cast<uint64_t>(category) * 1000000ULL + static_cast<uint64_t>(sequence),
        static_cast<uint64_t>(category) * 1000ULL + static_cast<uint64_t>(sequence),
        static_cast<uint64_t>(sequence),
        static_cast<uint64_t>(category)
    };
    for (uint64_t itemId : candidates) {
        if (const DeltaForceLootItemInfo *info = LookupLootTableCandidate(itemId, outItemId)) {
            return info;
        }
    }
    return nullptr;
}

static inline const DeltaForceLootItemInfo *LookupLootTableFromItemInfo(uint64_t itemInfo,
                                                                        uint64_t *outItemId = nullptr)
{
    if (!IS_VALID_UVA(itemInfo)) {
        return nullptr;
    }

    const uint32_t category = Read<uint32_t>(itemInfo +
                                             DFMOffsets::FInventoryItemInfo::ItemID +
                                             DFMOffsets::FItemID::Category);
    const uint32_t sequence = Read<uint32_t>(itemInfo +
                                             DFMOffsets::FInventoryItemInfo::ItemID +
                                             DFMOffsets::FItemID::Sequence);
    if (const DeltaForceLootItemInfo *info = LookupLootTableParts(category, sequence, outItemId)) {
        return info;
    }

    const uint64_t gid = Read<uint64_t>(itemInfo + DFMOffsets::FInventoryItemInfo::ItemGid);
    if (const DeltaForceLootItemInfo *info = LookupLootTableCandidate(gid, outItemId)) {
        return info;
    }
    return nullptr;
}

static inline const DeltaForceLootItemInfo *LookupLootTableFromTextDigits(const std::string &text,
                                                                          uint64_t *outItemId = nullptr)
{
    uint64_t value = 0;
    int digits = 0;
    auto flushCandidate = [&]() -> const DeltaForceLootItemInfo * {
        const DeltaForceLootItemInfo *result = nullptr;
        if (digits >= 8 && digits <= 14) {
            result = LookupLootTableCandidate(value, outItemId);
        }
        value = 0;
        digits = 0;
        return result;
    };

    for (unsigned char c : text) {
        if (c >= '0' && c <= '9') {
            if (digits < 15) {
                value = value * 10ULL + (uint64_t)(c - '0');
                ++digits;
            } else {
                value = 0;
                digits = 0;
            }
            continue;
        }
        if (const DeltaForceLootItemInfo *info = flushCandidate()) {
            return info;
        }
    }
    return flushCandidate();
}

static const DeltaForceLootItemInfo *ReadJuesheLootTableInfo(uint64_t actor, uint64_t *outItemId = nullptr) {
    if(outItemId)*outItemId=0;
    if(!IS_VALID_UVA(actor))return nullptr;
    return LookupLootTableFromItemInfo(actor+DFMOffsets::AInventoryPickup::PickupItemInfo,outItemId);
}

static inline bool IsBadLootDisplayName(const std::string &name) {
    if (!IsValidNameText(name)) {
        return true;
    }
    std::string trimmed = name;
    while (!trimmed.empty() && (unsigned char)trimmed.back() <= 0x20) trimmed.pop_back();
    size_t first = 0;
    while (first < trimmed.size() && (unsigned char)trimmed[first] <= 0x20) ++first;
    if (first > 0) trimmed.erase(0, first);
    if (trimmed.empty()) {
        return true;
    }

    size_t visibleCount = 0;
    size_t questionLikeCount = 0;
    size_t invalidUtf8Count = 0;
    size_t asciiUsefulCount = 0;
    size_t cjkCount = 0;
    for (size_t i = 0; i < trimmed.size();) {
        const unsigned char c = static_cast<unsigned char>(trimmed[i]);
        if (c <= 0x20 || c == 0x7F) {
            ++i;
            continue;
        }
        if (c == '?') {
            ++visibleCount;
            ++questionLikeCount;
            ++i;
            continue;
        }
        if (c == 0xEF && i + 2 < trimmed.size() &&
            static_cast<unsigned char>(trimmed[i + 1]) == 0xBF &&
            static_cast<unsigned char>(trimmed[i + 2]) == 0xBD) {
            ++visibleCount;
            ++questionLikeCount;
            i += 3;
            continue;
        }

        uint32_t cp = 0;
        size_t advance = 0;
        if (c < 0x80) {
            cp = c;
            advance = 1;
        } else if ((c & 0xE0) == 0xC0 && i + 1 < trimmed.size()) {
            const unsigned char c1 = static_cast<unsigned char>(trimmed[i + 1]);
            if ((c1 & 0xC0) == 0x80) {
                cp = ((uint32_t)(c & 0x1F) << 6) | (uint32_t)(c1 & 0x3F);
                advance = 2;
            }
        } else if ((c & 0xF0) == 0xE0 && i + 2 < trimmed.size()) {
            const unsigned char c1 = static_cast<unsigned char>(trimmed[i + 1]);
            const unsigned char c2 = static_cast<unsigned char>(trimmed[i + 2]);
            if ((c1 & 0xC0) == 0x80 && (c2 & 0xC0) == 0x80) {
                cp = ((uint32_t)(c & 0x0F) << 12) |
                     ((uint32_t)(c1 & 0x3F) << 6) |
                     (uint32_t)(c2 & 0x3F);
                advance = 3;
            }
        } else if ((c & 0xF8) == 0xF0 && i + 3 < trimmed.size()) {
            const unsigned char c1 = static_cast<unsigned char>(trimmed[i + 1]);
            const unsigned char c2 = static_cast<unsigned char>(trimmed[i + 2]);
            const unsigned char c3 = static_cast<unsigned char>(trimmed[i + 3]);
            if ((c1 & 0xC0) == 0x80 && (c2 & 0xC0) == 0x80 && (c3 & 0xC0) == 0x80) {
                cp = ((uint32_t)(c & 0x07) << 18) |
                     ((uint32_t)(c1 & 0x3F) << 12) |
                     ((uint32_t)(c2 & 0x3F) << 6) |
                     (uint32_t)(c3 & 0x3F);
                advance = 4;
            }
        }

        if (advance == 0) {
            ++invalidUtf8Count;
            ++visibleCount;
            ++i;
            continue;
        }

        ++visibleCount;
        if (cp >= 0x4E00 && cp <= 0x9FFF) {
            ++cjkCount;
        }
        if (cp >= 0x21 && cp <= 0x7E && cp != '?') {
            ++asciiUsefulCount;
        }
        i += advance;
    }

    if (visibleCount == 0) {
        return true;
    }
    if (questionLikeCount >= 4 || (questionLikeCount > 0 && questionLikeCount * 5 >= visibleCount * 4)) {
        return true;
    }
    if (invalidUtf8Count >= 2 || (invalidUtf8Count > 0 && invalidUtf8Count * 3 >= visibleCount)) {
        return true;
    }
    if (visibleCount >= 4 && asciiUsefulCount == 0 && cjkCount == 0) {
        return true;
    }
    const std::string lower = LowerCopy(trimmed);
    return lower == "none" ||
           lower == "null" ||
           lower == "unknown";
}

static inline ImU32 LootRarityColor(int rarity, int alpha = 245) {
    (void)alpha;
    if (rarity >= 0 && rarity < (int)(sizeof(kRecoveredLootColors) / sizeof(kRecoveredLootColors[0]))) {
        return kRecoveredLootColors[rarity];
    }
    return kRecoveredLootFallbackColor;
}

constexpr size_t kThreadLocalPageCacheSize = 128;
thread_local size_t gPageCacheCursor = 0;
struct PageCacheEntry {
    uint64_t vaPage;
    uint64_t paPage;
};

thread_local PageCacheEntry gPageCache[kThreadLocalPageCacheSize] = {};

static uint64_t gCachedBaseAddress = 0, gCachedTargetGeneration = 0;
static std::mutex gCacheResetMutex;

static inline void reset_page_cache(void) {
    memset(gPageCache, 0, sizeof(gPageCache));
    gPageCacheCursor = 0;
}

void clear_page_history(void) {
    reset_page_cache();
}

static void ResetDirectReadCachesIfNeeded(uint64_t baseAddress) {
    std::lock_guard<std::mutex> resetLock(gCacheResetMutex);
    const uint64_t generation = DSTargetGetGeneration();
    if (gCachedBaseAddress == baseAddress && gCachedTargetGeneration == generation) return;
    gCachedBaseAddress = baseAddress;
    gCachedTargetGeneration = generation;
    {
        std::lock_guard<std::mutex> lock(gDirectReadCacheMutex);
        gBoneNameCache.clear();
        gBoneLayoutCache.clear();
        gLootClassCache.clear();
    }
    ClearJuesheSkeletonCaches();
    JuesheClearLootRuntimeState();
    clear_page_history();
}


struct JuesheEspOffsets {
    static inline uint64_t ObjectNameIndex = DFMOffsets::UObject::NamePrivate;
    static inline uint64_t ControllerPawn = DFMOffsets::AController::Pawn;
    static inline uint64_t DeadByte = DFMOffsets::AGPCharacterBase::LastIsDead;
    static inline uint64_t HealthComp = DFMOffsets::AGPCharacterBase::HealthComp;
    static inline uint64_t DFMHealthDataComponent = DFMOffsets::ADFMCharacter::DFMHealthDataComponent;
    static inline uint64_t HealthSet = DFMOffsets::UGPHealthDataComponent::HealthSet;
    static inline uint64_t Health = DFMOffsets::UGPAttributeSetHealth::Health;
    static inline uint64_t MaxHealth = DFMOffsets::UGPAttributeSetHealth::MaxHealth;
    static inline uint64_t AttrValue = DFMOffsets::FGPGameplayAttributeData::CurrentValue;
    static inline uint64_t PlayerState = DFMOffsets::APawn::PlayerState;
    static inline uint64_t PlayerName = DFMOffsets::APlayerState::PlayerNamePrivate;
    static inline uint64_t HeldWeaponRoot = DFMOffsets::AGPCharacterBase::CacheCurWeapon;
    static inline uint64_t HeldWeaponCode = DFMOffsets::AWeaponBase::WeaponID;
    static inline uint64_t HeroCode = DFMOffsets::ADFMPlayerState::HeroID;
};

struct JuesheSkeletonResult {
    bool hasPose = false;
    bool hasHead = false;
    bool hasChest = false;
    bool hasFeet = false;
    int validCount = 0;
    int drawnSegments = 0;
    FVector3D headWorld;
    FVector3D chestWorld;
    FVector3D feetWorld;
    FVector2D headScreen;
    std::array<FVector2D, DSAimPart::Count> aimScreen{};
    uint8_t aimValidMask = 0;
};

static int JuesheAimPartForBoneName(const std::string &name) {
    if (name == "head" || name == "b_head" || name == "head_01")
        return DSAimPart::Head;
    if (name == "neck" || name == "b_neck" || name == "neck_01")
        return DSAimPart::Neck;
    if (name == "chest" || name == "spine_03" || name == "spine3" ||
        name == "b_spine3")
        return DSAimPart::Chest;
    if (name == "abdomen" || name == "spine_02" || name == "spine2" ||
        name == "b_spine2")
        return DSAimPart::Abdomen;
    if (name == "pelvis" || name == "hips" || name == "b_pelvis" ||
        name == "root_pelvis")
        return DSAimPart::Pelvis;
    return -1;
}

static inline bool JuesheCanvasFromImGui(FVector2D &canvas) {
    const ImVec2 displaySize = gEspRenderDisplaySize;
    if (!std::isfinite(displaySize.x) || !std::isfinite(displaySize.y) ||
        displaySize.x <= 1.0f || displaySize.y <= 1.0f) {
        return false;
    }
    canvas = FVector2D(displaySize.x, displaySize.y);
    return true;
}

struct JuesheProjectionContext {
    bool valid = false;
    float width = 0.0f;
    float height = 0.0f;
    FVector3D axisX{};
    FVector3D axisY{};
    FVector3D axisZ{};
    double centerX = 0.0;
    double centerY = 0.0;
    double focal = 0.0;
};

static thread_local JuesheProjectionContext gJuesheProjectionContext;

static inline void JuesheSetProjectionContext(const FMinimalViewInfo &pov,
                                              const FVector2D &canvas) {
    JuesheProjectionContext context;
    context.width = canvas.X;
    context.height = canvas.Y;
    context.centerX = (double)canvas.X * 0.5;
    context.centerY = (double)canvas.Y * 0.5;
    if (IsFiniteVector(pov.Location) &&
        std::isfinite(pov.FOV) && pov.FOV > 1.0f && pov.FOV < 179.0f &&
        canvas.X > 1.0f && canvas.Y > 1.0f) {
        getTheAxes(pov.Rotation,
                   &context.axisX,
                   &context.axisY,
                   &context.axisZ);
        context.focal = context.centerX /
            std::tan((double)pov.FOV * M_PI / 360.0);
        context.valid = std::isfinite(context.focal) &&
                        std::fabs(context.focal) > 0.0001;
    }
    gJuesheProjectionContext = context;
}

static inline FVector2D JuesheWorldToScreen(const FVector3D &worldLocation,
                                            const FMinimalViewInfo &pov,
                                            const FVector2D &canvas,
                                            float *outDepth = nullptr,
                                            bool snapPixel = false)
{
    if (!IsFiniteVector(worldLocation) || !IsFiniteVector(pov.Location) ||
        !std::isfinite(pov.FOV) || pov.FOV <= 1.0f || pov.FOV >= 179.0f ||
        canvas.X <= 1.0f || canvas.Y <= 1.0f) {
        if (outDepth) *outDepth = -FLT_MAX;
        return FVector2D(-9999.0f, -9999.0f);
    }

    FVector3D axisX, axisY, axisZ;
    double centerX = (double)canvas.X * 0.5;
    double centerY = (double)canvas.Y * 0.5;
    double focal = 0.0;
    const bool useContext = gJuesheProjectionContext.valid &&
                            std::fabs(gJuesheProjectionContext.width - canvas.X) <= 0.5f &&
                            std::fabs(gJuesheProjectionContext.height - canvas.Y) <= 0.5f;
    if (useContext) {
        axisX = gJuesheProjectionContext.axisX;
        axisY = gJuesheProjectionContext.axisY;
        axisZ = gJuesheProjectionContext.axisZ;
        centerX = gJuesheProjectionContext.centerX;
        centerY = gJuesheProjectionContext.centerY;
        focal = gJuesheProjectionContext.focal;
    } else {
        getTheAxes(pov.Rotation, &axisX, &axisY, &axisZ);
        focal = centerX / std::tan((double)pov.FOV * M_PI / 360.0);
    }

    // Keep world subtraction and perspective division in double precision.
    const double deltaX = (double)worldLocation.X - (double)pov.Location.X;
    const double deltaY = (double)worldLocation.Y - (double)pov.Location.Y;
    const double deltaZ = (double)worldLocation.Z - (double)pov.Location.Z;
    const double transformedX = deltaX * (double)axisY.X +
                                deltaY * (double)axisY.Y +
                                deltaZ * (double)axisY.Z;
    const double transformedY = deltaX * (double)axisZ.X +
                                deltaY * (double)axisZ.Y +
                                deltaZ * (double)axisZ.Z;
    const double rawDepth = deltaX * (double)axisX.X +
                            deltaY * (double)axisX.Y +
                            deltaZ * (double)axisX.Z;
    if (outDepth) *outDepth = (float)rawDepth;

    const double depth = rawDepth < 1.0 ? 1.0 : rawDepth;
    if (!std::isfinite(focal) || std::fabs(focal) < 0.0001) {
        return FVector2D(-9999.0f, -9999.0f);
    }

    double x = centerX + transformedX * focal / depth;
    double y = centerY - transformedY * focal / depth;
    if (snapPixel) {
        x = std::floor(x) + 0.5;
        y = std::floor(y) + 0.5;
    }
    return FVector2D((float)x, (float)y);
}

static inline bool JuesheCameraPOVUsable(const FMinimalViewInfo &pov) {
    return dfmreader::Plain(pov.LocationEncHandler) && IsFiniteVector(pov.Location) &&
           std::isfinite(pov.Rotation.Pitch) &&
           std::isfinite(pov.Rotation.Yaw) &&
           std::isfinite(pov.Rotation.Roll) &&
           std::isfinite(pov.FOV) &&
           pov.FOV > 1.0f && pov.FOV < 179.0f;
}

static inline bool JuesheIsOnScreen(const FVector2D &point, const FVector2D &canvas, float depth) {
    return depth > 1.0f &&
           IsFinitePoint(point) &&
           point.X > 0.0f && point.X < canvas.X &&
           point.Y > 0.0f && point.Y < canvas.Y;
}

static inline bool JuesheIsNearScreen(const FVector2D &point, const FVector2D &canvas, float depth) {
    return depth > 1.0f &&
           IsFinitePoint(point) &&
           point.X > -80.0f && point.X < canvas.X + 80.0f &&
           point.Y > -120.0f && point.Y < canvas.Y + 120.0f;
}


static inline bool ReadRecoveredBoneTransforms(uint64_t mesh, TArrayView64 &out) {
    out={};
    return IS_VALID_UVA(mesh)&&ReadTArrayView(mesh+DFMOffsets::USkeletalMeshComponent::CachedComponentSpaceTransforms,out,4096);
}

extern "C" void ESPSetHUDVisible(bool visible) {
    gEspHUDVisible.store(visible, std::memory_order_release);
    if (!visible) JuesheClearLootRuntimeState();
}

static bool JuesheReadActorLocation(uint64_t actor, FVector3D &outLocation) {
    outLocation=FVector3D::Zero();
    uint64_t root=0;
    if(!DSReadTargetValue(actor+DFMOffsets::AActor::RootComponent,root))return false;
    root=CanonicalObjectPointer(root);if(!IS_VALID_UVA(root))return false;
    TransformBlock t{};if(!ReadComponentTransform(root,t))return false;
    outLocation=FVector3D(t.transX,t.transY,t.transZ);return IsFiniteVector(outLocation);
}


static inline void JuesheAppendUtf8(std::string &out, uint32_t cp) {
    if (cp == 0) return;
    if (cp < 0x80) {
        out.push_back((char)cp);
    } else if (cp < 0x800) {
        out.push_back((char)(0xC0 | (cp >> 6)));
        out.push_back((char)(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        out.push_back((char)(0xE0 | (cp >> 12)));
        out.push_back((char)(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back((char)(0x80 | (cp & 0x3F)));
    } else if (cp <= 0x10FFFF) {
        out.push_back((char)(0xF0 | (cp >> 18)));
        out.push_back((char)(0x80 | ((cp >> 12) & 0x3F)));
        out.push_back((char)(0x80 | ((cp >> 6) & 0x3F)));
        out.push_back((char)(0x80 | (cp & 0x3F)));
    }
}

static std::string JuesheReadUtf16Z(uint64_t data, int32_t maxChars = 14) {
    // Sakura sub_100041DC0: read UTF-16 code units from the pointer stored at
    // PlayerState+0x470, append until NUL, max 14 chars.
    if (!IS_VALID_UVA(data) || maxChars <= 0 || maxChars > 64) {
        return std::string();
    }

    std::string out;
    out.reserve((size_t)maxChars * 3);
    bool terminated = false;
    for (int32_t i = 0; i <= maxChars; ++i) {
        const uint16_t wc = Read<uint16_t>(data + (uint64_t)i * 2ULL);
        if (wc == 0) {
            terminated = true;
            break;
        }
        if (i == maxChars) {
            break;
        }

        if (wc >= 0xD800 && wc <= 0xDBFF && i + 1 < maxChars) {
            const uint16_t low = Read<uint16_t>(data + (uint64_t)(i + 1) * 2ULL);
            if (low >= 0xDC00 && low <= 0xDFFF) {
                const uint32_t cp = 0x10000U + (((uint32_t)wc - 0xD800U) << 10) + ((uint32_t)low - 0xDC00U);
                JuesheAppendUtf8(out, cp);
                ++i;
                continue;
            }
        }

        JuesheAppendUtf8(out, (uint32_t)wc);
    }

    while (!out.empty() && (unsigned char)out.back() <= 0x20) {
        out.pop_back();
    }
    return terminated && IsValidNameText(out) ? out : std::string();
}

static std::string JuesheReadPlayerName(uint64_t actor) {
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    auto name=dfmdetails::PlayerName(read,actor);
    if(!name.empty())++gDetailStats.names;
    return name;
}

static bool JuesheBuildActorBox(const FVector3D &actorLocation,
                                const FMinimalViewInfo &pov,
                                const FVector2D &canvas,
                                EspBoxRect &outRect,
                                FVector2D &outTop,
                                FVector2D &outRoot,
                                float *outDepth = nullptr)
{
    float depth = 0.0f;
    outRoot = JuesheWorldToScreen(actorLocation, pov, canvas, &depth, false);
    if (outDepth) *outDepth = depth;

    if (depth <= 1.0f || !IsFinitePoint(outRoot)) {
        return false;
    }

    FVector3D topWorld(actorLocation.X, actorLocation.Y, actorLocation.Z + 90.0f);
    float topDepth = 0.0f;
    outTop = JuesheWorldToScreen(topWorld, pov, canvas, &topDepth, false);
    if (topDepth <= 1.0f || !IsFinitePoint(outTop)) {
        return false;
    }

    const float halfHeight = outRoot.Y - outTop.Y;
    if (!std::isfinite(halfHeight) || halfHeight <= 0.75f || halfHeight > canvas.Y) {
        return false;
    }

    const float halfWidth = halfHeight / 2.5f;
    outRect.left = outRoot.X - halfWidth;
    outRect.top = outTop.Y;
    outRect.right = outRoot.X + halfWidth;
    outRect.bottom = outTop.Y + halfHeight * 2.0f;

    const float width = outRect.right - outRect.left;
    const float height = outRect.bottom - outRect.top;
    const float ratio = width / std::max(1.0f, height);
    const float centerX = (outRect.left + outRect.right) * 0.5f;
    const float centerY = (outRect.top + outRect.bottom) * 0.5f;
    return std::isfinite(width) && std::isfinite(height) &&
           std::isfinite(ratio) &&
           centerX >= -80.0f && centerX <= canvas.X + 80.0f &&
           centerY >= -120.0f && centerY <= canvas.Y + 120.0f &&
           width >= 0.5f && height >= 1.2f &&
           ratio >= 0.22f && ratio <= 0.62f &&
           width <= canvas.X * 0.60f && height <= canvas.Y * 1.10f;
}

static bool JuesheGetCurrentActorBox(const FVector3D &actorLocation,
                                     const FMinimalViewInfo &pov,
                                     const FVector2D &canvas,
                                     EspBoxRect &outRect,
                                     FVector2D &outTop,
                                     FVector2D &outRoot,
                                     float *outDepth = nullptr)
{
    return JuesheBuildActorBox(actorLocation,
                               pov,
                               canvas,
                               outRect,
                               outTop,
                               outRoot,
                               outDepth) &&
           JuesheBoxRectUsable(outRect);
}

static bool JuesheReadHealth(uint64_t actor, float &currentHealth, float &maxHealth) {
    currentHealth=maxHealth=-1.0f;
    const uint64_t components[]={DFMOffsets::AGPCharacterBase::HealthComp,DFMOffsets::ADFMCharacter::DFMHealthDataComponent};
    for(uint64_t offset:components){
        uint64_t comp=0,set=0;
        if(!DSReadTargetValue(actor+offset,comp)||!IS_VALID_UVA(comp)||
           !DSReadTargetValue(comp+DFMOffsets::UGPHealthDataComponent::HealthSet,set)||!IS_VALID_UVA(set))continue;
        float hp=0,mx=0;
        if(DSReadTargetValue(set+DFMOffsets::UGPAttributeSetHealth::Health+DFMOffsets::FGPGameplayAttributeData::CurrentValue,hp)&&
           DSReadTargetValue(set+DFMOffsets::UGPAttributeSetHealth::MaxHealth+DFMOffsets::FGPGameplayAttributeData::CurrentValue,mx)&&
           IsValidHealthValue(hp)&&IsValidMaxHealthValue(mx)){
            currentHealth=ClampFloatValue(hp,0.0f,mx);maxHealth=mx;return true;
        }
    }return false;
}

static int JuesheGearLevelFromCode(uint32_t rawCode) {
    // Sakura sub_100042A18 converts the 32-bit equipment code to decimal text,
    // extracts the three-char equipment segment, then maps:
    // "900"->1, "899"->2, "898"->3, "897"->4, "896"->5.
    char text[16] = {};
    snprintf(text, sizeof(text), "%u", rawCode);
    const size_t len = strlen(text);
    if (len < 3) return 0;

    auto mapKey = [](const char *key) -> int {
        if (memcmp(key, "900", 3) == 0) return 1;
        if (memcmp(key, "899", 3) == 0) return 2;
        if (memcmp(key, "898", 3) == 0) return 3;
        if (memcmp(key, "897", 3) == 0) return 4;
        if (memcmp(key, "896", 3) == 0) return 5;
        if (memcmp(key, "895", 3) == 0) return 6;
        return 0;
    };

    if (len >= 7) {
        // Exact Sakura path: sub_1000427E0(code, 4, 6) -> three characters.
        if (const int exactLevel = mapKey(text + 4)) {
            return exactLevel;
        }
    }

    // Defensive compatibility for snapshots where the same equipment code is
    // shortened, widened, or stored with an extra prefix/suffix. 895 is kept as
    // the observed level-6 extension while exact Sakura 900..896 still wins.
    for (size_t i = 0; i + 3 <= len; ++i) {
        if (const int level = mapKey(text + i)) {
            return level;
        }
    }
    return 0;
}

static int JuesheGearLevelFromCode64(uint64_t rawCode) {
    if (rawCode == 0) return 0;
    if (rawCode <= 0xFFFFFFFFULL) {
        if (const int level = JuesheGearLevelFromCode((uint32_t)rawCode)) {
            return level;
        }
    }

    if (const DeltaForceLootItemInfo *info = LookupLootTableCandidate(rawCode)) {
        return ClampIntValue(info->level, 1, 6);
    }

    char text[32] = {};
    snprintf(text, sizeof(text), "%llu", (unsigned long long)rawCode);
    const size_t len = strlen(text);
    if (len < 3) return 0;

    auto mapKey = [](const char *key) -> int {
        if (memcmp(key, "900", 3) == 0) return 1;
        if (memcmp(key, "899", 3) == 0) return 2;
        if (memcmp(key, "898", 3) == 0) return 3;
        if (memcmp(key, "897", 3) == 0) return 4;
        if (memcmp(key, "896", 3) == 0) return 5;
        if (memcmp(key, "895", 3) == 0) return 6;
        return 0;
    };

    if (len >= 7) {
        if (const int exactLevel = mapKey(text + 4)) {
            return exactLevel;
        }
    }
    for (size_t i = 0; i + 3 <= len; ++i) {
        if (const int level = mapKey(text + i)) {
            return level;
        }
    }
    return 0;
}

static int JuesheReadGearLevelAtOffset(uint64_t gearInfo, uint64_t offset) {
    if (!IS_VALID_UVA(gearInfo)) return 0;

    const uint64_t raw64 = Read<uint64_t>(gearInfo + offset);
    if (const int level64 = JuesheGearLevelFromCode64(raw64)) {
        return level64;
    }

    const uint32_t raw32 = Read<uint32_t>(gearInfo + offset);
    if (const int level32 = JuesheGearLevelFromCode(raw32)) {
        return level32;
    }

    // Some snapshots store a pointer to an FInventoryItemInfo-like object in the
    // same slot.  Keep this after exact code decoding so the Sakura path wins.
    if (IS_VALID_UVA(raw64)) {
        uint64_t ignoredItemId = 0;
        if (const DeltaForceLootItemInfo *info = LookupLootTableFromItemInfo(raw64, &ignoredItemId)) {
            return ClampIntValue(info->level, 1, 6);
        }
    }
    return 0;
}



static dfmdetails::Armor JuesheReadDefense(uint64_t actor) {
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    const auto armor = dfmdetails::Equipment(read, actor);
    gDetailStats.equipmentRows+=armor.equipmentRows;
    gDetailStats.armorRows+=armor.armorRows;
    const bool found = armor.helmet > 0 || armor.vest > 0 ||
        armor.helmetDurabilityValid || armor.vestDurabilityValid;
    if(found)++gDetailStats.armor;
    return armor;
}

static bool JuesheReadHeadArmor(uint64_t actor, int &helmetLevel, int &armorLevel) {
    const auto armor = JuesheReadDefense(actor);
    helmetLevel = armor.helmet;
    armorLevel = armor.vest;
    const bool found = helmetLevel > 0 || armorLevel > 0;
    return found;
}

static std::string JuesheReadHeroName(uint64_t actor) {
    if (!IS_VALID_UVA(actor)) return std::string();
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    const int64_t heroCode = static_cast<int64_t>(dfmdetails::HeroID(read,actor,&gDetailStats.lastHero));
    ++gDetailStats.heroSources[gDetailStats.lastHero.source];
    std::string name = dfmdetails::HeroDisplayName(static_cast<uint64_t>(heroCode));
    if (!name.empty()) {
        ++gDetailStats.heroes;
        return name;
    }
    return std::string();
}

static const char *JuesheWeaponNameFromCode(uint64_t code) {
    return LookupDeltaForceWeaponName(code);
}

static std::string JuesheReadHeldWeaponName(uint64_t actor) {
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    const uint64_t weaponCode=dfmdetails::WeaponID(read,actor);
    if(!weaponCode)return {};
    gDetailStats.lastWeaponID=weaponCode;
    const char *name=JuesheWeaponNameFromCode(weaponCode);
    if(name && name[0]) { ++gDetailStats.weapons;return name; }
    if(const auto *item=LookupDeltaForceLootItem(weaponCode)) {
        ++gDetailStats.weapons;return item->name;
    }
    // Unknown future IDs show only their verified category. Raw numeric IDs
    // stay in diagnostics and never leak into the player-facing HUD label.
    if(const char *category=DeltaForceWeaponCategoryName(weaponCode)) {
        ++gDetailStats.weapons;return category;
    }
    return {};
}

static void JuesheDrawBox(ESPDrawList *drawList,
                          const EspBoxRect &rect,
                          bool isAI,
                          ImU32 color,
                          bool enabled) {
    if (!enabled || !drawList) return;
    drawList->AddRectFilled(ImVec2(rect.left, rect.top),
                            ImVec2(rect.right, rect.bottom),
                            isAI ? IM_COL32(18, 20, 26, 18)
                                 : IM_COL32(42, 10, 25, 22),
                            ScaleUI(2.0f));
    const float thickness = ESPGetBoxThickness() * g_uiScaleFactor.load(std::memory_order_relaxed);
    DrawEspCornerBox(drawList, rect, color, thickness, false);
}

static void JuesheDrawHealth(ESPDrawList *drawList,
                             const EspBoxRect &rect,
                             float currentHealth,
                             float maxHealth,
                             bool enabled)
{
    if (!enabled || !drawList) return;
    if (!IsValidMaxHealthValue(maxHealth)) {
        maxHealth = 100.0f;
    }
    if (!IsValidHealthValue(currentHealth)) {
        currentHealth = maxHealth;
    }

    const float hpPercent = std::max(0.0f, std::min(currentHealth / maxHealth, 1.0f));
    const float hpValue = hpPercent * 100.0f;
    ImU32 hpColor = IM_COL32(91, 224, 137, 250);
    if (hpValue <= 60.0f) hpColor = IM_COL32(247, 205, 92, 250);
    if (hpValue <= 30.0f) hpColor = IM_COL32(255, 91, 111, 250);

    DrawWideSegmentedHealthBar(drawList,
                               rect.left,
                               rect.right,
                               rect.top,
                               hpPercent,
                               hpColor);
}

static void JuesheDrawRay(ESPDrawList *drawList,
                          const FVector2D &headScreen,
                          const FVector2D &canvas,
                          ImU32 color,
                          bool enabled)
{
    if (!enabled || !drawList || !IsFinitePoint(headScreen)) return;
    drawList->AddLine(ImVec2(canvas.X * 0.5f, 10.0f),
                      ImVec2(headScreen.X, headScreen.Y - 35.0f),
                      color,
                      ScaleUI(1.35f));
}

static ImU32 JuesheGearLevelColor(int level) {
    switch (level) {
        case 1: return IM_COL32(255, 255, 255, 250);
        case 2: return IM_COL32(83, 218, 119, 250);
        case 3: return IM_COL32(73, 156, 255, 250);
        case 4: return IM_COL32(190, 105, 255, 250);
        case 5: return IM_COL32(255, 205, 55, 250);
        case 6: return IM_COL32(255, 74, 86, 250);
        default: return IM_COL32(205, 205, 210, 235);
    }
}

static void JuesheDrawHeadArmor(ESPDrawList *drawList, const EspBoxRect &rect, uint64_t actor, bool enabled) {
    if (!enabled || !drawList) return;

    int helmetLevel = 0;
    int armorLevel = 0;
    if (!JuesheReadHeadArmor(actor, helmetLevel, armorLevel)) {
        return;
    }

    ImFont *font = gEspRenderFont;
    if (!font) return;

    char helmetLabel[16] = {};
    char armorLabel[16] = {};
    snprintf(helmetLabel, sizeof(helmetLabel), "H:%d", helmetLevel);
    snprintf(armorLabel, sizeof(armorLabel), "A:%d", armorLevel);

    const float textScale = ESPGetPlayerTextScale();
    const float fontSize = ScaleUI(9.0f * textScale);
    const float gap = ScaleUI(5.0f * textScale);
    const float helmetWidth = font->CalcTextSizeA(fontSize, FLT_MAX, 0.0f, helmetLabel).x;
    const float armorWidth = font->CalcTextSizeA(fontSize, FLT_MAX, 0.0f, armorLabel).x;
    const float startX = (rect.left + rect.right - helmetWidth - gap - armorWidth) * 0.5f;
    const float textY = rect.top - ScaleUI(48.0f * textScale);

    DrawOutlinedText(drawList,
                     helmetLabel,
                     ImVec2(startX, textY),
                     JuesheGearLevelColor(helmetLevel),
                     fontSize,
                     false);
    DrawOutlinedText(drawList,
                     armorLabel,
                     ImVec2(startX + helmetWidth + gap, textY),
                     JuesheGearLevelColor(armorLevel),
                     fontSize,
                     false);
}

static void JuesheDrawHeldWeapon(ESPDrawList *drawList,
                                  const EspBoxRect &rect,
                                  uint64_t actor,
                                  bool enabled,
                                  bool distanceEnabled)
{
    if (!enabled || !drawList) return;
    const std::string weaponName = JuesheReadHeldWeaponName(actor);
    if (!IsValidNameText(weaponName)) return;

    const float textScale = ESPGetPlayerTextScale();
    const float fontSize = ScaleUI(8.5f * textScale);
    const float firstLineY = rect.bottom + ScaleUI(3.0f * textScale);
    const float weaponY = firstLineY +
        (distanceEnabled ? fontSize + ScaleUI(2.0f * textScale) : 0.0f);
    DrawOutlinedText(drawList,
                     weaponName.c_str(),
                     ImVec2((rect.left + rect.right) * 0.5f, weaponY),
                     IM_COL32(255, 207, 112, 250),
                     fontSize,
                     true);
}

static void JuesheDrawDistance(ESPDrawList *drawList,
                               const EspBoxRect &rect,
                               float distanceMeters,
                               ImU32 color,
                               bool enabled)
{
    if (!enabled || !drawList || !JuesheBoxRectUsable(rect)) return;
    char distanceText[32] = {};
    snprintf(distanceText, sizeof(distanceText), "%.0fm", distanceMeters);
    const float textScale = ESPGetPlayerTextScale();
    DrawOutlinedText(drawList,
                     distanceText,
                     ImVec2((rect.left + rect.right) * 0.5f,
                            rect.bottom + ScaleUI(3.0f * textScale)),
                     color,
                     ScaleUI(8.5f * textScale),
                     true);
}

static void JuesheDrawInfo(ESPDrawList *drawList,
                           const EspBoxRect &rect,
                           bool isAI,
                           int teamId,
                           const std::string &playerName,
                           const std::string &heroName,
                           bool enabled,
                           bool heroInfoEnabled)
{
    if ((!enabled && !heroInfoEnabled) || !drawList) return;
    const float textScale = ESPGetPlayerTextScale();
    std::string nameLabel;
    if (isAI) {
        nameLabel = "AI";
    } else if (teamId > 0) {
        nameLabel = "[" + std::to_string(teamId) + "] " + playerName;
    } else {
        nameLabel = playerName;
    }

    if (enabled) DrawOutlinedText(drawList,
                     nameLabel.c_str(),
                     ImVec2((rect.left + rect.right) * 0.5f,
                            rect.top - ScaleUI(22.0f * textScale)),
                     EspNameColor(isAI),
                     ScaleUI(9.5f * textScale),
                     true);

    if (!isAI && heroInfoEnabled && IsValidNameText(heroName)) {
        DrawOutlinedText(drawList,
                         heroName.c_str(),
                         ImVec2((rect.left + rect.right) * 0.5f,
                                rect.top - ScaleUI(35.0f * textScale)),
                         IM_COL32(255, 126, 181, 250),
                         ScaleUI(8.5f * textScale),
                         true);
    }
}

struct JueshePlayerCardData {
    bool isAI = false;
    int teamId = 0;
    std::string playerName;
    std::string heroName;
    std::string weaponName;
    float currentHealth = 0.0f;
    float maxHealth = 100.0f;
    float distance = 0.0f;
    dfmdetails::Armor defense;
};

static inline void JuesheAppendCardPart(std::string &line,
                                        const std::string &part) {
    if (!IsValidNameText(part)) return;
    if (!line.empty()) line += SJZ_CSTR(" · ");
    line += part;
}

static std::string JueshePlayerCardTitle(const JueshePlayerCardData &card,
                                         bool nameEnabled,
                                         bool heroEnabled) {
    std::string line;
    if (nameEnabled) {
        if (card.isAI) {
            line = SJZ_CSTR("AI");
        } else if (IsValidNameText(card.playerName)) {
            if (card.teamId > 0) {
                char team[20] = {};
                snprintf(team, sizeof(team), SJZ_CSTR("[%d] "), card.teamId);
                line = team;
            }
            line += card.playerName;
        }
    }
    if (heroEnabled && !card.isAI) {
        JuesheAppendCardPart(line, card.heroName);
    }
    return line;
}

static void JuesheFormatDefenseLabel(char *buffer,
                                     size_t size,
                                     const char *prefix,
                                     int level,
                                     bool durabilityValid,
                                     float current,
                                     float maximum) {
    if (!buffer || size == 0) return;
    buffer[0] = '\0';
    if (durabilityValid) {
        const int value = std::max(0, static_cast<int>(std::lround(current)));
        const int limit = std::max(1, static_cast<int>(std::lround(maximum)));
        if (level > 0) {
            snprintf(buffer, size, SJZ_CSTR("%s%d %d/%d"), prefix, level, value, limit);
        } else {
            snprintf(buffer, size, SJZ_CSTR("%s %d/%d"), prefix, value, limit);
        }
    } else if (level > 0) {
        snprintf(buffer, size, SJZ_CSTR("%s%d"), prefix, level);
    }
}

static void JuesheDrawPlayerCard(ESPDrawList *drawList,
                                  const EspBoxRect &rect,
                                  const JueshePlayerCardData &card,
                                  ImU32 boxColor,
                                  ImU32 distanceColor,
                                  bool boxEnabled,
                                  bool healthEnabled,
                                  bool nameEnabled,
                                  bool heroEnabled,
                                  bool weaponEnabled,
                                  bool distanceEnabled,
                                  bool defenseEnabled) {
    if (!drawList || !JuesheBoxRectUsable(rect)) return;
    JuesheDrawBox(drawList, rect, card.isAI, boxColor, boxEnabled);

    const float textScale = ESPGetPlayerTextScale();
    const float titleSize = ScaleUI(9.2f * textScale);
    const float detailSize = ScaleUI(8.2f * textScale);
    const float lineGap = ScaleUI(2.0f * textScale);
    const float centerX = (rect.left + rect.right) * 0.5f;

    const std::string title = JueshePlayerCardTitle(card,
                                                    nameEnabled,
                                                    heroEnabled);
    if (!title.empty()) {
        DrawOutlinedText(drawList,
                         title.c_str(),
                         ImVec2(centerX, rect.top - titleSize - ScaleUI(7.0f)),
                         EspNameColor(card.isAI),
                         titleSize,
                         true);
    }

    if (healthEnabled && IsValidMaxHealthValue(card.maxHealth) &&
        IsValidHealthValue(card.currentHealth)) {
        const float percent = ClampFloatValue(card.currentHealth / card.maxHealth,
                                              0.0f,
                                              1.0f);
        ImU32 hpColor = IM_COL32(82, 224, 142, 250);
        if (percent <= 0.60f) hpColor = IM_COL32(249, 205, 91, 250);
        if (percent <= 0.30f) hpColor = IM_COL32(255, 92, 118, 250);
        const float barWidth = ScaleUI(3.2f);
        const float gap = ScaleUI(3.5f);
        const float left = rect.left - gap - barWidth;
        const float top = rect.top;
        const float bottom = rect.bottom;
        const float filledTop = bottom - (bottom - top) * percent;
        drawList->AddRectFilled(ImVec2(left, top),
                                ImVec2(left + barWidth, bottom),
                                IM_COL32(8, 10, 15, 190),
                                barWidth * 0.5f);
        drawList->AddRectFilled(ImVec2(left, filledTop),
                                ImVec2(left + barWidth, bottom),
                                hpColor,
                                barWidth * 0.5f);
        char healthText[16] = {};
        snprintf(healthText,
                 sizeof(healthText),
                 SJZ_CSTR("%.0f"),
                 card.currentHealth);
        DrawOutlinedText(drawList,
                         healthText,
                         ImVec2(left - ScaleUI(1.0f), top - detailSize - ScaleUI(1.0f)),
                         hpColor,
                         detailSize,
                         true);
    }

    std::string firstDetail;
    if (weaponEnabled) JuesheAppendCardPart(firstDetail, card.weaponName);
    if (distanceEnabled && std::isfinite(card.distance) && card.distance > 0.0f) {
        char distance[24] = {};
        snprintf(distance, sizeof(distance), SJZ_CSTR("%.0fm"), card.distance);
        JuesheAppendCardPart(firstDetail, distance);
    }

    float detailY = rect.bottom + ScaleUI(3.0f * textScale);
    if (!firstDetail.empty()) {
        DrawOutlinedText(drawList,
                         firstDetail.c_str(),
                         ImVec2(centerX, detailY),
                         distanceEnabled ? distanceColor : IM_COL32(255, 210, 125, 250),
                         detailSize,
                         true);
        detailY += detailSize + lineGap;
    }

    if (defenseEnabled) {
        char helmet[40] = {};
        char vest[40] = {};
        JuesheFormatDefenseLabel(helmet,
                                 sizeof(helmet),
                                 SJZ_CSTR("头"),
                                 card.defense.helmet,
                                 card.defense.helmetDurabilityValid,
                                 card.defense.helmetDurability,
                                 card.defense.helmetMaxDurability);
        JuesheFormatDefenseLabel(vest,
                                 sizeof(vest),
                                 SJZ_CSTR("甲"),
                                 card.defense.vest,
                                 card.defense.vestDurabilityValid,
                                 card.defense.vestDurability,
                                 card.defense.vestMaxDurability);
        ImFont *font = gEspRenderFont;
        if (font && (helmet[0] || vest[0])) {
            const float gap = helmet[0] && vest[0] ? ScaleUI(7.0f * textScale) : 0.0f;
            const float helmetWidth = helmet[0]
                ? font->CalcTextSizeA(detailSize, FLT_MAX, 0.0f, helmet).x : 0.0f;
            const float vestWidth = vest[0]
                ? font->CalcTextSizeA(detailSize, FLT_MAX, 0.0f, vest).x : 0.0f;
            const float startX = centerX - (helmetWidth + gap + vestWidth) * 0.5f;
            if (helmet[0]) {
                DrawOutlinedText(drawList,
                                 helmet,
                                 ImVec2(startX, detailY),
                                 JuesheGearLevelColor(card.defense.helmet),
                                 detailSize,
                                 false);
            }
            if (vest[0]) {
                DrawOutlinedText(drawList,
                                 vest,
                                 ImVec2(startX + helmetWidth + gap, detailY),
                                 JuesheGearLevelColor(card.defense.vest),
                                 detailSize,
                                 false);
            }
        }
    }
}

static inline void JuesheRememberSkeletonMesh(uint64_t actor, uint64_t mesh, double now) {
    if (!IS_VALID_UVA(actor) || !IS_VALID_UVA(mesh) || !std::isfinite(now)) {
        return;
    }
    std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
    JuesheSkeletonMeshCacheEntry &entry = gJuesheSkeletonMeshCache[actor];
    entry.mesh = mesh;
    entry.timestamp = now;
    gJuesheSkeletonFailureCache.erase(actor);
}

static inline uint64_t JuesheGetCachedSkeletonMesh(uint64_t actor, double now) {
    std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
    auto it = gJuesheSkeletonMeshCache.find(actor);
    if (it == gJuesheSkeletonMeshCache.end()) {
        return 0;
    }
    if (!std::isfinite(now) || (now - it->second.timestamp) > kJuesheSkeletonMeshTtlSeconds) {
        return 0;
    }
    const uint64_t mesh = it->second.mesh;
    return IS_VALID_UVA(mesh) ? mesh : 0;
}

static uint64_t JuesheResolveSkeletonMesh(uint64_t actor, double now) {
    if (!IS_VALID_UVA(actor)) {
        return 0;
    }

    uint64_t defaultMesh = 0;
    DSReadTargetValue(actor + DFMOffsets::ACharacter::Mesh, defaultMesh);

    // A valid mesh pointer remains stable for several frames. Reuse it when
    // the actor still points at the same default mesh, avoiding repeated
    // component-layout and transform-array header reads in the hot path.
    const uint64_t cachedMesh = JuesheGetCachedSkeletonMesh(actor, now);
    if (IS_VALID_UVA(cachedMesh) &&
        (!IS_VALID_UVA(defaultMesh) || cachedMesh == defaultMesh)) {
        return cachedMesh;
    }

    if (IS_VALID_UVA(defaultMesh)) {
        // Sakura/Jueshe uses Actor + 0x3D0 directly. Prefer it first; scanning
        // created components before the default mesh can pick stale LOD/helper
        // components and is the usual cause of far-distance skeleton spikes.
        if (MeshHasJuesheComponentTransforms(defaultMesh)) {
            JuesheRememberSkeletonMesh(actor, defaultMesh, now);
            return defaultMesh;
        }
    }

    {
        std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
        auto failedIt = gJuesheSkeletonFailureCache.find(actor);
        if (failedIt != gJuesheSkeletonFailureCache.end() &&
            std::isfinite(now) &&
            (now - failedIt->second) <= kJuesheSkeletonFailureRetrySeconds) {
            return 0;
        }
    }

    // AI characters in this build can keep the render mesh behind their AI
    // controller/created components. Use the current dump bindings and resolve
    // the actual mesh more completely so bots also get skeleton lines.
    const uint64_t aiMesh = FindAIMeshFromController(actor);
    if (IS_VALID_UVA(aiMesh) && MeshHasJuesheComponentTransforms(aiMesh)) {
        JuesheRememberSkeletonMesh(actor, aiMesh, now);
        return aiMesh;
    }

    const uint64_t mesh = FindBestCharacterMeshComponent(actor, defaultMesh);
    if (IS_VALID_UVA(mesh) && MeshHasJuesheComponentTransforms(mesh)) {
        JuesheRememberSkeletonMesh(actor, mesh, now);
        return mesh;
    }

    {
        std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
        gJuesheSkeletonFailureCache[actor] = now;
    }
    return 0;
}

static bool JuesheReadSkeletonTransforms(uint64_t mesh, TArrayView64 &transforms) {
    transforms = {};
    if (!IS_VALID_UVA(mesh)) {
        return false;
    }

    return ReadRecoveredBoneTransforms(mesh, transforms);
}

static JuesheSkeletonResult JuesheDrawCachedSkeleton(ESPDrawList *drawList,
                                                    uint64_t actor,
                                                    const FMinimalViewInfo &pov,
                                                    const FVector2D &canvas,
                                                    bool drawSkeleton,
                                                    ImU32 skeletonColor,
                                                    const FVector3D *actorLocationHint)
{
    JuesheSkeletonResult result;
    ++gDetailStats.skeletons;
    const uint64_t mesh=JuesheResolveSkeletonMesh(actor,JuesheNowSeconds());
    auto read=[](uint64_t a,void *b,size_t n){return DSTargetRead(a,b,n)==0;};
    dfmdetails::Pose pose;
    TransformBlock component{};
    if(!IS_VALID_UVA(mesh) || !dfmdetails::ReadPose(read,mesh,pose) ||
       !ReadComponentTransform(mesh,component))return result;
    ++gDetailStats.poseSources[static_cast<int>(pose.source)];
    const size_t count=pose.bones.size();
    const D3DXMATRIX matrix=TransformToMatrix(component);
    std::vector<FVector3D> world(count);std::vector<FVector2D> screen(count);std::vector<uint8_t> valid(count);
    for(size_t i=0;i<count;++i){
        const auto &source=pose.bones[i];
        if(!dfmdetails::ValidTransform(source))continue;
        TransformBlock transform{};
        static_assert(sizeof(transform)==sizeof(source));
        std::memcpy(&transform,&source,sizeof(transform));
        world[i]=ProjectBoneToWorld(transform,matrix);if(!IsFiniteVector(world[i]))continue;
        if(actorLocationHint&&getDistance(world[i],*actorLocationHint)>2200.0f)continue;
        float depth=0;screen[i]=JuesheWorldToScreen(world[i],pov,canvas,&depth,false);
        if(!JuesheIsNearScreen(screen[i],canvas,depth))continue;valid[i]=1;++result.validCount;
    }
    auto aimPoint=[&](int part,size_t i) {
        if(part<DSAimPart::Head || part>=DSAimPart::Count || i>=count || !valid[i])return;
        const uint8_t bit=uint8_t{1}<<part;
        if((result.aimValidMask&bit)!=0)return;
        result.aimScreen[static_cast<size_t>(part)]=screen[i];
        result.aimValidMask|=bit;
        if(part==DSAimPart::Head) {
            result.hasHead=true;result.headWorld=world[i];result.headScreen=screen[i];
        } else if(part==DSAimPart::Chest) {
            result.hasChest=true;result.chestWorld=world[i];
        }
    };
    auto segment=[&](size_t child,size_t parent) {
        if(child>=count || parent>=count || child==parent || !valid[child] || !valid[parent])return;
        const float length=getDistance(world[child],world[parent]);
        if(!std::isfinite(length) || length<1.f || length>500.f)return;
        if(drawSkeleton && drawList)drawList->AddLine(ImVec2(screen[child].X,screen[child].Y),
            ImVec2(screen[parent].X,screen[parent].Y),skeletonColor,ScaleUI(ESPGetSkeletonThickness()));
        ++result.drawnSegments;
    };
    if(pose.tree.size()>=count) {
        for(size_t i=0;i<count;++i) {
            const std::string name=LowerCopy(ResolveBoneName(libbase,pose.tree[i].name));
            const int part=JuesheAimPartForBoneName(name);
            if(part>=0)aimPoint(part,i);
            const int parent=pose.tree[i].parent;
            if(parent>=0 && !ShouldSkipBoneName(name))segment(i,static_cast<size_t>(parent));
        }
    } else if(count>64) {
        // Original fixed joints remain usable without the optional asset tree.
        for(const auto &pair:kRecoveredSkeletonPairs)
            segment(kRecoveredSkeletonBoneIds[pair[0]],kRecoveredSkeletonBoneIds[pair[1]]);
    }
    if(count>64) {
        constexpr size_t fixedAimBones[DSAimPart::Count]={31,30,5,3,1};
        for(int part=DSAimPart::Head;part<DSAimPart::Count;++part)
            aimPoint(part,fixedAimBones[part]);
    }
    result.hasPose=result.drawnSegments>0;
    if(result.hasPose)++gDetailStats.poses;
    gDetailStats.segments+=result.drawnSegments;
    return result;
}

static bool JuesheSelectAimPoint(const JuesheSkeletonResult &skeleton,
                                 int part,
                                 const EspBoxRect &box,
                                 FVector2D &result) {
    std::array<DSAimPart::Point, DSAimPart::Count> points{};
    for(size_t index=0;index<points.size();++index) {
        points[index]={skeleton.aimScreen[index].X,skeleton.aimScreen[index].Y};
    }
    DSAimPart::Point selected{};
    if(!DSAimPart::Select(part,
                          points,
                          skeleton.aimValidMask,
                          {box.left,box.top,box.right,box.bottom},
                          selected))return false;
    result=FVector2D(selected.x,selected.y);
    return true;
}

struct JuesheLootFrameItem {
    uint64_t actor = 0;
    FVector3D worldLocation;
    std::string name;
    uint64_t itemId = 0;
    int value = 0;
    int rarity = 1;
    float distance = FLT_MAX;
    uint8_t countKnownMask = 0;
    uint8_t countPositiveMask = 0;
};

struct JuesheLootCacheEntry {
    JuesheLootFrameItem item;
    double lastSeen = 0.0;
    uint8_t missingSnapshots = 0;
    uint8_t countEverPositiveMask = 0;
    std::array<uint8_t, 2> countZeroSnapshots{};
    uint8_t depletedSignalMask = 0;
    bool depleted = false;
};

static std::shared_ptr<const ESPLootValuePanelSnapshot>
    gJuesheLootValuePanelSnapshot =
        std::make_shared<const ESPLootValuePanelSnapshot>();
static std::mutex gJuesheLootCacheMutex;
static std::unordered_map<uint64_t, JuesheLootCacheEntry> gJuesheLootCache;
static uint64_t gJuesheLootCacheLevel = 0;
static double gJuesheLootCacheLastPrune = 0.0;
static std::atomic<double> gJuesheLootPanelLastPublish{0.0};
static std::atomic_bool gJuesheLootRuntimeActive{false};

static std::shared_ptr<const ESPLootValuePanelSnapshot>
JuesheEmptyLootPanelSnapshot() {
    static const std::shared_ptr<const ESPLootValuePanelSnapshot> empty =
        std::make_shared<const ESPLootValuePanelSnapshot>();
    return empty;
}

static void JuesheClearLootPanelSnapshot() {
    const std::shared_ptr<const ESPLootValuePanelSnapshot> empty =
        JuesheEmptyLootPanelSnapshot();
    const std::shared_ptr<const ESPLootValuePanelSnapshot> current =
        std::atomic_load_explicit(&gJuesheLootValuePanelSnapshot,
                                  std::memory_order_acquire);
    if (current != empty) {
        std::atomic_store_explicit(&gJuesheLootValuePanelSnapshot,
                                   empty,
                                   std::memory_order_release);
    }
    gJuesheLootPanelLastPublish.store(0.0, std::memory_order_release);
}

static void JuesheClearLootRuntimeState() {
    if (gJuesheLootRuntimeActive.exchange(false,
                                          std::memory_order_acq_rel)) {
        std::lock_guard<std::mutex> lock(gJuesheLootCacheMutex);
        gJuesheLootCache.clear();
        gJuesheLootCache.rehash(0);
        gJuesheLootCacheLevel = 0;
        gJuesheLootCacheLastPrune = 0.0;
    }
    JuesheClearLootPanelSnapshot();
}

static std::vector<JuesheLootFrameItem> JuesheUpdateLootCache(
    uint64_t level,
    const FMinimalViewInfo &pov,
    float maxDistanceMeters,
    int minValue,
    int minRarity,
    const std::vector<JuesheLootFrameItem> &observed,
    const std::unordered_set<uint64_t> &liveLootActors,
    bool actorSnapshotComplete,
    double now) {
    std::lock_guard<std::mutex> lock(gJuesheLootCacheMutex);
    if (!gEspHUDVisible.load(std::memory_order_acquire) ||
        !gEspMasterEnabled.load(std::memory_order_acquire) ||
        !gEspLootEnabled.load(std::memory_order_acquire)) {
        gJuesheLootCache.clear();
        gJuesheLootCache.rehash(0);
        gJuesheLootCacheLevel = 0;
        gJuesheLootCacheLastPrune = 0.0;
        gJuesheLootRuntimeActive.store(false, std::memory_order_release);
        return {};
    }
    gJuesheLootRuntimeActive.store(true, std::memory_order_release);
    if (gJuesheLootCacheLevel != level) {
        gJuesheLootCache.clear();
        gJuesheLootCacheLevel = level;
        gJuesheLootCacheLastPrune = now;
    }
    for (const JuesheLootFrameItem &item : observed) {
        if (item.actor == 0 || item.name.empty() || item.value <= 0) continue;
        JuesheLootCacheEntry &entry = gJuesheLootCache[item.actor];

        // Pickup actors can remain in the level after their inventory has been
        // consumed. Use a positive-to-zero transition instead of treating an
        // absolute zero as empty, because some valid single-item actors expose
        // zero through one of the two count layouts from their first snapshot.
        for (size_t signalIndex = 0;
             signalIndex < entry.countZeroSnapshots.size();
             ++signalIndex) {
            const uint8_t signal = (uint8_t)(1u << signalIndex);
            if ((item.countKnownMask & signal) == 0) {
                continue;
            }
            if ((item.countPositiveMask & signal) != 0) {
                entry.countEverPositiveMask |= signal;
                entry.countZeroSnapshots[signalIndex] = 0;
                entry.depletedSignalMask &= (uint8_t)~signal;
                continue;
            }
            if ((entry.countEverPositiveMask & signal) == 0) {
                continue;
            }
            uint8_t &zeroSnapshots = entry.countZeroSnapshots[signalIndex];
            if (zeroSnapshots < UINT8_MAX) {
                ++zeroSnapshots;
            }
            if (zeroSnapshots >= 2) {
                entry.depletedSignalMask |= signal;
            }
        }
        entry.depleted = entry.depletedSignalMask != 0;

        entry.item = item;
        entry.lastSeen = now;
        entry.missingSnapshots = 0;
    }

    // The actor scan is global and does not depend on camera direction or
    // cover. Keep live actors cached behind walls, but remove an entry once two
    // complete snapshots agree that its loot actor has gone away or become
    // invalid. The second snapshot avoids flicker from one transient read.
    for (auto it = gJuesheLootCache.begin();
         it != gJuesheLootCache.end();) {
        const bool observedNow = it->second.lastSeen == now;
        const bool actorStillLive =
            liveLootActors.find(it->first) != liveLootActors.end();
        if (observedNow || actorStillLive) {
            it->second.missingSnapshots = 0;
            ++it;
            continue;
        }
        if (!actorSnapshotComplete) {
            ++it;
            continue;
        }
        if (it->second.missingSnapshots < UINT8_MAX) {
            ++it->second.missingSnapshots;
        }
        if (it->second.missingSnapshots >= 2) {
            it = gJuesheLootCache.erase(it);
        } else {
            ++it;
        }
    }

    constexpr double kMaximumUnseenLifetime = 45.0 * 60.0;
    constexpr double kPruneInterval = 5.0;
    if (now - gJuesheLootCacheLastPrune >= kPruneInterval) {
        for (auto it = gJuesheLootCache.begin();
             it != gJuesheLootCache.end();) {
            if (now - it->second.lastSeen > kMaximumUnseenLifetime) {
                it = gJuesheLootCache.erase(it);
            } else {
                ++it;
            }
        }
        gJuesheLootCacheLastPrune = now;
    }

    constexpr size_t kMaximumCachedLoot = 2048;
    constexpr size_t kTrimmedCachedLoot = 1792;
    if (gJuesheLootCache.size() > kMaximumCachedLoot) {
        std::vector<std::pair<double, uint64_t>> recency;
        recency.reserve(gJuesheLootCache.size());
        for (const auto &pair : gJuesheLootCache) {
            recency.emplace_back(pair.second.lastSeen, pair.first);
        }
        const size_t removeCount = recency.size() - kTrimmedCachedLoot;
        std::nth_element(recency.begin(),
                         recency.begin() + removeCount,
                         recency.end(),
                         [](const auto &left, const auto &right) {
                             return left.first < right.first;
                         });
        for (size_t index = 0; index < removeCount; ++index) {
            gJuesheLootCache.erase(recency[index].second);
        }
    }

    std::vector<JuesheLootFrameItem> visible;
    visible.reserve(gJuesheLootCache.size());
    for (const auto &pair : gJuesheLootCache) {
        if (pair.second.depleted) {
            continue;
        }
        JuesheLootFrameItem item = pair.second.item;
        item.distance = getDistance(item.worldLocation, pov.Location) / 100.0f;
        if (!std::isfinite(item.distance) || item.distance <= 0.0f ||
            item.distance > maxDistanceMeters || item.value < minValue ||
            item.rarity < minRarity) {
            continue;
        }
        visible.push_back(std::move(item));
    }
    return visible;
}

std::shared_ptr<const ESPLootValuePanelSnapshot>
ESPGetLootValuePanelSnapshot() {
    return std::atomic_load_explicit(&gJuesheLootValuePanelSnapshot,
                                     std::memory_order_acquire);
}

static void JueshePublishLootValuePanel(
    const std::vector<JuesheLootFrameItem> &items,
    double now = 0.0) {
    if (items.empty() ||
        !gEspHUDVisible.load(std::memory_order_acquire) ||
        !gEspMasterEnabled.load(std::memory_order_acquire) ||
        !gEspLootEnabled.load(std::memory_order_acquire) ||
        !gEspLootValuePanelEnabled.load(std::memory_order_acquire)) {
        JuesheClearLootPanelSnapshot();
        return;
    }

    constexpr double kPanelPublishInterval = 0.25;
    const double lastPublish =
        gJuesheLootPanelLastPublish.load(std::memory_order_acquire);
    if (std::isfinite(now) && now > 0.0 && lastPublish > 0.0 &&
        now - lastPublish < kPanelPublishInterval) {
        return;
    }

    std::unordered_map<std::string, size_t> indices;
    std::vector<ESPLootValuePanelEntry> grouped;
    const size_t expectedCategories = std::min<size_t>(items.size(), 256);
    indices.reserve(expectedCategories);
    grouped.reserve(expectedCategories);
    for (const JuesheLootFrameItem &item : items) {
        if (item.name.empty() || item.value <= 0) continue;
        const std::string key = item.name;
        auto existing = indices.find(key);
        if (existing == indices.end()) {
            ESPLootValuePanelEntry entry;
            entry.name = item.name;
            entry.itemId = item.itemId;
            entry.unitValue = item.value;
            entry.totalValue = item.value;
            entry.count = 1;
            entry.rarity = item.rarity;
            entry.nearestDistance = item.distance;
            indices.emplace(key, grouped.size());
            grouped.push_back(std::move(entry));
            continue;
        }

        ESPLootValuePanelEntry &entry = grouped[existing->second];
        entry.count += 1;
        const int64_t combined = (int64_t)entry.totalValue + item.value;
        entry.totalValue = (int)std::min<int64_t>(combined, INT32_MAX);
        entry.unitValue = std::max(entry.unitValue, item.value);
        entry.rarity = std::max(entry.rarity, item.rarity);
        entry.nearestDistance = std::min(entry.nearestDistance, item.distance);
    }

    const auto higherValue = [](const ESPLootValuePanelEntry &left,
                                const ESPLootValuePanelEntry &right) {
        if (left.totalValue != right.totalValue) {
            return left.totalValue > right.totalValue;
        }
        if (left.unitValue != right.unitValue) {
            return left.unitValue > right.unitValue;
        }
        return left.name < right.name;
    };
    constexpr size_t kMaximumPublishedCategories = 24;
    const size_t totalCategories = grouped.size();
    if (grouped.size() > kMaximumPublishedCategories) {
        std::partial_sort(grouped.begin(),
                          grouped.begin() + kMaximumPublishedCategories,
                          grouped.end(),
                          higherValue);
        grouped.resize(kMaximumPublishedCategories);
    } else {
        std::stable_sort(grouped.begin(), grouped.end(), higherValue);
    }

    auto snapshot = std::make_shared<ESPLootValuePanelSnapshot>();
    snapshot->entries = std::move(grouped);
    snapshot->totalCategories = totalCategories;
    const std::shared_ptr<const ESPLootValuePanelSnapshot> published = snapshot;
    std::atomic_store_explicit(&gJuesheLootValuePanelSnapshot,
                               published,
                               std::memory_order_release);
    if (std::isfinite(now) && now > 0.0) {
        gJuesheLootPanelLastPublish.store(now, std::memory_order_release);
    }
}

enum class JuesheLootActorState : uint8_t {
    NotLoot = 0,
    Invalid = 1,
    Present = 2,
};

static JuesheLootActorState JuesheReadLootActor(
    uint64_t actor,
    const FMinimalViewInfo &pov,
    int minValue,
    int minRarity,
    float maxDistanceMeters,
    JuesheLootFrameItem &item) {
    if (!IS_VALID_UVA(actor) || !IsJuesheLootActor(actor)) {
        return JuesheLootActorState::NotLoot;
    }
    item.actor = actor;
    if (!JuesheReadActorLocation(actor, item.worldLocation)) {
        return JuesheLootActorState::Invalid;
    }

    uint64_t tableItemId = 0;
    const DeltaForceLootItemInfo *tableInfo =
        ReadJuesheLootTableInfo(actor, &tableItemId);
    item.itemId = tableItemId;
    // Only publish canonical table entries. Runtime FName fallbacks include
    // internal class names and can also contain malformed text on stale rows.
    if (!tableInfo || !tableInfo->name || tableInfo->name[0] == '\0') {
        return JuesheLootActorState::Invalid;
    }

    item.value=std::max(0,tableInfo->value);
    item.rarity=ClampIntValue(tableInfo->level,1,6);

    item.name = tableInfo->name;

    // Both layouts exist in recovered builds. Successful bounded reads become
    // transition signals in the cache; no single zero value is used by itself.
    constexpr uint8_t kStackCountSignal = 1u << 0;
    constexpr uint8_t kInlineItemCountSignal = 1u << 1;
    constexpr int32_t kMaximumReasonableStackCount = 1000000;
    const auto readCountSignal = [&](uint64_t address, uint8_t signal) {
        int32_t count = 0;
        if (DSReadTargetValue(address, count) &&
            count >= 0 && count <= kMaximumReasonableStackCount) {
            item.countKnownMask |= signal;
            if (count > 0) {
                item.countPositiveMask |= signal;
            }
        }
    };
    readCountSignal(actor + DFMOffsets::APickupBase::StackCount,
                    kStackCountSignal);
    readCountSignal(actor + DFMOffsets::AInventoryPickup::PickupItemInfo +
                        DFMOffsets::FInventoryItemInfo::ItemCount,
                    kInlineItemCountSignal);

    item.distance = getDistance(item.worldLocation, pov.Location) / 100.0f;
    if (!std::isfinite(item.distance) || item.distance <= 0.0f ||
        item.distance > maxDistanceMeters) {
        item.name.clear();
        return JuesheLootActorState::Present;
    }

    if (item.rarity < minRarity || item.value < minValue) {
        item.name.clear();
    }
    return JuesheLootActorState::Present;
}

static void JuesheDrawLootItem(ESPDrawList *drawList,
                               const JuesheLootFrameItem &item,
                               const FMinimalViewInfo &pov,
                               const FVector2D &canvas) {
    if (!drawList || item.name.empty()) return;
    float depth = 0.0f;
    const FVector2D screen = JuesheWorldToScreen(item.worldLocation,
                                                 pov,
                                                 canvas,
                                                 &depth,
                                                 false);
    if (!JuesheIsOnScreen(screen, canvas, depth)) return;

    char label[384] = {};
    snprintf(label,
             sizeof(label),
             "%s %.1fw",
             item.name.c_str(),
             item.value / 10000.0f);
    DrawOutlinedText(drawList,
                     label,
                     ImVec2(screen.X, screen.Y),
                     LootRarityColor(item.rarity, 245),
                     ScaleUI(8.0f * ESPGetLootTextScale()),
                     true);
}

enum class JuesheContainerActorState : uint8_t {
    NotContainer = 0,
    Invalid,
    Present,
};

struct JuesheContainerFrameItem {
    uint64_t actor = 0;
    FVector3D worldLocation = FVector3D::Zero();
    DeltaForceContainerType type = DeltaForceContainerType::OtherContainer;
    bool opened = false;
    float distance = 0.0f;
    std::string name;
};

static std::string JuesheTrimContainerName(std::string value) {
    while (!value.empty() &&
           std::isspace(static_cast<unsigned char>(value.front()))) {
        value.erase(value.begin());
    }
    while (!value.empty() &&
           std::isspace(static_cast<unsigned char>(value.back()))) {
        value.pop_back();
    }
    return value;
}

// The authoritative InventoryPickup_DeadBody actor may be exposed through
// two proxies. One proxy often has only the generic label, while another has
// either "玩家名的死亡盒" (current SDK path) or the old "死亡盒: 玩家名"
// spelling. Return the owner key so those representations collapse to one
// marker without merging two nearby players' real death boxes.
static std::string JuesheDeathBoxOwnerKey(const std::string &name) {
    const std::string trimmed = JuesheTrimContainerName(name);
    static const std::string kGeneric =
        "\xE6\xAD\xBB\xE4\xBA\xA1\xE7\x9B\x92";
    static const std::string kSuffix =
        "\xE7\x9A\x84\xE6\xAD\xBB\xE4\xBA\xA1\xE7\x9B\x92";
    static const std::string kPrefix =
        "\xE6\xAD\xBB\xE4\xBA\xA1\xE7\x9B\x92:";
    if (trimmed.empty() || trimmed == kGeneric ||
        trimmed == "DeathBox" || trimmed == "deathbox") {
        return {};
    }
    if (trimmed.size() >= kSuffix.size() &&
        trimmed.compare(trimmed.size() - kSuffix.size(),
                        kSuffix.size(),
                        kSuffix) == 0) {
        return JuesheTrimContainerName(
            trimmed.substr(0, trimmed.size() - kSuffix.size()));
    }
    if (trimmed.size() > kPrefix.size() &&
        trimmed.compare(0, kPrefix.size(), kPrefix) == 0) {
        return JuesheTrimContainerName(trimmed.substr(kPrefix.size()));
    }
    return trimmed;
}

static bool JuesheDeathBoxNamesShareBody(const std::string &existing,
                                         const std::string &incoming) {
    const std::string existingOwner = JuesheDeathBoxOwnerKey(existing);
    const std::string incomingOwner = JuesheDeathBoxOwnerKey(incoming);
    // A generic proxy has no owner identity; it is safe to merge it with the
    // named proxy at the same position. Two different named owners remain
    // separate so adjacent death boxes are never collapsed.
    return existingOwner.empty() || incomingOwner.empty() ||
           existingOwner == incomingOwner;
}

static bool JuesheDeathBoxNameIsPreferred(const std::string &name) {
    return !JuesheDeathBoxOwnerKey(name).empty();
}

static bool JuesheContainerItemsShareMarker(
    const JuesheContainerFrameItem &existing,
    const JuesheContainerFrameItem &incoming) {
    if (existing.actor != 0 && existing.actor == incoming.actor) {
        return true;
    }
    if (!IsFiniteVector(existing.worldLocation) ||
        !IsFiniteVector(incoming.worldLocation)) {
        return false;
    }

    const float dx = existing.worldLocation.X - incoming.worldLocation.X;
    const float dy = existing.worldLocation.Y - incoming.worldLocation.Y;
    const float dz = existing.worldLocation.Z - incoming.worldLocation.Z;
    constexpr float kContainerProxyMergeRadiusCentimeters = 50.0f;
    if ((dx * dx + dy * dy + dz * dz) >
        kContainerProxyMergeRadiusCentimeters *
            kContainerProxyMergeRadiusCentimeters) {
        return false;
    }

    const bool existingIsDeathBox =
        existing.type == DeltaForceContainerType::DeathBox;
    const bool incomingIsDeathBox =
        incoming.type == DeltaForceContainerType::DeathBox;
    if (existing.type == incoming.type) {
        if (existingIsDeathBox &&
            !JuesheDeathBoxNamesShareBody(existing.name, incoming.name)) {
            return false;
        }
        return true;
    }

    // Some maps expose a generic proxy beside the authoritative open-box
    // actor. Merge only a conflicting opened state; never merge two adjacent
    // death boxes or two unrelated containers with the same state.
    return !existingIsDeathBox && !incomingIsDeathBox &&
        existing.opened != incoming.opened;
}

static void JuesheMergeContainerFrameItem(
    std::vector<JuesheContainerFrameItem> &items,
    JuesheContainerFrameItem incoming) {
    for (JuesheContainerFrameItem &existing : items) {
        if (!JuesheContainerItemsShareMarker(existing, incoming)) continue;

        existing.opened = existing.opened || incoming.opened;
        if (existing.type == DeltaForceContainerType::DeathBox &&
            JuesheDeathBoxNameIsPreferred(incoming.name) &&
            !JuesheDeathBoxNameIsPreferred(existing.name)) {
            existing.name = std::move(incoming.name);
        } else if (existing.name.empty() && !incoming.name.empty()) {
            existing.name = std::move(incoming.name);
        }
        if (existing.distance <= 0.0f && incoming.distance > 0.0f) {
            existing.distance = incoming.distance;
        }
        return;
    }
    items.push_back(std::move(incoming));
}

static DeltaForceContainerType JueshePickupBoxType(uint8_t rawType) {
    switch (rawType) {
        case 0: return DeltaForceContainerType::DefaultBox;
        case 1: return DeltaForceContainerType::WeaponBox;
        case 2: return DeltaForceContainerType::ArmorBox;
        case 3: return DeltaForceContainerType::SundriesBox;
        case 4: return DeltaForceContainerType::StrongholdBox;
        case 5: return DeltaForceContainerType::GiftBox;
        default: return DeltaForceContainerType::OtherContainer;
    }
}

static DeltaForceContainerType JuesheSingleItemContainerType(uint8_t rawType) {
    switch (rawType) {
        case 1: return DeltaForceContainerType::Fridge;
        case 2: return DeltaForceContainerType::SingleWeaponBox;
        case 3: return DeltaForceContainerType::Cabinet;
        case 4: return DeltaForceContainerType::TrashCan;
        case 5: return DeltaForceContainerType::ShippingContainer;
        case 6: return DeltaForceContainerType::SafeBox;
        case 7: return DeltaForceContainerType::MixerTruck;
        case 8: return DeltaForceContainerType::PAKMachine;
        case 9: return DeltaForceContainerType::ItemHeap;
        case 10: return DeltaForceContainerType::DeltaShell;
        case 11: return DeltaForceContainerType::JailToilet;
        case 12: return DeltaForceContainerType::LotteryContainer;
        case 13: return DeltaForceContainerType::ReplacementContainer;
        case 14: return DeltaForceContainerType::FirecrackerLauncher;
        case 15: return DeltaForceContainerType::FootballGoalReward;
        default: return DeltaForceContainerType::OtherContainer;
    }
}

static JuesheContainerActorState JuesheReadContainerActor(
    uint64_t actor,
    uint64_t baseAddress,
    const FMinimalViewInfo &pov,
    float maxDistanceMeters,
    bool readDetails,
    JuesheContainerFrameItem &item) {
    const JuesheContainerClassKind classKind =
        JuesheContainerClassForActor(actor, baseAddress);
    if (classKind == JuesheContainerClassKind::None) {
        return JuesheContainerActorState::NotContainer;
    }

    item.actor = actor;
    switch (classKind) {
        case JuesheContainerClassKind::DeadBody:
            item.type = DeltaForceContainerType::DeathBox;
            break;
        case JuesheContainerClassKind::OpenBox:
        case JuesheContainerClassKind::PickupContainer:
            item.type = JueshePickupBoxType(Read<uint8_t>(
                actor + DFMOffsets::AInventoryPickupContainer::PickupBoxType));
            break;
        case JuesheContainerClassKind::SingleItemContainer:
            item.type = JuesheSingleItemContainerType(Read<uint8_t>(
                actor + DFMOffsets::AInteractorSingleItemContainer::SIContainerType));
            break;
        case JuesheContainerClassKind::InteractorContainer:
            // Do not classify every InteractorBase as a container.  The dump
            // exposes a dedicated byte for ammo boxes; other generic
            // interactors have no authoritative open-state field.
            if (!ReadReplicatedBool(actor, DFMOffsets::AInteractorBase::bIsAmmoBox)) {
                return JuesheContainerActorState::NotContainer;
            }
            item.type = DeltaForceContainerType::AmmoBox;
            break;
        case JuesheContainerClassKind::None:
            return JuesheContainerActorState::NotContainer;
    }

    // Even with drawing disabled, an exact container class must be consumed
    // before the ground-loot class checks.
    if (!readDetails) {
        return JuesheContainerActorState::Present;
    }

    if (!JuesheReadActorLocation(actor, item.worldLocation)) {
        ++gDetailStats.containerPositionFailed;
        return JuesheContainerActorState::Invalid;
    }
    item.distance = getDistance(item.worldLocation, pov.Location) / 100.0f;
    if (!std::isfinite(item.distance) || item.distance <= 0.0f ||
        item.distance > maxDistanceMeters) {
        ++gDetailStats.containerRangeFailed;
        return JuesheContainerActorState::Present;
    }

    switch (classKind) {
        case JuesheContainerClassKind::DeadBody: {
            const bool isEmpty = ReadReplicatedBool(
                actor, DFMOffsets::AInventoryPickupContainer::bIsEmpty);
            const bool looted = ReadReplicatedBool(
                actor, DFMOffsets::AInventoryPickupDeadBody::bLooted);
            item.opened = looted;
            if (!DeltaForceDeathBoxVisible(isEmpty, looted)) {
                item.name.clear();
                return JuesheContainerActorState::Invalid;
            }
            auto read=[](uint64_t address,void *buffer,size_t size){
                return DSTargetRead(address,buffer,size)==0;
            };
            const std::string playerName =
                dfmdetails::DeadBodyPlayerName(read,actor);
            item.name = IsValidNameText(playerName)
                ? playerName + "的死亡盒"
                : std::string("死亡盒");
            break;
        }
        case JuesheContainerClassKind::OpenBox:
            item.opened =
                ReadReplicatedBool(actor,
                    DFMOffsets::AInventoryPickupOpenBox::bHasOpened) ||
                ReadReplicatedBool(actor,
                    DFMOffsets::AInventoryPickupOpenBox::bIsOpened);
            item.name = DeltaForceContainerTypeName(item.type);
            break;
        case JuesheContainerClassKind::PickupContainer:
        {
            const TArrayView64 searchDonePlayers = Read<TArrayView64>(
                actor + DFMOffsets::AInventoryPickupContainer::SearchDonePlayers);
            const uint64_t lastLootingPlayer = Read<uint64_t>(
                actor + DFMOffsets::AInventoryPickupContainer::LastLootingPlayer);
            item.opened =
                ReadReplicatedBool(actor,
                    DFMOffsets::AInventoryPickupContainer::ExtraRepInfo) ||
                ReadReplicatedBool(actor,
                    DFMOffsets::AInventoryPickupContainer::bClientSearchDone) ||
                lastLootingPlayer != 0 ||
                (searchDonePlayers.count > 0 &&
                 searchDonePlayers.count <= 256 &&
                 IS_VALID_UVA(searchDonePlayers.data));
            item.name = DeltaForceContainerTypeName(item.type);
            break;
        }
        case JuesheContainerClassKind::SingleItemContainer:
            item.opened =
                ReadReplicatedBool(actor,
                    DFMOffsets::AInteractorSingleItemContainer::bFirstOpened) ||
                ReadReplicatedBool(actor,
                    DFMOffsets::AInteractorSingleItemContainer::bFinished) ||
                ReadReplicatedBool(actor,
                    DFMOffsets::AInteractorSingleItemContainer::bSafeBoxUnlocked);
            item.name = DeltaForceContainerTypeName(item.type);
            break;
        case JuesheContainerClassKind::InteractorContainer:
            item.opened = false;
            item.name = DeltaForceContainerTypeName(item.type);
            break;
        case JuesheContainerClassKind::None:
            return JuesheContainerActorState::NotContainer;
    }
    return JuesheContainerActorState::Present;
}

static void JuesheDrawContainer(ESPDrawList *drawList,
                                const JuesheContainerFrameItem &item,
                                const FMinimalViewInfo &pov,
                                const FVector2D &canvas) {
    if (!drawList || !gEspRenderFont || item.name.empty() ||
        !IsFiniteVector(item.worldLocation) || !std::isfinite(item.distance)) {
        return;
    }

    float depth = 0.0f;
    const FVector2D screen = JuesheWorldToScreen(item.worldLocation,
                                                 pov,
                                                 canvas,
                                                 &depth,
                                                 true);
    if (!JuesheIsOnScreen(screen, canvas, depth)) {
        ++gDetailStats.containerProjectionFailed;
        return;
    }
    ++gDetailStats.containersDrawn;

    const char *statusText = item.opened ? "[已打开] " : "[未开启] ";
    char nameAndDistance[256] = {};
    snprintf(nameAndDistance,
             sizeof(nameAndDistance),
             "%s [%.0fm]",
             item.name.c_str(),
             item.distance);
    const float fontSize = ScaleUI(9.0f * ESPGetLootTextScale());
    const float statusWidth = gEspRenderFont->CalcTextSizeA(
        fontSize, FLT_MAX, 0.0f, statusText).x;
    const float nameWidth = gEspRenderFont->CalcTextSizeA(
        fontSize, FLT_MAX, 0.0f, nameAndDistance).x;
    const float startX = screen.X - (statusWidth + nameWidth) * 0.5f;
    const ImU32 statusColor = item.opened
        ? IM_COL32(64, 220, 116, 255)
        : IM_COL32(255, 158, 52, 255);

    DrawOutlinedText(drawList,
                     statusText,
                     ImVec2(startX, screen.Y),
                     statusColor,
                     fontSize,
                     false);
    DrawOutlinedText(drawList,
                     nameAndDistance,
                     ImVec2(startX + statusWidth, screen.Y),
                     IM_COL32(255, 255, 255, 255),
                     fontSize,
                     false);
}

static bool ESPReportStage(espdiagnostics::Stage stage, const char *format, ...) {
    espdiagnostics::Current.store(stage, std::memory_order_relaxed);
    static espdiagnostics::LogGate gate;
    static std::mutex gateMutex;
    {
        std::lock_guard<std::mutex> lock(gateMutex);
        if (!gate.Take(stage, JuesheNowSeconds())) return false;
    }
    char detail[1536] = {};
    va_list args; va_start(args, format); vsnprintf(detail, sizeof(detail), format, args); va_end(args);
    const DSTargetSnapshot target = DSTargetGetSnapshot();
    DSDiagnosticsLog("esp", "stage=%s pid=%d base=0x%llx generation=%llu %s",
        espdiagnostics::Name(stage), target.pid, (unsigned long long)target.imageBase,
        (unsigned long long)target.generation, detail);
    return true;
}

static void ESPReportEntitySample(const char *kind,uint64_t actor,uint64_t base) {
    if (!dfmreader::Valid(actor)) return;
    const uint64_t cls=CanonicalObjectPointer(Read<uint64_t>(actor+DFMOffsets::UObject::ClassPrivate));
    const uint32_t id=Read<uint32_t>(cls+DFMOffsets::UObject::NamePrivate);
    std::string chain;
    std::array<uint64_t,12> seen{};
    uint64_t current=cls;
    for(size_t i=0;i<seen.size() && dfmreader::Valid(current);++i) {
        if(std::find(seen.begin(),seen.begin()+i,current)!=seen.begin()+i) {chain+=" [cycle]";break;}
        seen[i]=current;
        auto name=ResolveObjectName(current,base);
        if(i)chain+=" > ";
        chain+=name.empty()?"?":name.substr(0,80);
        current=CanonicalObjectPointer(Read<uint64_t>(current+DFMOffsets::UStruct::SuperStruct));
    }
    DSDiagnosticsLog("entity", "%s actor=0x%llx class=0x%llx name_id=%u chain=%s mesh=0x%llx movement=0x%llx capsule=0x%llx",
        kind,(unsigned long long)actor,(unsigned long long)cls,id,chain.c_str(),
        (unsigned long long)Read<uint64_t>(actor+DFMOffsets::ACharacter::Mesh),
        (unsigned long long)Read<uint64_t>(actor+DFMOffsets::ACharacter::CharacterMovement),
        (unsigned long long)Read<uint64_t>(actor+DFMOffsets::ACharacter::CapsuleComponent));
}

static auto gSceneDiscovery=std::make_shared<huddiscovery::Latest<dfmscene::Snapshot>>();
// Only the single discovery worker touches this catalog. Class pointers remain
// stable for a target generation, so known routes never need to be rebuilt at
// every scan.
static dfmscene::ClassCatalog gSceneClassCatalog;

static std::shared_ptr<const dfmscene::Snapshot> JuesheScene(huddiscovery::Scope scope,double now) {
    auto mailbox=gSceneDiscovery;
    const auto request=mailbox->Begin(scope,now);
    if(request) {
        const auto ticket=*request;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
            @autoreleasepool {
                const double started=JuesheNowSeconds();
                std::shared_ptr<const dfmscene::Snapshot> result;
                DSTargetBeginFrame();
                struct EndFrame {~EndFrame(){DSTargetEndFrame();}} endFrame;
                auto read=[&](uint64_t address,void *out,size_t length) {
                    if(!mailbox->Current(ticket)||DSTargetGetGeneration()!=ticket.scope.generation) {
                        std::memset(out,0,length);return false;
                    }
                    return DSTargetRead(address,out,length)==0;
                };
                try {
                    double batchStarted=JuesheNowSeconds();
                    double maxBatchMilliseconds=0.0;
                    unsigned batches=0;
                    auto yield=[&](size_t) {
                        const double ended=JuesheNowSeconds();
                        maxBatchMilliseconds=std::max(maxBatchMilliseconds,
                            (ended-batchStarted)*1000.0);
                        ++batches;
                        // Short metadata bursts keep page-table/cache bandwidth
                        // available for the 120 Hz camera, position and bones.
                        std::this_thread::sleep_for(std::chrono::microseconds(
                            dfmscene::DiscoveryYieldMicroseconds));
                        batchStarted=JuesheNowSeconds();
                    };
                    const auto discovered=dfmreader::CollectActorsBatched(
                        read,ticket.scope.world,ticket.scope.level,yield,
                        dfmscene::DiscoveryBatchSize);
                    if(mailbox->Current(ticket)&&DSTargetGetGeneration()==ticket.scope.generation) {
                        std::unordered_map<uint32_t,std::string> names;
                        auto resolve=[&](uint64_t object) {
                            uint32_t id=0;if(!read(object+DFMOffsets::UObject::NamePrivate,&id,sizeof(id)))return std::string{};
                            auto it=names.find(id);if(it!=names.end())return it->second;
                            return names.emplace(id,dfmreader::Name(read,ticket.scope.base,id)).first->second;
                        };
                        gSceneClassCatalog.Reset(ticket.scope.generation);
                        auto selected=std::make_shared<dfmscene::Snapshot>(
                            dfmscene::SelectBatched(read,discovered,resolve,
                                &gSceneClassCatalog,yield,
                                dfmscene::DiscoveryBatchSize));
                        selected->scanMilliseconds=(JuesheNowSeconds()-started)*1000.0;
                        selected->maxBatchMilliseconds=maxBatchMilliseconds;
                        selected->scanBatches=batches;
                        selected->classCatalogSize=gSceneClassCatalog.entries.size();
                        static std::atomic_uint scanLogCounter{0};
                        if((scanLogCounter.fetch_add(1,std::memory_order_relaxed)&7u)==0u) {
                            DSDiagnosticsLog("discovery",
                                "source=%zu candidates=%zu scan_ms=%.3f max_batch_ms=%.3f batches=%u classes=%zu",
                                selected->sourceActors,selected->actors.size(),
                                selected->scanMilliseconds,selected->maxBatchMilliseconds,
                                selected->scanBatches,selected->classCatalogSize);
                        }
                        if(DSTargetGetGeneration()==ticket.scope.generation)result=std::move(selected);
                    }
                } catch(const std::exception &error) {
                    DSDiagnosticsLog("discovery","failed=%s",error.what());
                }
                mailbox->Complete(ticket,std::move(result),JuesheNowSeconds());
            }
        });
    }
    return mailbox->Get(scope,now);
}

namespace {

class DSTargetFrameMemory final : public DSNativeAim::Memory {
public:
    bool read(uint64_t address, void *buffer, size_t size) override {
        return DSTargetRead(address, buffer, size) == 0;
    }

    bool write(uint64_t address, const void *buffer, size_t size) override {
        return DSTargetWrite(address, buffer, size) == 0;
    }
};

void TickNativeAimAssist(DSNativeAim::Memory &memory,
                         bool initialized,
                         int workerIndex,
                         uint64_t rootObject,
                         uint64_t generation,
                         bool targetInRange) {
    if (workerIndex != 0) return;
    EnsureFeatureSettingsLoaded();

    DSNativeAim::Config config;
    config.enabled = initialized &&
        gEspAimEnabled.load(std::memory_order_relaxed);
    config.targetInRange = targetInRange;
    config.adsEnabled = gEspAimADSEnabled.load(std::memory_order_relaxed);
    config.hipEnabled = gEspAimHipEnabled.load(std::memory_order_relaxed);
    config.fovRange = ClampFloatValue(
        gEspAimFovRange.load(std::memory_order_relaxed), 5.0f, 300.0f);
    const float strength = ClampFloatValue(
        gEspAimStrength.load(std::memory_order_relaxed), 0.10f, 5.00f);
    config.speedX = strength;
    config.speedY = strength;

    static std::mutex controllerMutex;
    static DSNativeAim::Controller controller;
    std::lock_guard<std::mutex> lock(controllerMutex);
    (void)controller.tick(memory,
                          config.enabled ? rootObject : 0,
                          generation,
                          config);
}

struct NativeAimFrameUpdate {
    DSNativeAim::Memory *memory = nullptr;
    bool initialized = false;
    int workerIndex = 0;
    uint64_t generation = 0;
    uint64_t rootObject = 0;
    bool targetInRange = false;

    ~NativeAimFrameUpdate() {
        if (!memory) return;
        TickNativeAimAssist(*memory,
                            initialized,
                            workerIndex,
                            rootObject,
                            generation,
                            targetInRange);
    }
};

} // namespace

bool ESPBuildFrame(ESPDrawList *draw_list,
                   const ImVec2 &displaySize,
                   ImFont *font,
                   int workerIndex,
                   int workerCount,
                   bool publishStats,
                   ESPFrameStatsAccumulator *statsAccumulator) {
    gDetailStats = {};
    gEspRenderDisplaySize = displaySize;
    gEspRenderFont = font;

    const bool initialized =
        __atomic_load_n(&g_initialized, __ATOMIC_ACQUIRE);
    EnsureFeatureSettingsLoaded();
    const uint64_t targetGeneration = DSTargetGetGeneration();
    const bool aimRequested = workerIndex == 0 &&
        gEspAimEnabled.load(std::memory_order_relaxed);
    const bool drawReady =
        DSMemoryIsReady() &&
        gEspHUDVisible.load(std::memory_order_acquire) &&
        initialized && ESPGetMasterEnabled() && draw_list && font;
    if (!drawReady && !aimRequested) {
        // Keep the disable/restore transition on the same frame backend even
        // when the HUD is hidden. No actor scan is performed in this branch.
        if (initialized && DSMemoryIsReady()) {
            DSTargetBeginFrame();
            DSTargetFrameMemory frameMemory;
            TickNativeAimAssist(frameMemory,
                                initialized,
                                workerIndex,
                                0,
                                targetGeneration,
                                false);
            DSTargetEndFrame();
        }
        gSceneDiscovery->Cancel();
        const auto stage = !DSMemoryIsReady() ? espdiagnostics::Stage::Backend :
            !initialized ? espdiagnostics::Stage::Waiting : espdiagnostics::Stage::Paused;
        ESPReportStage(stage, "visible=%d master=%d initialized=%d list=%d font=%d",
            gEspHUDVisible.load(), ESPGetMasterEnabled(), initialized, draw_list!=nullptr, font!=nullptr);
        if (!DSMemoryIsReady()) {
            ESPSetHUDVisible(false);
        }
        if (!initialized) {
            JuesheClearLootRuntimeState();
        } else {
            JueshePublishLootValuePanel({});
        }
        PublishEspStats(0, 0, 0, FLT_MAX);
        return draw_list && font &&
            (!gEspHUDVisible.load(std::memory_order_acquire) ||
             !ESPGetMasterEnabled());
    }

    DSTargetBeginFrame();
    struct DSTargetFrameGuard {
        ~DSTargetFrameGuard() { DSTargetEndFrame(); }
    } frameGuard;
    DSTargetFrameMemory frameMemory;
    // Declared after the frame guard so its destructor runs first. The aim
    // controller therefore reads/writes through the same active target frame
    // that supplied the camera, actor, box, bone and ray geometry above.
    NativeAimFrameUpdate aimUpdate{
        &frameMemory,
        initialized && DSMemoryIsReady(),
        workerIndex,
        targetGeneration,
        0,
        false,
    };

    ResetDirectReadCachesIfNeeded(libbase);

    FVector2D canvas;
    if (!JuesheCanvasFromImGui(canvas)) {
        ESPReportStage(espdiagnostics::Stage::Canvas, "width=%.1f height=%.1f", displaySize.x, displaySize.y);
        PublishEspStats(0, 0, 0, FLT_MAX);
        return false;
    }

    float uiScale = std::min(canvas.X / 1920.0f, canvas.Y / 1080.0f);
    uiScale = std::max(0.75f, std::min(uiScale, 1.50f));
    g_uiScaleFactor.store(uiScale, std::memory_order_relaxed);
    const double frameNow = JuesheNowSeconds();
    PruneJuesheSkeletonCaches(frameNow);

    const bool drawRay = drawReady && ESPGetRayEnabled();
    const bool drawBackEnemy = drawReady && ESPGetBackEnemyEnabled();
    const bool filterAI = ESPGetFilterAIEnabled();
    const bool drawBox = drawReady && ESPGetBoxEnabled();
    const bool drawHealth = drawReady && ESPGetHealthEnabled();
    const bool drawDistance = drawReady && ESPGetDistanceEnabled();
    const bool drawSkeleton = drawReady && ESPGetSkeletonEnabled();
    const bool drawName = drawReady && ESPGetNameEnabled();
    const bool drawHeroInfo = drawReady && ESPGetHeroInfoEnabled();
    const bool drawHeadArmor = drawReady && ESPGetHeadArmorEnabled();
    const bool drawHeldWeapon = drawReady && ESPGetHeldWeaponEnabled();
    const bool aimHumanEnabled = ESPGetAimHumanEnabled();
    const bool aimAIEnabled = ESPGetAimAIEnabled();
    const int aimPart = ESPGetAimPart();
    const float aimRadius = ESPGetAimFovRange();
    const bool drawLoot = drawReady && ESPGetLootEnabled();
    const bool drawLootValuePanel = drawLoot && ESPGetLootValuePanelEnabled();
    const bool drawContainers = drawReady && (ESPGetContainerEnabled() || ESPGetDeathBoxEnabled());
    const uint64_t containerTypeMask = drawContainers
        ? DeltaForceContainerDrawMask(ESPGetDeathBoxEnabled(), ESPGetContainerEnabled())
        : 0;
    const bool collectContainerDetails = drawContainers &&
        containerTypeMask != 0;
    const int lootMinValue = ESPGetLootMinValue();
    const int lootMinRarity = ESPGetLootMinRarity();
    const float lootDistanceMeters = (float)ESPGetLootDistanceMeters();
    workerCount = std::max(1, std::min(workerCount, 4));
    workerIndex = std::max(0, std::min(workerIndex, workerCount - 1));

    auto PublishEmptyStats = [publishStats]() {
        JueshePublishLootValuePanel({});
        if (publishStats) {
            PublishEspStats(0, 0, 0, FLT_MAX);
        }
    };

    const uint64_t persistentLevelOffset = DFMOffsets::Global::PersistentLevel;
    const uint64_t gameInstanceRootOffset = DFMOffsets::Global::GameInstanceRoot;
    const uint64_t localPlayersOffset = DFMOffsets::Global::LocalPlayers;
    const uint64_t localPlayerControllerOffset = DFMOffsets::Global::LocalPlayerController;
    const uint64_t playerCameraManagerOffset = DFMOffsets::Global::PlayerCameraManager;
    const uint64_t acknowledgedPawnOffset = DFMOffsets::Global::AcknowledgedPawn;

    uint64_t lastReadAddress=0;int lastReadError=0;
    auto memoryRead=[&](uint64_t a,void *b,size_t n){
        const int result=DSTargetRead(a,b,n);
        if(result){lastReadAddress=a;lastReadError=result;}
        return result==0;
    };
    dfmreader::WorldTrace worldTrace{};
    const uint64_t world=dfmreader::World(memoryRead,libbase,&worldTrace);
    if(!IS_VALID_UVA(world)){
        gSceneDiscovery->Cancel();
        ESPReportStage(espdiagnostics::Stage::World,
            "global=0x%llx engine=0x%llx viewport=0x%llx world=0x%llx level=0x%llx owner=0x%llx read_error=%d error_address=0x%llx",
            (unsigned long long)worldTrace.global,(unsigned long long)worldTrace.engine,
            (unsigned long long)worldTrace.viewport,(unsigned long long)worldTrace.world,
            (unsigned long long)worldTrace.level,(unsigned long long)worldTrace.owner,
            lastReadError,(unsigned long long)lastReadAddress);
        PublishEmptyStats();return false;
    }

    uint64_t level = 0;
    if (!DSReadTargetValue(world + persistentLevelOffset, level) ||
        !IS_VALID_UVA(level)) {
        ESPReportStage(espdiagnostics::Stage::Level, "world=0x%llx level=0x%llx", (unsigned long long)world, (unsigned long long)level);
        PublishEmptyStats();
        return false;
    }

    const auto scene=JuesheScene({DSTargetGetGeneration(),libbase,world,level},frameNow);
    if(!scene) {PublishEmptyStats();return true;}
    const auto &discovery=*scene;
    const std::vector<uint64_t> &actorPointers=discovery.actors;
    const int actorCount=static_cast<int>(actorPointers.size());
    const bool actorPointersRead=discovery.trace.readFailures==0 && !discovery.trace.capped;
    if (!actorCount) {
        ESPReportStage(espdiagnostics::Stage::Actors,
            "level=0x%llx arrays=%u levels=%u players=%u raw=%zu invalid=%u read_failures=%u capped=%d",
            (unsigned long long)level,discovery.trace.arrays,discovery.trace.levels,discovery.trace.players,
            discovery.trace.raw,discovery.trace.invalid,discovery.trace.readFailures,discovery.trace.capped);
        PublishEmptyStats();return true;
    }

    uint64_t playerController = 0;
    uint64_t localRoot = 0;
    if (DSReadTargetValue(world + gameInstanceRootOffset, localRoot) &&
        IS_VALID_UVA(localRoot)) {
        uint64_t localPlayers = 0;
        if (DSReadTargetValue(localRoot + localPlayersOffset, localPlayers) &&
            IS_VALID_UVA(localPlayers)) {
            uint64_t localPlayer = 0;
            if (DSReadTargetValue(localPlayers, localPlayer) &&
                IS_VALID_UVA(localPlayer)) {
                DSReadTargetValue(
                    localPlayer + localPlayerControllerOffset,
                    playerController);
            }
        }
    }
    if (!IS_VALID_UVA(playerController)) {
        uint64_t netDriver = 0;
        uint64_t serverConnection = 0;
        if (DSReadTargetValue(world + DFMOffsets::UWorld::NetDriver,
                               netDriver) &&
            IS_VALID_UVA(netDriver) &&
            DSReadTargetValue(
                netDriver + DFMOffsets::UNetDriver::ServerConnection,
                serverConnection) &&
            IS_VALID_UVA(serverConnection)) {
            DSReadTargetValue(
                serverConnection +
                    DFMOffsets::UNetConnection::PlayerController,
                playerController);
        }
    }
    if (!IS_VALID_UVA(playerController)) {
        ESPReportStage(espdiagnostics::Stage::Controller, "world=0x%llx game_instance=0x%llx controller=0x%llx",
            (unsigned long long)world,(unsigned long long)localRoot,(unsigned long long)playerController);
        PublishEmptyStats(); return false;
    }

    uint64_t cameraManager = 0;
    if (!DSReadTargetValue(playerController + playerCameraManagerOffset,
                            cameraManager) ||
        !IS_VALID_UVA(cameraManager)) {
        ESPReportStage(espdiagnostics::Stage::CameraManager, "controller=0x%llx camera=0x%llx",
            (unsigned long long)playerController,(unsigned long long)cameraManager);
        PublishEmptyStats();
        return false;
    }

    uint64_t selfPawn = 0;
    if (!DSReadTargetValue(
            playerController + JuesheEspOffsets::ControllerPawn,
            selfPawn) ||
        !IS_VALID_UVA(selfPawn)) {
        DSReadTargetValue(playerController + acknowledgedPawnOffset,
                           selfPawn);
    }
    aimUpdate.rootObject = selfPawn;
    const int32_t selfTeamId = ReadTeamId(selfPawn);

    FMinimalViewInfo pov{};
    const bool cameraRead=DSReadTargetValue(cameraManager + RecoveredLootOffsets::CameraPOV, pov);
    if (!cameraRead || !JuesheCameraPOVUsable(pov)) {
        const auto stage=!cameraRead?espdiagnostics::Stage::CameraRead:
            !dfmreader::Plain(pov.LocationEncHandler)?espdiagnostics::Stage::CameraEncrypted:espdiagnostics::Stage::CameraInvalid;
        ESPReportStage(stage, "camera=0x%llx read=%d handler=0x%x position=%.3f,%.3f,%.3f rotation=%.3f,%.3f,%.3f fov=%.3f",
            (unsigned long long)cameraManager,cameraRead,pov.LocationEncHandler,pov.Location.X,pov.Location.Y,pov.Location.Z,
            pov.Rotation.Pitch,pov.Rotation.Yaw,pov.Rotation.Roll,pov.FOV);
        PublishEmptyStats();return false;
    }
    JuesheSetProjectionContext(pov, canvas);
    int classRejected=0,teamRejected=0,positionRejected=0,rangeRejected=0,characterCandidates=0;
    const int initialVertices=draw_list->VertexCount();
    int humanCount = 0;
    int aiCount = 0;
    int blindCount = 0;
    int aiNameFallbackCount = 0;
    int healthFallbackCount = 0;
    int boxFailureCount = 0;
    int cachedRootCount = 0;
    float nearestDistance = FLT_MAX;
    std::vector<JuesheLootFrameItem> observedLootItems;
    if (drawLoot) observedLootItems.reserve(128);
    std::unordered_set<uint64_t> liveLootActors;
    if (drawLoot) {
        liveLootActors.reserve(
            std::min<size_t>((size_t)actorCount, (size_t)4096));
    }
    std::vector<JuesheContainerFrameItem> containerItems;
    if (collectContainerDetails) containerItems.reserve(128);


    const bool containerOwnerWorker = workerIndex == 0;
    int invalidActors=0,selfSkipped=0,containersConsumed=0,lootConsumed=0;
    int classUnknown=0,structureAccepted=0,deadSkipped=0,aiFiltered=0;
    bool aimTargetInRange = false;
    uint64_t rejectedSample=0;
    const bool selfInList=std::find(actorPointers.begin(),actorPointers.end(),selfPawn)!=actorPointers.end();
    const JuesheCharacterIdentity selfIdentity=JuesheIdentifyCharacter(selfPawn,libbase,world,frameNow);

    auto processContainerActor = [&](uint64_t actor) -> bool {
        if (!(drawContainers || drawLoot) || !IS_VALID_UVA(actor)) {
            return false;
        }
        JuesheContainerFrameItem containerItem;
        const JuesheContainerActorState containerState =
            JuesheReadContainerActor(actor,
                                     libbase,
                                     pov,
                                     lootDistanceMeters,
                                     collectContainerDetails,
                                     containerItem);
        if (containerState == JuesheContainerActorState::NotContainer) {
            return false;
        }
        const uint64_t typeBit = DeltaForceContainerTypeBit(
            containerItem.type);
        if (containerState == JuesheContainerActorState::Present &&
            collectContainerDetails &&
            containerOwnerWorker &&
            (containerTypeMask & typeBit) != 0) {
            if (!containerItem.name.empty() &&
                IsFiniteVector(containerItem.worldLocation) &&
                std::isfinite(containerItem.distance)) {
                JuesheMergeContainerFrameItem(containerItems,
                                               std::move(containerItem));
            }
        }
        return true;
    };

    if (containerOwnerWorker && workerCount > 1 &&
        collectContainerDetails) {
        for (int i = 0; i < actorCount; ++i) {
            const uint64_t actor = actorPointers[(size_t)i];
            if (IS_VALID_UVA(actor) && actor != selfPawn) {
                processContainerActor(actor);
            }
        }
    }

    const int workerBegin = (actorCount * workerIndex) / workerCount;
    const int workerEnd = (actorCount * (workerIndex + 1)) / workerCount;
    for (int i = workerBegin; i < workerEnd; ++i) {
        const uint64_t actor = actorPointers[(size_t)i];
        if (!IS_VALID_UVA(actor)) {++invalidActors;continue;}
        if (actor == selfPawn) {++selfSkipped;continue;}
        const auto &route=discovery.routes[(size_t)i];
        if(!dfmscene::Live(memoryRead,actor,route)){++invalidActors;continue;}

        // Current UEDump: identify containers through UObject::ClassPrivate
        // and UStruct::SuperStruct before the ground-loot class checks.
        // This is also what prevents a dead character Actor from being
        // synthesized into a box marker.
        if ((route.kind&dfmscene::Container)&&processContainerActor(actor)) {++containersConsumed;continue;}

        if (drawLoot&&(route.kind&dfmscene::Loot)) {
            JuesheLootFrameItem lootItem;
            const JuesheLootActorState lootState =
                JuesheReadLootActor(actor,
                                    pov,
                                    lootMinValue,
                                    lootMinRarity,
                                    lootDistanceMeters,
                                    lootItem);
            if (lootState != JuesheLootActorState::NotLoot) {
                ++lootConsumed;
                if (lootState == JuesheLootActorState::Present) {
                    liveLootActors.insert(actor);
                }
                if (!lootItem.name.empty()) {
                    observedLootItems.push_back(std::move(lootItem));
                }
                continue;
            }
        }

        if(!(route.kind&dfmscene::Character)){++classRejected;continue;}
        const auto identity=JuesheIdentifyCharacter(actor,libbase,world,frameNow);
        if (identity.classResult==dfmreader::ClassResult::Unknown) ++classUnknown;
        if (!identity.IsCharacter()) {++classRejected;if(!rejectedSample)rejectedSample=actor;continue;}
        if (identity.structure) ++structureAccepted;
        ++characterCandidates;

        const int32_t actorTeamId = ReadTeamId(actor);
        if (selfTeamId > 0 && actorTeamId > 0 && actorTeamId == selfTeamId) {
            ++teamRejected;continue;
        }

        float currentHealth = -1.0f;
        float maxHealth = -1.0f;
        const bool hasHealth = JuesheReadHealth(actor, currentHealth, maxHealth);
        const bool healthIsValid = hasHealth &&
                                   IsValidMaxHealthValue(maxHealth) &&
                                   IsValidHealthValue(currentHealth);
        // This state is used only to stop drawing the character and to trigger
        // the optional death sound. It is deliberately not a death-box source:
        // only an InventoryPickup_DeadBody actor below can produce a box marker.
        // LastIsDead can remain set briefly after a rescue or revival, so a
        // valid positive health snapshot is authoritative evidence of activity.
        const bool finalDeathFlag = ReadSDKBoolByte(
            actor,
            JuesheEspOffsets::DeadByte) != 0;
        const float revivedHealthThreshold = healthIsValid
            ? std::max(0.5f, maxHealth * 0.005f)
            : 0.5f;
        const bool isDeadCharacter = finalDeathFlag &&
                                     (!healthIsValid ||
                                      currentHealth <= revivedHealthThreshold);
        if (!healthIsValid) {
            ++healthFallbackCount;
            if (!isDeadCharacter) {
                continue;
            }
            currentHealth = 0.0f;
            maxHealth = 100.0f;
        }

        FVector3D actorLocation;
        if (!JuesheReadActorLocation(actor, actorLocation)) {
            ++positionRejected;continue;
        }

        const float distance = getDistance(actorLocation, pov.Location) / 100.0f;
        if (!std::isfinite(distance) || distance <= 0.0f || distance > kMaxEspDistanceMeters) {
            ++rangeRejected;continue;
        }

        bool isAI = JuesheIsAICharacterCached(actor, libbase, frameNow);
        std::string playerName;
        if (drawName || !isAI || isDeadCharacter) {
            playerName = JuesheReadPlayerName(actor);
        }
        if (isAI && IsValidNameText(playerName) && !IsAIByPlayerName(playerName)) {
            isAI = false;
            std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
            gJuesheAIClassificationCache[actor] = {false, frameNow};
        }
        if (!isAI && IsAIByPlayerName(playerName)) {
            isAI = true;
            std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
            gJuesheAIClassificationCache[actor] = {true, frameNow};
            ++aiNameFallbackCount;
        }

        if (!isAI) {
            JuesheTrackHumanDeathSound(actor, isDeadCharacter, frameNow);
        }

        if (isDeadCharacter) {
            ++deadSkipped;
            {
                std::lock_guard<std::recursive_mutex> lock(gJuesheCacheMutex);
                gJuesheSkeletonMeshCache.erase(actor);
                gJuesheSkeletonFailureCache.erase(actor);
            }
            continue;
        }

        nearestDistance = std::min(nearestDistance, distance);
        if (isAI) {
            ++aiCount;
        } else {
            ++humanCount;
        }
        const bool filteredAI = isAI && filterAI;
        if (filteredAI) ++aiFiltered;

        const ImU32 boxColor = EspActorColor(isAI);
        const ImU32 skeletonColor = EspSkeletonColor(isAI);
        const ImU32 distanceColor = EspDistanceColor(isAI);

        // Build one read-only skeleton snapshot for visible ESP primitives.
        JuesheSkeletonResult skeleton;
        const bool needSkeletonSnapshot = drawSkeleton || drawRay || aimRequested;
        FVector2D rootScreen;
        float rootDepth = 0.0f;
        rootScreen = JuesheWorldToScreen(actorLocation, pov, canvas, &rootDepth, false);
        if (!JuesheIsNearScreen(rootScreen, canvas, rootDepth)) {
            ++blindCount;
            if (drawBackEnemy && !filteredAI) {
                DrawBackEnemyIndicator(draw_list, actorLocation, rootScreen, pov, canvas);
            }
            continue;
        }

        EspBoxRect boxRect;
        FVector2D topScreen;
        if (!JuesheGetCurrentActorBox(actorLocation,
                                      pov,
                                      canvas,
                                      boxRect,
                                      topScreen,
                                      rootScreen,
                                      &rootDepth)) {
            ++boxFailureCount;
            continue;
        }

        if (needSkeletonSnapshot) {
            skeleton=JuesheDrawCachedSkeleton(draw_list,actor,pov,canvas,
                drawSkeleton && !filteredAI,skeletonColor,&actorLocation);
        }
        FVector2D rayTarget = topScreen;
        (void)JuesheSelectAimPoint(skeleton, aimPart, boxRect, rayTarget);

        if (aimRequested) {
            const float deltaX = rayTarget.X - canvas.X * 0.5f;
            const float deltaY = rayTarget.Y - canvas.Y * 0.5f;
            aimTargetInRange = aimTargetInRange ||
                DSNativeAim::TargetInsideCircle(isAI,
                                                aimHumanEnabled,
                                                aimAIEnabled,
                                                deltaX,
                                                deltaY,
                                                aimRadius);
        }

        if (filteredAI) continue;

        const std::string heroName = (!isAI && drawHeroInfo)
            ? JuesheReadHeroName(actor) : std::string();
        const std::string weaponName = drawHeldWeapon
            ? JuesheReadHeldWeaponName(actor) : std::string();
        const dfmdetails::Armor defense = drawHeadArmor
            ? JuesheReadDefense(actor) : dfmdetails::Armor{};

        JueshePlayerCardData card;
        card.isAI = isAI;
        card.teamId = actorTeamId;
        card.playerName = playerName;
        card.heroName = heroName;
        card.weaponName = weaponName;
        card.currentHealth = currentHealth;
        card.maxHealth = maxHealth;
        card.distance = distance;
        card.defense = defense;
        JuesheDrawPlayerCard(draw_list,
                             boxRect,
                             card,
                             boxColor,
                             distanceColor,
                             drawBox,
                             drawHealth,
                             drawName,
                             drawHeroInfo,
                             drawHeldWeapon,
                             drawDistance,
                             drawHeadArmor);
        JuesheDrawRay(draw_list, rayTarget, canvas, boxColor, drawRay);
    }

    aimUpdate.targetInRange = aimTargetInRange;

    for (const JuesheContainerFrameItem &containerItem : containerItems) {
        JuesheDrawContainer(draw_list, containerItem, pov, canvas);
    }


    if (workerCount == 1) {
        const std::vector<JuesheLootFrameItem> cachedLootItems = drawLoot
            ? JuesheUpdateLootCache(level,
                                    pov,
                                    lootDistanceMeters,
                                    lootMinValue,
                                    lootMinRarity,
                                    observedLootItems,
                                    liveLootActors,
                                    actorPointersRead,
                                    frameNow)
            : std::vector<JuesheLootFrameItem>();
        for (const JuesheLootFrameItem &lootItem : cachedLootItems) {
            JuesheDrawLootItem(draw_list, lootItem, pov, canvas);
        }
        JueshePublishLootValuePanel(drawLootValuePanel
                                       ? cachedLootItems
                                       : std::vector<JuesheLootFrameItem>(),
                                    frameNow);
    }

    if (statsAccumulator) {
        statsAccumulator->humanCount.fetch_add(humanCount, std::memory_order_relaxed);
        statsAccumulator->aiCount.fetch_add(aiCount, std::memory_order_relaxed);
        statsAccumulator->blindCount.fetch_add(blindCount, std::memory_order_relaxed);
        statsAccumulator->aiNameFallbackCount.fetch_add(aiNameFallbackCount,
                                                         std::memory_order_relaxed);
        statsAccumulator->healthFallbackCount.fetch_add(healthFallbackCount,
                                                         std::memory_order_relaxed);
        statsAccumulator->boxFailureCount.fetch_add(boxFailureCount,
                                                     std::memory_order_relaxed);
        statsAccumulator->cachedRootCount.fetch_add(cachedRootCount,
                                                    std::memory_order_relaxed);
        float nearest = statsAccumulator->nearestDistance.load(std::memory_order_relaxed);
        while (nearestDistance < nearest &&
               !statsAccumulator->nearestDistance.compare_exchange_weak(
                   nearest,
                   nearestDistance,
                   std::memory_order_relaxed,
                   std::memory_order_relaxed)) {
        }
        const int completed = statsAccumulator->completedWorkers.fetch_add(
                                  1,
                                  std::memory_order_acq_rel) + 1;
        if (completed >= statsAccumulator->workerCount) {
            PublishEspStats(statsAccumulator->humanCount.load(std::memory_order_relaxed),
                            statsAccumulator->aiCount.load(std::memory_order_relaxed),
                            statsAccumulator->blindCount.load(std::memory_order_relaxed),
                            statsAccumulator->nearestDistance.load(
                                std::memory_order_relaxed));
        }
    } else if (publishStats) {
        PublishEspStats(humanCount, aiCount, blindCount, nearestDistance);
    }
    const int vertices=draw_list->VertexCount()-initialVertices;
    const bool stageLogged=ESPReportStage(vertices>0?espdiagnostics::Stage::Ready:espdiagnostics::Stage::NoEntities,
        "world=0x%llx level=0x%llx actors=%d array_read=%d characters=%d class_rejected=%d team_rejected=%d health_invalid=%d position_rejected=%d range_rejected=%d projection_rejected=%d humans=%d ai=%d vertices=%d worker=%d/%d processed=%d invalid=%d self=%d containers=%d loot=%d class_unknown=%d structure_accepted=%d dead=%d ai_filtered=%d arrays=%u clusters=%u levels=%u players=%u raw=%zu source_invalid=%u duplicates=%u read_failures=%u capped=%d self_pawn=0x%llx self_in_list=%d self_class=%d self_structure=%d",
        (unsigned long long)world,(unsigned long long)level,actorCount,actorPointersRead,characterCandidates,classRejected,
        teamRejected,healthFallbackCount,positionRejected,rangeRejected,blindCount+boxFailureCount,humanCount,aiCount,vertices,
        workerIndex,workerCount,workerEnd-workerBegin,invalidActors,selfSkipped,containersConsumed,lootConsumed,
        classUnknown,structureAccepted,deadSkipped,aiFiltered,discovery.trace.arrays,discovery.trace.clusters,
        discovery.trace.levels,discovery.trace.players,discovery.trace.raw,discovery.trace.invalid,
        discovery.trace.duplicates,discovery.trace.readFailures,discovery.trace.capped,
        (unsigned long long)selfPawn,selfInList,static_cast<int>(selfIdentity.classResult),selfIdentity.structure);
    if(stageLogged) {
        DSDiagnosticsLog("discovery","source_actors=%zu candidates=%zu scan_ms=%.3f mode=metadata-only current_coordinates=1",
            discovery.sourceActors,discovery.actors.size(),discovery.scanMilliseconds);
        DSDiagnosticsLog("hero",
            "state=0x%llx fashion=0x%llx state_id=%llu fashion_id=%llu default_id=%llu source=%u missing=%d state_hits=%d fashion_hits=%d default_hits=%d",
            (unsigned long long)gDetailStats.lastHero.state, (unsigned long long)gDetailStats.lastHero.fashion,
            (unsigned long long)gDetailStats.lastHero.stateID, (unsigned long long)gDetailStats.lastHero.fashionID,
            (unsigned long long)gDetailStats.lastHero.defaultID, gDetailStats.lastHero.source,
            gDetailStats.heroSources[0], gDetailStats.heroSources[1], gDetailStats.heroSources[2], gDetailStats.heroSources[3]);
        DSDiagnosticsLog("details",
            "name=%d hero=%d weapon=%d last_weapon=%llu armor=%d equipment_rows=%d armor_rows=%d skeleton_attempts=%d poses=%d segments=%d component_cache=%d local_cache=%d native_750=%d native_760=%d native_world=%d containers_drawn=%d container_position_failed=%d container_range_filtered=%d container_projection_filtered=%d",
            gDetailStats.names,gDetailStats.heroes,gDetailStats.weapons,(unsigned long long)gDetailStats.lastWeaponID,
            gDetailStats.armor,gDetailStats.equipmentRows,gDetailStats.armorRows,
            gDetailStats.skeletons,gDetailStats.poses,gDetailStats.segments,
            gDetailStats.poseSources[1],gDetailStats.poseSources[2],gDetailStats.poseSources[3],gDetailStats.poseSources[4],
            gDetailStats.nativeWorld,gDetailStats.containersDrawn,gDetailStats.containerPositionFailed,
            gDetailStats.containerRangeFailed,gDetailStats.containerProjectionFailed);
    }
    if(stageLogged && !characterCandidates) {
        ESPReportEntitySample("self",selfPawn,libbase);
        ESPReportEntitySample("rejected",rejectedSample,libbase);
    }
    return true;
}

- (void)DrawGame {
    // jailbreak-free: no ImGui context, no child process -> JFHost host primitives
    if (!jfHostReady()) {
        const ImVec2 displaySize = ImGui::GetIO().DisplaySize;
        ESPDrawList dl(ImGui::GetForegroundDrawList());
        ESPBuildFrame(&dl, displaySize, ImGui::GetFont());
        return;
    }
    jfHostBegin();
    const ImVec2 displaySize(jfHostWidth(), jfHostHeight());
    ESPDrawList dl(nullptr);
    ESPBuildFrame(&dl, displaySize, nullptr);
    jfHostCommit();
}
@end
