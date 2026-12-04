//
//  EDGv4Channel.h
//  EDG / ESPOverlay
//
//  多应用验证系统 v2.2.0 的 v4 加密通道客户端。
//
//  协议（见《开发文档_完全体.md》§6.3）：
//    请求体 = iv(12) || AES-256-GCM(明文JSON) || tag(16)
//    响应体 = iv(12) || AES-256-GCM(密文)     || tag(16)
//
//    reqKey = HKDF-SHA512(master, salt=iv,  info="hm4/req", 32B)
//    resKey = HKDF-SHA512(master, salt=iv2, info="hm4/res", 32B)
//    sig    = HMAC-SHA512(master, "h4|route|pin|ts|ivhex|sha256(规范化参数)")
//    请求 AAD = "hm4|" + route + "|" + ts
//    响应 AAD = "hm4r|" + 请求ivhex
//
#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^EDGv4Completion)(NSDictionary *_Nullable response,
                                NSError *_Nullable error);

@interface EDGv4Channel : NSObject

+ (instancetype)sharedChannel;

/// 8 位设备码，首次启动生成并持久化到 NSUserDefaults。
- (NSString *)pin;

/// 调一个加密路由（route 形如 @"card/redeem"）。
- (void)callRoute:(NSString *)route
           params:(NSDictionary<NSString *, id> *)params
       completion:(EDGv4Completion)completion;

/// 同步版本（供后台线程使用）。
- (nullable NSDictionary *)callRouteSync:(NSString *)route
                                  params:(NSDictionary<NSString *, id> *)params
                                   error:(NSError **)error;

/// 服务端时间与本地时间偏移（秒），校时用。
- (NSTimeInterval)serverTimeOffset;

@end

NS_ASSUME_NONNULL_END
