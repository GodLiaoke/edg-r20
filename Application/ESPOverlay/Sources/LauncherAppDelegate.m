#import "LauncherAppDelegate.h"
#import "LauncherViewController.h"

@implementation LauncherAppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)application;
    (void)launchOptions;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[LauncherViewController alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}

@end
