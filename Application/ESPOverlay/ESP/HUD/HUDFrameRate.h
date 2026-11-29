#pragma once
#include <algorithm>
namespace hudrate {
inline int DeviceMaximum(int reported) {return reported>0?std::clamp(reported,1,120):60;}
inline int DeviceMinimum(int reported) {return std::min(60,DeviceMaximum(reported));}
inline double BudgetMilliseconds(int reported) {return 1000.0/DeviceMaximum(reported);}
}
