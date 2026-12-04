//
//  EDGv4LegacyBridge.h
//  EDG / ESPOverlay
//
//  把 SDAuthClient 的旧 /v1/* 调用桥接到新 PHP 架构的 /api/* v4 通道。
//
//  旧架构：HTTPS JSON + ES256 envelope（/v1/activate, /v1/hud/*, /v1/offsets ...）
//  新架构：v4 裸二进制 AES-GCM + HMAC（/api/card/redeem, /api/pin/beat ...）
//  两者同一个域名同一端口（ios.ouovo.cc:443），所以只换协议不换服务器。
//
#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 旧 path 对应的新 route；返回 nil 表示该接口在新架构里没有对应物（本地放行）。
FOUNDATION_EXPORT NSString *_Nullable EDGv4RouteForLegacyPath(NSString *path);

/// 旧请求字段 -> 新请求字段。
FOUNDATION_EXPORT NSDictionary *_Nullable EDGv4ParamsForLegacyPath(NSString *path,
                                                                 NSDictionary *legacyBody);

/// 新响应 -> 旧响应字段（让 SDAuthClient 上层逻辑一行不改）。
FOUNDATION_EXPORT NSDictionary *_Nullable EDGv4LegacyResponseForPath(NSString *path,
                                                                  NSDictionary *modern);

/// 该接口在新架构下是否"总是成功"（HUD 票据类已被 pin+beat 取代）。
FOUNDATION_EXPORT BOOL EDGv4PathIsLocallyGranted(NSString *path);

/// 解析新架构的 ok/error
FOUNDATION_EXPORT BOOL EDGv4ResponseIndicatesSuccess(NSDictionary *modern, NSString **message);

NS_ASSUME_NONNULL_END
