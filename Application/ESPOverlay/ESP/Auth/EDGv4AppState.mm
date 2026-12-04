//
//  EDGv4AppState.mm
//  EDG / ESPOverlay
//
//  把 app/version 与 app/payload 两个加密接口合成一个"运维态"对象。
//  所有读取都走点号路径（payload 的 pkey 允许多级嵌套，比如 feature.aim）。
//

#import "EDGv4AppState.h"
#import "EDGv4Channel.h"

static NSString *const kAppVersion = @"3.3.16";
static NSString *const kAppBuild   = @"346";

@implementation EDGv4AppState {
    NSDictionary *_latest;
    NSDictionary *_payload;
}

+ (instancetype)sharedState {
    static EDGv4AppState *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [EDGv4AppState new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _latest = @{};
        _payload = @{};
        _lastRefreshAt = 0;
    }
    return self;
}

#pragma mark - 拉取

- (BOOL)refreshSyncWithError:(NSError **)error {
    EDGv4Channel *ch = [EDGv4Channel sharedChannel];

    NSDictionary *ver = [ch callRouteSync:@"app/version"
                                   params:@{@"app_id": @"dfm-edg",
                                            @"platform": @"ios",
                                            @"current": kAppVersion,
                                            @"channel": @"release"}
                                    error:error];
    if (![ver isKindOfClass:NSDictionary.class]) return NO;

    // payload 失败不算致命：版本/公告/维护照样能用
    NSError *payloadErr = nil;
    NSDictionary *pl = [ch callRouteSync:@"app/payload"
                                  params:@{@"app_id": @"dfm-edg"}
                                   error:&payloadErr];
    if ([pl[@"data"] isKindOfClass:NSDictionary.class]) {
        _payload = pl[@"data"];
    }

    _latest = ver;
    _lastRefreshAt = NSDate.date.timeIntervalSince1970;
    return YES;
}

- (void)refreshWithCompletion:(void (^)(BOOL, NSError *_Nullable))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSError *err = nil;
        BOOL ok = [self refreshSyncWithError:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(ok, err);
        });
    });
}

#pragma mark - 版本

- (NSDictionary *)latest {
    NSDictionary *l = _latest[@"latest"];
    return [l isKindOfClass:NSDictionary.class] ? l : @{};
}

- (NSString *)latestVersion { return self.latest[@"version"] ?: @""; }
- (NSInteger)latestBuild {
    id b = self.latest[@"build"];
    return [b isKindOfClass:NSNumber.class] ? [b integerValue] : 0;
}
- (NSString *)updateURL   { return self.latest[@"url"] ?: @""; }
- (NSString *)updateNotes { return self.latest[@"notes"] ?: @""; }
- (NSString *)minVersion  { return self.latest[@"min_version"] ?: @""; }

- (EDGUpdateUrgency)urgency {
    if (self.minBuild > 0 && kAppBuild.integerValue < self.minBuild) {
        return EDGUpdateUrgencyBlocked;
    }
    if ([_latest[@"force_update"] boolValue] ||
        [self.latest[@"force"] boolValue]) {
        return EDGUpdateUrgencyForced;
    }
    if ([_latest[@"update_available"] boolValue]) {
        return EDGUpdateUrgencyOptional;
    }
    return EDGUpdateUrgencyNone;
}

#pragma mark - 公告

- (NSString *)announcement {
    id a = _latest[@"announcement"];
    return [a isKindOfClass:NSString.class] ? a : @"";
}
- (BOOL)announcementIsPinned {
    id p = _latest[@"pinned"];
    return [p isKindOfClass:NSNumber.class] && [p boolValue];
}

#pragma mark - 运维闸门

- (BOOL)maintenanceOn {
    NSDictionary *m = _latest[@"maintenance"];
    return [m isKindOfClass:NSDictionary.class] && [m[@"on"] boolValue];
}
- (NSString *)maintenanceReason {
    NSDictionary *m = _latest[@"maintenance"];
    id r = [m isKindOfClass:NSDictionary.class] ? m[@"reason"] : nil;
    return [r isKindOfClass:NSString.class] ? r : @"";
}
- (BOOL)fuseOn {
    NSDictionary *f = _latest[@"fuse"];
    if (![f isKindOfClass:NSDictionary.class]) return NO;
    id mode = f[@"mode"];
    return [mode isKindOfClass:NSString.class] && ![mode isEqualToString:@"off"];
}
- (NSString *)fuseReason {
    NSDictionary *f = _latest[@"fuse"];
    id r = [f isKindOfClass:NSDictionary.class] ? f[@"reason"] : nil;
    return [r isKindOfClass:NSString.class] ? r : @"";
}
- (NSInteger)minBuild {
    id v = _latest[@"min_build"];
    return [v isKindOfClass:NSNumber.class] ? [v integerValue] : 0;
}

#pragma mark - 键值下发

- (NSDictionary *)payload { return _payload ?: @{}; }

- (nullable id)payloadValueForKeyPath:(NSString *)keyPath {
    if (!keyPath.length) return nil;
    id cur = self.payload;
    for (NSString *part in [keyPath componentsSeparatedByString:@"."]) {
        if (![cur isKindOfClass:NSDictionary.class]) return nil;
        cur = cur[part];
        if (!cur || cur == NSNull.null) return nil;
    }
    return cur;
}

- (nullable NSString *)payloadStringForKeyPath:(NSString *)keyPath {
    id v = [self payloadValueForKeyPath:keyPath];
    if ([v isKindOfClass:NSString.class]) return v;
    if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    return nil;
}

- (nullable NSDictionary *)payloadDictionaryForKeyPath:(NSString *)keyPath {
    id v = [self payloadValueForKeyPath:keyPath];
    return [v isKindOfClass:NSDictionary.class] ? v : nil;
}

- (NSInteger)payloadIntegerForKeyPath:(NSString *)keyPath defaultValue:(NSInteger)def {
    id v = [self payloadValueForKeyPath:keyPath];
    return [v isKindOfClass:NSNumber.class] ? [v integerValue] : def;
}

- (BOOL)payloadBoolForKeyPath:(NSString *)keyPath defaultValue:(BOOL)def {
    id v = [self payloadValueForKeyPath:keyPath];
    return [v isKindOfClass:NSNumber.class] ? [v boolValue] : def;
}

- (nullable NSDictionary *)offsetsForVariant:(nullable NSString *)variant {
    NSDictionary *offsets = [self payloadDictionaryForKeyPath:@"offsets"];
    if (offsets) {
        if (variant.length) {
            id v = offsets[variant];
            if ([v isKindOfClass:NSDictionary.class]) return v;
        }
        id def = offsets[@"default"];
        if ([def isKindOfClass:NSDictionary.class]) return def;
        return offsets;
    }
    // 兼容扁平写法：offsets.default / offsets.beta 直接挂在 data 下
    if (variant.length) {
        NSDictionary *v = [self payloadDictionaryForKeyPath:
                           [@"offsets." stringByAppendingString:variant]];
        if (v) return v;
    }
    return [self payloadDictionaryForKeyPath:@"offsets.default"];
}

- (BOOL)featureAllowed:(NSString *)featureKey {
    // 总开关关掉就全关
    if (![self payloadBoolForKeyPath:@"feature.master" defaultValue:YES]) return NO;
    return [self payloadBoolForKeyPath:featureKey defaultValue:YES];
}

- (double)numberForKeyPath:(NSString *)keyPath defaultValue:(double)def {
    id v = [self payloadValueForKeyPath:keyPath];
    return [v isKindOfClass:NSNumber.class] ? [v doubleValue] : def;
}

#pragma mark - 启动闸门

- (nullable NSString *)blockingReason {
    if (self.maintenanceOn) {
        return self.maintenanceReason.length ? self.maintenanceReason
                                             : @"服务器维护中，请稍后再试";
    }
    if (self.fuseOn) {
        return self.fuseReason.length ? self.fuseReason
                                      : @"服务已熔断，请联系管理员";
    }
    if (self.urgency == EDGUpdateUrgencyBlocked) {
        return [NSString stringWithFormat:@"当前版本过低（build %@ < %ld），请更新",
                kAppBuild, (long)self.minBuild];
    }
    if (self.urgency == EDGUpdateUrgencyForced) {
        return self.updateNotes.length ? self.updateNotes : @"需要更新到最新版本";
    }
    return nil;
}

- (BOOL)hasFreshState {
    return self.lastRefreshAt > 0;
}

@end
