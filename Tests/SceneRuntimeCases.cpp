#include "DeltaForceScene.h"
#include <cstring>
#include <iostream>
#include <map>
using namespace dfmreader;
struct Memory {
    std::map<uint64_t,uint8_t> bytes;
    size_t reads=0;
    bool operator()(uint64_t address,void *out,size_t size) {
        ++reads;
        for(size_t i=0;i<size;++i) if(!bytes.count(address+i)) {std::memset(out,0,size);return false;}
        for(size_t i=0;i<size;++i) static_cast<uint8_t*>(out)[i]=bytes[address+i];
        return true;
    }
    template<class T> void put(uint64_t address,const T &value) {
        for(size_t i=0;i<sizeof(value);++i) bytes[address+i]=reinterpret_cast<const uint8_t*>(&value)[i];
    }
};
int main() {
    constexpr uint64_t level=0x200000000,character=0x300000000,loot=0x300010000;
    constexpr uint64_t irrelevant=0x300020000,charClass=0x400000000,lootClass=0x400010000;
    constexpr uint64_t otherClass=0x400020000,characterBase=0x400030000,pickupBase=0x400040000;
    Memory memory;
    auto object=[&](uint64_t actor,uint64_t cls,uint32_t index) {
        dfmscene::Identity identity;
        identity.cls=cls;identity.outer=level;identity.name=index;identity.index=index;
        memory.put(actor+8,identity);
    };
    object(character,charClass,1);object(loot,lootClass,2);object(irrelevant,otherClass,3);
    memory.put(charClass+0x40,characterBase);memory.put(characterBase+0x40,uint64_t{});
    memory.put(lootClass+0x40,pickupBase);memory.put(pickupBase+0x40,uint64_t{});
    memory.put(otherClass+0x40,uint64_t{});
    std::map<uint64_t,std::string> names={{charClass,"BP_Player"},{characterBase,"GPCharacterBase"},
        {lootClass,"BP_Item"},{pickupBase,"PickupBase"},{otherClass,"StaticMeshActor"}};
    auto resolve=[&](uint64_t cls){return names[cls];};
    EntitySnapshot discovery;discovery.actors={character,loot,irrelevant};
    const auto selected=dfmscene::Select(memory,discovery,resolve);
    const bool reduced=selected.sourceActors==3&&selected.actors.size()==2&&selected.routes.size()==2;
    const bool routes=reduced&&(selected.routes[0].kind&dfmscene::Character)&&
        (selected.routes[1].kind&dfmscene::Loot);
    const size_t classifiedReads=memory.reads;
    const bool live=reduced&&dfmscene::Live(memory,character,selected.routes[0]);
    memory.put(character+36,uint32_t{99});
    const bool staleRejected=reduced&&!dfmscene::Live(memory,character,selected.routes[0]);
    EntitySnapshot bulkKnown;
    for(uint32_t i=0;i<384;++i) {
        const uint64_t actor=0x500000000ULL+static_cast<uint64_t>(i)*0x100;
        object(actor,otherClass,1000+i);bulkKnown.actors.push_back(actor);
    }
    dfmscene::ClassCatalog catalog;catalog.Reset(77);
    size_t yields=0;
    auto yield=[&](size_t){++yields;};
    const size_t knownBefore=memory.reads;
    const auto firstBulk=dfmscene::SelectBatched(
        memory,bulkKnown,resolve,&catalog,yield,dfmscene::DiscoveryBatchSize);
    const size_t firstBulkReads=memory.reads-knownBefore;
    yields=0;
    const size_t secondBefore=memory.reads;
    const auto secondBulk=dfmscene::SelectBatched(
        memory,bulkKnown,resolve,&catalog,yield,dfmscene::DiscoveryBatchSize);
    const size_t secondBulkReads=memory.reads-secondBefore;
    const bool batched=firstBulk.actors.empty()&&secondBulk.actors.empty()&&
        yields>=16&&catalog.entries.size()==1&&secondBulkReads<firstBulkReads&&
        dfmscene::DiscoveryYieldMicroseconds==250;

    constexpr uint64_t unknownClass=0x400050000;
    EntitySnapshot bulkUnknown;
    for(uint32_t i=0;i<384;++i) {
        const uint64_t actor=0x600000000ULL+static_cast<uint64_t>(i)*0x100;
        object(actor,unknownClass,2000+i);bulkUnknown.actors.push_back(actor);
    }
    auto noYield=[](size_t){};
    const size_t unknownBefore=memory.reads;
    const auto unknown=dfmscene::SelectBatched(memory,bulkUnknown,resolve,nullptr,noYield,1024);
    const size_t unknownReads=memory.reads-unknownBefore;
    const bool boundedFallback=unknown.actors.empty()&&unknownReads<=bulkUnknown.actors.size()+4;
    std::cout<<(reduced&&routes?"PASS":"FAIL")
             <<" metadata filter source=3 candidates="<<selected.actors.size()<<'\n';
    std::cout<<(live&&staleRejected?"PASS":"FAIL")
             <<" live identity rechecked; screen coordinates absent from snapshot"<<'\n';
    std::cout<<"CLASSIFICATION READS="<<classifiedReads
             <<" LIVE READS="<<(memory.reads-classifiedReads)<<'\n';
    std::cout<<(batched?"PASS":"FAIL")<<" class catalog reused; batches="<<yields
             <<" first_reads="<<firstBulkReads<<" second_reads="<<secondBulkReads<<'\n';
    std::cout<<(boundedFallback?"PASS":"FAIL")
             <<" incomplete class structure probed once; actors="<<bulkUnknown.actors.size()
             <<" reads="<<unknownReads<<'\n';
    return reduced&&routes&&live&&staleRejected&&batched&&boundedFallback?0:1;
}
