#include "HUD/HUDFrameRate.h"
#include <iostream>
int main() {
    struct Case {int reported,maximum,minimum;};
    const Case cases[]={{0,60,60},{60,60,60},{90,90,60},{120,120,60},{144,120,60}};
    int failed=0;
    for(const auto &value:cases) {
        const int maximum=hudrate::DeviceMaximum(value.reported);
        const int minimum=hudrate::DeviceMinimum(value.reported);
        const bool pass=maximum==value.maximum&&minimum==value.minimum;
        std::cout<<(pass?"PASS ":"FAIL ")<<"reported="<<value.reported
                 <<" range="<<minimum<<'-'<<maximum<<" preferred="<<maximum<<'\n';
        failed+=!pass;
    }
    std::cout<<"HUD FRAME RATE "<<(failed?"FAIL":"PASS")<<": failures="<<failed<<'\n';
    return failed?1:0;
}
