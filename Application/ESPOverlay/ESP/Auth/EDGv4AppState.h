//
//  EDGv4AppState.h
//  EDG / ESPOverlay
//
//  一次拉全「运维态」：版本线 / 强制更新 / 公告 / 维护 / 熔断 / min_build，
//  外加服务端自定义键值下发（偏移表、功能开关、数值参数都在这里）。
//
//  数据源（都走 v4 加密通道，响应体 AES-256-GCM 加密）：
//    app/version  -> latest / update_available / force_update / announcement
//                    maintenance / fuse / min_build / app
//    app/payload  -> data{ pkey: value }，kind=json 自动解码为对象
//
#pragma once

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EDGUpdateUrgency) {
    EDGUpdateUrgencyNone = 0,
    EDGUpdateUrgencyOptional,
    EDGUpdateUrgencyForced,
    EDGUpdateUrgencyBlocked,
};

@interface EDGv4AppState : NSObject

+ (instancetype)sharedState;

- (void)refreshWithCompletion:(void (^)(BOOL ok, NSError *_Nullable error))completion;
- (BOOL)refreshSyncWithError:(NSError **)error;

@property (nonatomic, readonly) EDGUpdateUrgency urgency;
@property (nonatomic, readonly, copy) NSDictionary *latest;
@property (nonatomic, readonly, copy) NSString *latestVersion;
@property (nonatomic, readonly) NSInteger latestBuild;
@property (nonatomic, readonly, copy) NSString *updateURL;
@property (nonatomic, readonly, copy) NSString *updateNotes;
@property (nonatomic, readonly, copy) NSString *minVersion;

@property (nonatomic, readonly, copy) NSString *announcement;
@property (nonatomic, readonly) BOOL announcementIsPinned;

@property (nonatomic, readonly) BOOL maintenanceOn;
@property (nonatomic, readonly, copy) NSString *maintenanceReason;
@property (nonatomic, readonly) BOOL fuseOn;
@property (nonatomic, readonly, copy) NSString *fuseReason;
@property (nonatomic, readonly) NSInteger minBuild;

@property (nonatomic, readonly, copy) NSDictionary *payload;
- (nullable id)payloadValueForKeyPath:(NSString *)keyPath;
- (nullable NSString *)payloadStringForKeyPath:(NSString *)keyPath;
- (nullable NSDictionary *)payloadDictionaryForKeyPath:(NSString *)keyPath;
- (NSInteger)payloadIntegerForKeyPath:(NSString *)keyPath defaultValue:(NSInteger)def;
- (BOOL)payloadBoolForKeyPath:(NSString *)keyPath defaultValue:(BOOL)def;

- (nullable NSDictionary *)offsetsForVariant:(nullable NSString *)variant;
- (BOOL)featureAllowed:(NSString *)featureKey;
- (double)numberForKeyPath:(NSString *)keyPath defaultValue:(double)def;

- (nullable NSString *)blockingReason;

@property (nonatomic, readonly) NSTimeInterval lastRefreshAt;
@property (nonatomic, readonly) BOOL hasFreshState;

@end

NS_ASSUME_NONNULL_END
