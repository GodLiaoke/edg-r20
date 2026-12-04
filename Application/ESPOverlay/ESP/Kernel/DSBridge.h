//
//  DSBridge.h
//  EDG / ESPOverlay
//
//  免越狱内核读写后端：用 DarkSword (DS) 链起爆并提供 kread/kwrite，
//  再把它们装进 libjailbreak 的 gPrimitives，让上层代码（DopamineMemory.mm）
//  用同一套 kread64/kwrite64 在两种模式下工作，不需要任何调用点改动。
//
//  两种模式的分界只有一处：DSMemoryActivate 里选 jbclient 还是 DSBridge。
//
#pragma once

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 跑 DarkSword 链。幂等：已经 ready 时直接返回 true。
bool DSBridgeRun(void);

/// DS 链是否已经起爆成功（ds_is_ready）。
bool DSBridgeReady(void);

/// 把 DS 的 kread/kwrite 装进 gPrimitives（覆盖掉原来指向 jbclient 的函数）。
/// 只在 DS 起爆成功之后调用。
void DSBridgeInstallPrimitives(void);

/// gPrimitives 里是否已经装好 DS 的实现。
bool DSBridgePrimitivesInstalled(void);

/// 起爆失败时的原因（给 UI 显示，永不返回 NULL）。
const char *DSBridgeLastError(void);

/// 复位（换目标/重试前用）。
void DSBridgeReset(void);

#ifdef __cplusplus
}
#endif
