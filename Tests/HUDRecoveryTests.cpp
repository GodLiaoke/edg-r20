#include "HUDRecovery.h"
#include "ESPDiagnostics.h"
#include <cassert>
#include <iostream>
int main() {
    hudrecovery::Recovery stable;
    unsigned probes=0,rebinds=0;
    for(int frame=0;frame<9000;++frame)
        rebinds+=stable.Update(false,frame/90.0,[&] {++probes;return true;});
    assert(rebinds==0 && probes>=90 && probes<=100);
    std::cout<<"STABLE TARGET PASS: 9000 invalid data frames; no rebind; probes capped at 1Hz\n";
    hudrecovery::Recovery dead;
    for(int frame=0;frame<7;++frame)assert(!dead.Update(false,frame/90.0,[]{return false;}));
    assert(dead.Update(false,7/90.0,[]{return false;}));
    for(int frame=8;frame<96;++frame)assert(!dead.Update(false,frame/90.0,[]{return false;}));
    assert(dead.Update(false,2.0,[]{return false;}));
    hudrecovery::Recovery intermittent;
    for(int frame=0;frame<10000;++frame)
        assert(!intermittent.Update(frame%4==0,frame/90.0,[]{assert(false);return false;}));
    std::cout<<"RECOVERY PASS: failed target probe rebinds; successful data resets failure threshold\n";
    espdiagnostics::LogGate gate;
    using S=espdiagnostics::Stage;
    assert(gate.Take(S::World,0));assert(!gate.Take(S::Actors,.5));
    assert(gate.Take(S::Actors,1));assert(!gate.Take(S::Actors,2));
    assert(gate.Take(S::Actors,6));
    for(int i=1;i<90;++i)assert(!gate.Take(i%2?S::World:S::Actors,6+i/90.0));
    assert(gate.Take(S::CameraEncrypted,7));
    std::cout<<"DIAGNOSTICS PASS: changed stages capped at 1Hz; repeated stages at 0.2Hz\n";
}
