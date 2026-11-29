#include "HUD/HUDLatestDiscovery.h"
#include <iostream>
struct Snapshot {int value=0;};
int main() {
    huddiscovery::Latest<Snapshot> latest;
    const huddiscovery::Scope first{1,2,3,4},second{2,2,3,4};
    auto request=latest.Begin(first,1.0);
    if(!request||latest.Get(first,1.0)) return 1;
    latest.Complete(*request,std::make_shared<const Snapshot>(Snapshot{7}),1.01);
    auto published=latest.Get(first,1.02);
    const bool current=published&&published->value==7;
    const bool delayed=!latest.Begin(first,1.10).has_value();
    const bool stillDelayed=!latest.Begin(first,1.70).has_value();
    auto cadenceRequest=latest.Begin(first,1.77);
    const bool cadence=delayed&&stillDelayed&&cadenceRequest.has_value();
    if(cadenceRequest)
        latest.Complete(*cadenceRequest,std::make_shared<const Snapshot>(Snapshot{8}),1.28);
    latest.Cancel();
    const bool cancelled=!latest.Get(first,1.28);
    auto replacement=latest.Begin(second,2.0);
    const bool latestOnly=replacement.has_value();
    std::cout<<(current?"PASS":"FAIL")<<" immutable latest metadata published\n";
    std::cout<<(cadence?"PASS":"FAIL")<<" 750ms discovery cadence; no frame queue\n";
    std::cout<<(cancelled&&latestOnly?"PASS":"FAIL")<<" scope change discards stale metadata\n";
    return current&&cadence&&cancelled&&latestOnly?0:1;
}
