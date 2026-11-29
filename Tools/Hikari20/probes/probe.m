#import <UIKit/UIKit.h>

static NSString *const kObjCSecret = @"HIKARI20_PROBE_SECRET_OBJC";

NSUInteger hikari_objc_probe(void)
{
    return kObjCSecret.length + UIScreen.mainScreen.bounds.size.width;
}
