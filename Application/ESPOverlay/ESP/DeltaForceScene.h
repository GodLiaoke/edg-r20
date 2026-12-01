#pragma once
#include "DeltaForceEntities.h"
#include <unordered_map>

namespace dfmscene {
using namespace dfmreader;
inline constexpr size_t DiscoveryBatchSize = 24;
inline constexpr unsigned DiscoveryYieldMicroseconds = 250;
enum Kind : unsigned { Other=0, Character=1, Loot=2, Container=4 };
struct Identity {
    uint64_t cls=0,outer=0;
    uint32_t flags=0,name=0,number=0,index=0;
    bool Same(const Identity &b) const {
        return cls==b.cls&&outer==b.outer&&name==b.name&&number==b.number&&index==b.index;
    }
};
static_assert(sizeof(Identity)==32);
static_assert(DFMOffsets::UObject::ClassPrivate_C==8 && DFMOffsets::UObject::OuterPrivate_C==16 &&
    DFMOffsets::UObject::NamePrivate_C==28 && DFMOffsets::UObject::InternalIndex_C==36);
template<class Read> bool ReadIdentity(Read &read,uint64_t actor,Identity &out) {
    out={};if(!Valid(actor)||!read(actor+8,&out,sizeof(out)))return false;
    out.cls=Pointer(out.cls);out.outer=Pointer(out.outer);return Valid(out.cls)&&Valid(out.outer);
}
struct Route { Identity identity; unsigned kind=Other; };
struct Snapshot {
    std::vector<uint64_t> actors;
    std::vector<Route> routes;
    EntityTrace trace;
    size_t sourceActors=0;
    double scanMilliseconds=0;
    double maxBatchMilliseconds=0;
    unsigned scanBatches=0;
    size_t classCatalogSize=0;
};
struct ClassInfo { unsigned kind=Other;bool complete=false; };
struct ClassCatalog {
    uint64_t generation=0;
    std::unordered_map<uint64_t,ClassInfo> entries;
    void Reset(uint64_t currentGeneration) {
        if(generation==currentGeneration)return;
        generation=currentGeneration;entries.clear();
    }
};
template<class Read,class Resolve> ClassInfo Classify(Read &read,uint64_t cls,Resolve &resolve) {
    ClassInfo result;bool complete=true;
    std::array<uint64_t,32> seen{};
    for(size_t depth=0;depth<seen.size()&&Valid(cls);++depth) {
        if(std::find(seen.begin(),seen.begin()+depth,cls)!=seen.begin()+depth)return result;
        seen[depth]=cls;std::string name=resolve(cls);
        if(name.empty())complete=false;
        std::transform(name.begin(),name.end(),name.begin(),[](unsigned char c){return std::tolower(c);});
        if(name=="gpcharacterbase"||name=="dfmcharacter")result.kind|=Character;
        if(name=="inventorypickup"||name=="pickupbase")result.kind|=Loot;
        if(name.find("inventorypickup_deadbody")!=std::string::npos ||
           name.find("inventorypickup_jailbreakdeadbody")!=std::string::npos ||
           name.find("inventorypickup_openbox")!=std::string::npos ||
           name.find("inventorypickup_container")!=std::string::npos ||
           name.find("interactor_singleitemcontainer")!=std::string::npos ||
           name=="interactorbase"||name=="interactorbaseproxy")result.kind|=Container;
        uint64_t parent=0;if(!read(cls+DFMOffsets::UStruct::SuperStruct,&parent,sizeof(parent)))return result;
        cls=Pointer(parent);if(!cls){result.complete=complete;return result;}
    }
    return result;
}
template<class Read,class Resolve,class Yield>
Snapshot SelectBatched(Read &read,const EntitySnapshot &discovery,Resolve &resolve,
                       ClassCatalog *catalog,Yield &yield,size_t batchSize=128) {
    Snapshot out;out.trace=discovery.trace;out.sourceActors=discovery.actors.size();
    std::unordered_map<uint64_t,ClassInfo> transientClasses;
    std::unordered_map<uint64_t,bool> structuralFallback;
    if(!batchSize)batchSize=128;
    for(size_t index=0;index<discovery.actors.size();++index) {
        if(index&&index%batchSize==0)yield(index);
        const uint64_t actor=discovery.actors[index];
        Identity identity;if(!ReadIdentity(read,actor,identity))continue;
        ClassInfo info;bool found=false;
        if(catalog) {
            const auto persistent=catalog->entries.find(identity.cls);
            if(persistent!=catalog->entries.end()){info=persistent->second;found=true;}
        }
        if(!found) {
            const auto transient=transientClasses.find(identity.cls);
            if(transient!=transientClasses.end()){info=transient->second;found=true;}
        }
        if(!found) {
            info=Classify(read,identity.cls,resolve);
            // Positive routes and complete negative routes are class-invariant
            // for a target generation. Incomplete negatives are retried next
            // scan, but only once per class during this scan.
            if(catalog&&(info.kind||info.complete))catalog->entries.emplace(identity.cls,info);
            else transientClasses.emplace(identity.cls,info);
        }
        unsigned kind=info.kind;
        if(!kind&&!info.complete) {
            auto fallback=structuralFallback.find(identity.cls);
            if(fallback==structuralFallback.end())
                fallback=structuralFallback.emplace(identity.cls,CharacterStructure(read,actor)).first;
            if(fallback->second) {
                kind=Character;
                if(catalog)catalog->entries[identity.cls]={Character,false};
            }
        }
        if(kind){out.actors.push_back(actor);out.routes.push_back({identity,kind});}
    }
    yield(discovery.actors.size());
    return out;
}
template<class Read,class Resolve> Snapshot Select(Read &read,const EntitySnapshot &discovery,Resolve &resolve) {
    auto noYield=[](size_t){};
    return SelectBatched(read,discovery,resolve,nullptr,noYield);
}
template<class Read> bool Live(Read &read,uint64_t actor,const Route &route) {
    Identity current;return ReadIdentity(read,actor,current)&&current.Same(route.identity);
}
}
