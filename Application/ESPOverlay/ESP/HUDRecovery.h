#pragma once
#include <cstdint>
namespace hudrecovery {
// A data-layout failure does not imply that the process or its memory session died.
// Probe a known readable image header at most once per second after failed frames.
class Recovery {
    unsigned failures_ = 0;
    double nextProbe_ = 0;
public:
    template<class Probe> bool Update(bool frameValid, double now, Probe probe) {
        if (frameValid) { failures_=0; return false; }
        if (failures_<8) ++failures_;
        if (failures_<8 || now<nextProbe_) return false;
        nextProbe_=now+1.0;
        failures_=0;
        return !probe();
    }
};
}
