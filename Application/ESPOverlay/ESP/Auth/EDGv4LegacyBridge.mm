//
//  EDGv4LegacyBridge.mm
//  EDG / ESPOverlay
//
//  旧 /v1/* 语义 -> 新 /api/* 语义的映射。
//
//  设计原则：SDAuthClient 上层的状态机（launcherAuthorized / launcherClaims /
//  HUD 票据）一个字都不改，全部靠这张表把新响应"翻译"成旧字段。
//  这样改协议的风险集中在一个文件里，回滚也只需要还原这一个文件。
//

#import "EDGv4LegacyBridge.h"

// 旧字段名（与 SDAuthProtectedCore.c 解出来的明文一致）
static NSString *const kOldCode       = @"license_code";
static NSString *const kOldDeviceID   = @"device_id";
static NSString *const kOldAppID      = @"app_id";
static NSString *const kOldBuild      = @"build";
static NSString *const kOldVersion    = @"app_version";
static NSString *const kOldBinaryHash = @"binary_hash";
static NSString *const kOldNonce      = @"nonce";
static NSString *const kOldClientTime = @"client_time";
static NSString *const kOldTicket     = @"launcher_ticket";
static NSString *const kOldParentPID  = @"parent_pid";

// 新字段名
static NSString *const kNewCode    = @"code";
static NSString *const kNewDev     = @"dev";
static NSString *const kNewVer     = @"ver";
static NSString *const kNewAppID   = @"app_id";
static NSString *const kNewNonce   = @"nonce";

FOUNDATION_EXPORT NSString *_Nullable EDGv4RouteForLegacyPath(NSString *path) {
    if (!path.length) return nil;

    if ([path isEqualToString:@"/v1/activate"])        return @"card/redeem";
    if ([path isEqualToString:@"/v1/hud/heartbeat"])   return @"pin/beat";
    if ([path isEqualToString:@"/v1/offsets"])         return @"app/payload";
    if ([path isEqualToString:@"/v1/settings"])        return @"app/payload";

    // 版本带 query，单独按前缀匹配
    if ([path hasPrefix:@"/v1/version"])               return @"app/version";
    if ([path hasPrefix:@"/v1/notice"])                return @"app/version";

    // hud/grant 与 hud/authorize 在新架构里没有对应物：
    // 新架构用 pin + card + 25 秒心跳表达同样的"这台设备还能不能用"，
    // 不再有 launcher_ticket -> hud_ticket 的两段票据。上层状态机照常走，
    // 由 EDGv4PathIsLocallyGranted() 直接给一个成功的合成响应。
    if ([path isEqualToString:@"/v1/hud/grant"])       return nil;
    if ([path isEqualToString:@"/v1/hud/authorize"])   return nil;

    return nil;
}

FOUNDATION_EXPORT BOOL EDGv4PathIsLocallyGranted(NSString *path) {
    return [path isEqualToString:@"/v1/hud/grant"] ||
           [path isEqualToString:@"/v1/hud/authorize"];
}

FOUNDATION_EXPORT NSDictionary *_Nullable EDGv4ParamsForLegacyPath(NSString *path,
                                                                 NSDictionary *legacyBody) {
    if (![legacyBody isKindOfClass:NSDictionary.class]) legacyBody = @{};
    NSMutableDictionary *out = [NSMutableDictionary dictionary];

    // 公共：app_id 一定带上
    out[kNewAppID] = legacyBody[kOldAppID] ?: @"dfm-edg";

    if ([path isEqualToString:@"/v1/activate"]) {
        if (legacyBody[kOldCode]) out[kNewCode] = legacyBody[kOldCode];
        if (legacyBody[kOldDeviceID]) out[kNewDev] = legacyBody[kOldDeviceID];
        if (legacyBody[kOldVersion]) out[kNewVer] = legacyBody[kOldVersion];
        return out;
    }

    if ([path isEqualToString:@"/v1/hud/heartbeat"]) {
        if (legacyBody[kOldVersion]) out[kNewVer] = legacyBody[kOldVersion];
        return out;
    }

    // offsets / settings / version / notice 都是无业务参数的 GET 语义
    if (legacyBody[kOldNonce]) out[kNewNonce] = legacyBody[kOldNonce];
    return out;
}

FOUNDATION_EXPORT BOOL EDGv4ResponseIndicatesSuccess(NSDictionary *modern, NSString **message) {
    if (![modern isKindOfClass:NSDictionary.class]) {
        if (message) *message = @"服务器返回格式异常";
        return NO;
    }
    id ok = modern[@"ok"];
    if ([ok isKindOfClass:NSNumber.class] && ![ok boolValue]) {
        NSString *err = modern[@"error"];
        if (message) *message = [err isKindOfClass:NSString.class] ? err : @"服务器拒绝了本次验证";
        return NO;
    }
    return YES;
}

/// 新响应 -> 旧响应。旧上层只认 claims 里的几个键。
FOUNDATION_EXPORT NSDictionary *_Nullable EDGv4LegacyResponseForPath(NSString *path,
                                                                  NSDictionary *modern) {
    if (![modern isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *legacy = [NSMutableDictionary dictionary];

    // 旧代码读的是顶层 object + claims，这里把两者合到一起：
    // 顶层保留 ok/error，claims 里放旧字段名。
    legacy[@"ok"] = @(YES);

    if ([path isEqualToString:@"/v1/activate"]) {
        // 新：{ok, authorized, until, tier, seconds_left, permanent}
        legacy[@"authorized"]         = modern[@"authorized"] ?: @(YES);
        legacy[@"license_expires_at"] = modern[@"until"] ?: @0;
        legacy[@"license_label"]      = modern[@"tier"] ?: @"pro";
        legacy[@"seconds_left"]       = modern[@"seconds_left"] ?: @0;
        legacy[@"permanent"]          = modern[@"permanent"] ?: @NO;
        legacy[@"unix"]               = modern[@"until"] ?: @0;
        // 上层会用 launcher_ticket 去换 HUD 票据；新架构不需要，但给个非空占位
        legacy[kOldTicket]            = @"pin-session";
        legacy[@"scope"]              = @"launcher";
        legacy[@"server_time"]        = modern[@"server_time"] ?: @0;
        return legacy;
    }

    if ([path isEqualToString:@"/v1/hud/heartbeat"]) {
        legacy[@"authorized"]  = modern[@"authorized"] ?: @(YES);
        legacy[@"expires_in"]  = modern[@"expires_in"] ?: @0;
        legacy[@"server_time"] = modern[@"server_time"] ?: @0;
        legacy[@"kick"]        = modern[@"kick"] ?: @NO;
        if (modern[@"kick_reason"]) legacy[@"kick_reason"] = modern[@"kick_reason"];
        return legacy;
    }

    if ([path isEqualToString:@"/v1/hud/grant"] ||
        [path isEqualToString:@"/v1/hud/authorize"]) {
        legacy[@"authorized"]  = @(YES);
        legacy[@"hud_ticket"]  = @"pin-session";
        legacy[@"sequence"]    = @1;
        legacy[@"scope"]       = @"hud";
        return legacy;
    }

    if ([path isEqualToString:@"/v1/offsets"]) {
        // 新架构：app_payload 的 data 里放 offsets.default / offsets.beta
        NSDictionary *data = [modern[@"data"] isKindOfClass:NSDictionary.class] ? modern[@"data"] : @{};
        legacy[@"payload"]   = data[@"offsets"] ?: data;
        legacy[@"signature"] = data[@"offsets_signature"] ?: @"v4-channel";
        return legacy;
    }

    if ([path isEqualToString:@"/v1/settings"]) {
        NSDictionary *data = [modern[@"data"] isKindOfClass:NSDictionary.class] ? modern[@"data"] : @{};
        legacy[@"settings"] = data[@"settings"] ?: data;
        return legacy;
    }

    if ([path hasPrefix:@"/v1/version"] || [path hasPrefix:@"/v1/notice"]) {
        // app/version 一次给全：版本线 + 公告 + 维护 + 熔断 + min_build
        legacy[@"version"]       = modern[@"latest"] ?: @{};
        legacy[@"update_available"] = modern[@"update_available"] ?: @NO;
        legacy[@"force_update"]  = modern[@"force_update"] ?: @NO;
        legacy[@"announcement"]  = modern[@"announcement"] ?: @"";
        legacy[@"notice"]        = modern[@"announcement"] ?: @"";
        legacy[@"maintenance"]   = modern[@"maintenance"] ?: @{@"on": @NO, @"reason": @""};
        legacy[@"fuse"]          = modern[@"fuse"] ?: @{@"mode": @"off"};
        legacy[@"min_build"]     = modern[@"min_build"] ?: @0;
        legacy[@"app"]           = modern[@"app"] ?: @{};
        return legacy;
    }

    return modern;
}
