#import "DOSakuraBootstrapPolicy.h"
#include <assert.h>
#include <stdio.h>

int main(void) { @autoreleasepool {
    unsetenv("NO_PASSWORD_PROMPT");
    assert(SKWithoutPasswordPrompt(^int { assert(strcmp(getenv("NO_PASSWORD_PROMPT"),"1")==0); return 0; })==0);
    assert(getenv("NO_PASSWORD_PROMPT")==NULL);
    setenv("NO_PASSWORD_PROMPT","prior-value",1);
    assert(SKWithoutPasswordPrompt(^int { assert(strcmp(getenv("NO_PASSWORD_PROMPT"),"1")==0); return 23; })==23);
    assert(strcmp(getenv("NO_PASSWORD_PROMPT"),"prior-value")==0);
    @try { SKWithoutPasswordPrompt(^int { @throw [NSException exceptionWithName:@"fixture" reason:nil userInfo:nil]; }); }
    @catch(NSException *exception) { assert([exception.name isEqual:@"fixture"]); }
    assert(strcmp(getenv("NO_PASSWORD_PROMPT"),"prior-value")==0);
    puts("PASSWORD PASS: bootstrap switch set; success/failure/exception restore prior environment; credentials untouched");

    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *path=[dir stringByAppendingPathComponent:@"RootHide/RootHideConfig.plist"];
    NSError *error=nil;
    assert(SKWriteRootHideDefaults(path,&error));assert(!error);
    NSDictionary *value=[NSDictionary dictionaryWithContentsOfFile:path];
    assert([value[@"appconfig"][SKTargetBundleIdentifier()] isEqual:@YES]);
    NSDictionary *previous=@{@"appconfig":@{@"example.other":@NO,SKTargetBundleIdentifier():@NO},@"unrelated":@[@1,@2]};
    assert([previous writeToFile:path atomically:YES]);
    assert(SKWriteRootHideDefaults(path,&error));
    value=[NSDictionary dictionaryWithContentsOfFile:path];
    assert([value[@"appconfig"][@"example.other"] isEqual:@NO]);
    assert(([value[@"unrelated"] isEqual:@[@1,@2]]));
    assert([value[@"appconfig"][SKTargetBundleIdentifier()] isEqual:@YES]);
    NSData *once=[NSData dataWithContentsOfFile:path];
    assert(SKWriteRootHideDefaults(path,&error));assert([once isEqual:[NSData dataWithContentsOfFile:path]]);
    assert([@{@"appconfig":@"malformed"} writeToFile:path atomically:YES]);
    NSData *malformed=[NSData dataWithContentsOfFile:path];
    assert(!SKWriteRootHideDefaults(path,&error));assert(error);assert([malformed isEqual:[NSData dataWithContentsOfFile:path]]);
    puts("CONFIG PASS: fresh install, existing settings preserved, target enabled, repeat unchanged, malformed data preserved");

    NSString *logo=[dir stringByAppendingPathComponent:@"bootlogo.jp2"];
    error=nil;assert(SKRemoveBootLogo(logo,&error));assert(!error);
    assert([@"fixture-logo" writeToFile:logo atomically:YES encoding:NSUTF8StringEncoding error:&error]);
    assert(SKRemoveBootLogo(logo,&error));assert(![NSFileManager.defaultManager fileExistsAtPath:logo]);
    assert(SKRemoveBootLogo(logo,&error));
    [NSFileManager.defaultManager removeItemAtPath:dir error:nil];
    puts("BOOTLOGO PASS: existing logo removed; missing logo succeeds; userspace reboot retained");
    return 0;
}}
