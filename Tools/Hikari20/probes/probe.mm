#import <UIKit/UIKit.h>
#include <string>
#include <vector>

static const char *kObjCppSecret = "HIKARI20_PROBE_SECRET_CPP";

extern "C" NSUInteger hikari_objcpp_probe(void)
{
    std::vector<std::string> values{kObjCppSecret, "arm64"};
    return values.front().size() + UIScreen.mainScreen.bounds.size.width;
}
