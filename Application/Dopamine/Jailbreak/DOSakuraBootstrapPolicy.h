#pragma once
#import <Foundation/Foundation.h>
#include <errno.h>
#include <stdlib.h>

static inline NSString *SKTargetBundleIdentifier(void) { return @"com.tencent.tmgp.dfm"; }

// The shipped bootstrap supports this switch. Preserve the caller's environment
// and existing account credentials instead of providing a replacement password.
static inline int SKWithoutPasswordPrompt(int (^operation)(void)) {
    const char *value = getenv("NO_PASSWORD_PROMPT");
    NSString *previous = value ? [NSString stringWithUTF8String:value] : nil;
    if (setenv("NO_PASSWORD_PROMPT", "1", 1) != 0) return errno;
    @try { return operation(); }
    @finally {
        if (previous) setenv("NO_PASSWORD_PROMPT", previous.UTF8String, 1);
        else unsetenv("NO_PASSWORD_PROMPT");
    }
}

static inline NSError *SKConfigurationError(NSString *message) {
    return [NSError errorWithDomain:@"SakuraConfiguration" code:1
                          userInfo:@{NSLocalizedDescriptionKey:message}];
}

static inline BOOL SKWriteRootHideDefaults(NSString *path, NSError **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableDictionary *config = [NSMutableDictionary dictionary];
    if ([fm fileExistsAtPath:path]) {
        NSData *data = [NSData dataWithContentsOfFile:path options:0 error:error];
        if (!data) return NO;
        id value = [NSPropertyListSerialization propertyListWithData:data
            options:NSPropertyListMutableContainersAndLeaves format:nil error:error];
        if (![value isKindOfClass:NSDictionary.class]) {
            if (error && !*error) *error = SKConfigurationError(@"RootHide 配置格式异常");
            return NO;
        }
        config = [value mutableCopy];
    }
    id currentApps = config[@"appconfig"];
    if (currentApps && ![currentApps isKindOfClass:NSDictionary.class]) {
        if (error) *error = SKConfigurationError(@"RootHide 应用配置格式异常");
        return NO;
    }
    NSMutableDictionary *apps = currentApps ? [currentApps mutableCopy] : [NSMutableDictionary dictionary];
    if ([apps[SKTargetBundleIdentifier()] isEqual:@YES]) return YES;
    apps[SKTargetBundleIdentifier()] = @YES;
    config[@"appconfig"] = apps;
    if (![fm createDirectoryAtPath:path.stringByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0755} error:error]) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:config
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    return data && [data writeToFile:path options:NSDataWritingAtomic error:error];
}

static inline BOOL SKRemoveBootLogo(NSString *path, NSError **error) {
    if ([NSFileManager.defaultManager removeItemAtPath:path error:error]) return YES;
    if (error && [(*error).domain isEqualToString:NSCocoaErrorDomain] && (*error).code == NSFileNoSuchFileError) {
        *error = nil;
        return YES;
    }
    return NO;
}
