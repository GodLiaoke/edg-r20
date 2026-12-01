#pragma once

#import <Foundation/Foundation.h>
#include <stdint.h>
#include "Protection/ProtectedStrings.h"

#define ESPFeatureSettingsDidChangeNotification SJZ_NSSTR("com.df.runtime.surface.settings")
#define ESPHumanDeathDidOccurNotification SJZ_NSSTR("com.df.runtime.surface.human-death")

#ifdef __cplusplus
extern "C" {
#endif

bool ESPGetMasterEnabled(void);
void ESPSetMasterEnabled(bool enabled);

// Runtime gate controlled by the cross-process HUD show/hide notifications.
void ESPSetHUDVisible(bool visible);
void ESPSetInterfaceOrientation(int orientation);
int ESPGetInterfaceOrientation(void);

bool ESPGetRayEnabled(void);
void ESPSetRayEnabled(bool enabled);

bool ESPGetBackEnemyEnabled(void);
void ESPSetBackEnemyEnabled(bool enabled);

bool ESPGetFilterAIEnabled(void);
void ESPSetFilterAIEnabled(bool enabled);

bool ESPGetBoxEnabled(void);
void ESPSetBoxEnabled(bool enabled);

bool ESPGetHealthEnabled(void);
void ESPSetHealthEnabled(bool enabled);

bool ESPGetDistanceEnabled(void);
void ESPSetDistanceEnabled(bool enabled);

bool ESPGetSkeletonEnabled(void);
void ESPSetSkeletonEnabled(bool enabled);

bool ESPGetNameEnabled(void);
void ESPSetNameEnabled(bool enabled);

bool ESPGetHeroInfoEnabled(void);
void ESPSetHeroInfoEnabled(bool enabled);

bool ESPGetHeadArmorEnabled(void);
void ESPSetHeadArmorEnabled(bool enabled);

bool ESPGetHeldWeaponEnabled(void);
void ESPSetHeldWeaponEnabled(bool enabled);

bool ESPGetStatsEnabled(void);
void ESPSetStatsEnabled(bool enabled);

bool ESPGetDeathSoundEnabled(void);
void ESPSetDeathSoundEnabled(bool enabled);

bool ESPGetScreenCaptureProtectionEnabled(void);
void ESPSetScreenCaptureProtectionEnabled(bool enabled);

bool ESPGetAimEnabled(void);
void ESPSetAimEnabled(bool enabled);
int ESPGetAimPart(void);
void ESPSetAimPart(int part);
bool ESPGetAimHumanEnabled(void);
void ESPSetAimHumanEnabled(bool enabled);
bool ESPGetAimAIEnabled(void);
void ESPSetAimAIEnabled(bool enabled);
bool ESPGetAimADSEnabled(void);
void ESPSetAimADSEnabled(bool enabled);
bool ESPGetAimHipEnabled(void);
void ESPSetAimHipEnabled(bool enabled);
bool ESPGetAimCircleEnabled(void);
void ESPSetAimCircleEnabled(bool enabled);
float ESPGetAimFovRange(void);
void ESPSetAimFovRange(float range);
float ESPGetAimStrength(void);
void ESPSetAimStrength(float strength);

// DS-style target snapshot scheduler. Supported values: 60, 90 and 120 Hz.


bool ESPGetLootEnabled(void);
void ESPSetLootEnabled(bool enabled);

bool ESPGetLootValuePanelEnabled(void);
void ESPSetLootValuePanelEnabled(bool enabled);

bool ESPGetLootShowRarityEnabled(void);
void ESPSetLootShowRarityEnabled(bool enabled);


// Class-backed container overlay. One mask bit per DeltaForceContainerType.
bool ESPGetContainerEnabled(void);
void ESPSetContainerEnabled(bool enabled);
bool ESPGetDeathBoxEnabled(void);
void ESPSetDeathBoxEnabled(bool enabled);
uint64_t ESPGetContainerTypeMask(void);
void ESPSetContainerTypeMask(uint64_t mask);
bool ESPGetContainerTypeEnabled(int type);
void ESPSetContainerTypeEnabled(int type, bool enabled);

int ESPGetLootMinValue(void);
void ESPSetLootMinValue(int value);

int ESPGetLootMinRarity(void);
void ESPSetLootMinRarity(int rarity);

int ESPGetLootDistanceMeters(void);
void ESPSetLootDistanceMeters(int meters);

float ESPGetSkeletonThickness(void);
void ESPSetSkeletonThickness(float thickness);

float ESPGetBoxThickness(void);
void ESPSetBoxThickness(float thickness);

float ESPGetLootTextScale(void);
void ESPSetLootTextScale(float scale);

float ESPGetLootValuePanelScale(void);
void ESPSetLootValuePanelScale(float scale);

float ESPGetPlayerTextScale(void);
void ESPSetPlayerTextScale(float scale);

uint32_t ESPGetHumanBoxColor(void);
void ESPSetHumanBoxColor(uint32_t color);

uint32_t ESPGetAIBoxColor(void);
void ESPSetAIBoxColor(uint32_t color);

uint32_t ESPGetHumanSkeletonColor(void);
void ESPSetHumanSkeletonColor(uint32_t color);

uint32_t ESPGetAISkeletonColor(void);
void ESPSetAISkeletonColor(uint32_t color);

#ifdef __cplusplus
}
#endif
