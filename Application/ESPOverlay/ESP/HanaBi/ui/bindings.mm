#include "ui/bindings.h"
#include "ESPFeatureSettings.h"
#include "DeltaForceContainerTable.h"
#include <algorithm>
#include <cmath>
#include <vector>
namespace hb {
void Binding::Set(double value) const {
    if (!std::isfinite(value)) return;
    value = std::clamp(value, minimum, maximum);
    if (kind==ControlKind::Integer) value=std::clamp(std::round(value/step)*step,minimum,maximum);
    if (kind==ControlKind::Rate) value=value<75?60:(value<105?90:120);
    write(argument,value);
}
const Binding* Bindings(size_t& count) {
#define HB_VALUE(name,label,page,kind,low,high,step,type) {#name,label,page,ControlKind::kind,low,high,step,[](int)->double{return ESPGet##name();},[](int,double v){ESPSet##name((type)v);}},
#define HB_BOOL(n,l,p) HB_VALUE(n,l,p,Toggle,0,1,1,bool)
#define HB_INT(n,l,p,a,b,s) HB_VALUE(n,l,p,Integer,a,b,s,int)
#define HB_FLOAT(n,l,p,a,b,s) HB_VALUE(n,l,p,Number,a,b,s,float)
#define HB_COLOR(n,l,p) HB_VALUE(n,l,p,Color,0,4294967295.0,1,uint32_t)
#define HB_RATE(n,l,p) HB_VALUE(n,l,p,Rate,60,120,30,int)
    static const std::vector<Binding> values=[] {
        std::vector<Binding> result={
#include "ui/bindings.inc"
        };
        return result;
    }();
#undef HB_VALUE
#undef HB_BOOL
#undef HB_INT
#undef HB_FLOAT
#undef HB_COLOR
#undef HB_RATE
    count=values.size();return values.data();
}
}
