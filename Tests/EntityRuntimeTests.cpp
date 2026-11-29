#ifdef ENTITY_BASELINE
#include "DeltaForceRuntime.h"
#else
#include "DeltaForceEntities.h"
#endif
#include <cassert>
#include <iostream>
#include <map>
#include <mutex>
#include <atomic>
#include <unordered_map>
#include <vector>
#include <algorithm>
using namespace dfmreader;
struct Memory {
    std::map<uint64_t,uint8_t> bytes;
    size_t reads=0;
    bool operator()(uint64_t a,void *dst,size_t n) {
        ++reads;
        for(size_t i=0;i<n;++i) if(!bytes.count(a+i)){std::memset(dst,0,n);return false;}
        for(size_t i=0;i<n;++i) static_cast<uint8_t*>(dst)[i]=bytes[a+i];
        return true;
    }
    void zero(uint64_t a,size_t n) {for(size_t i=0;i<n;++i)bytes[a+i]=0;}
    template<class T> void put(uint64_t a,const T &v) {
        for(size_t i=0;i<sizeof(v);++i)bytes[a+i]=reinterpret_cast<const uint8_t*>(&v)[i];
    }
};
constexpr uint64_t base=0x100000000,world=0x200000000,level=0x200010000;
constexpr uint64_t actor=0x300000000,other=0x300010000,cls=0x400000000;
[[maybe_unused]] constexpr uint64_t super=0x400010000;
constexpr uint64_t block=0x500000000,first=0x600000000,second=0x600010000;
static Memory memory;
#ifdef ENTITY_BASELINE
template<class T> T Read(uint64_t a) {T v{};memory(a,&v,sizeof(v));return v;}
#define IS_VALID_UVA(p) dfmreader::Valid(p)
static std::mutex gDirectReadCacheMutex;
static std::atomic<uint64_t> gCachedNamePool{0};
static std::unordered_map<uint32_t,std::string> gBoneNameCache;
static uint64_t CanonicalObjectPointer(uint64_t p){return Pointer(p);}
// These definitions are extracted byte-for-byte from the selected baseline.
#include "baseline-name.inc"
static std::string ResolveObjectName(uint64_t obj,uint64_t b){return ResolveBoneName(b,Read<uint32_t>(obj+0x1C));}
#include "baseline-chain.inc"
#endif
void name(uint32_t id,const std::string &s,bool wide=false) {
    memory.put(base+0x173776C0+DFMOffsets::FNamePool::BlocksOff,block);
    const uint64_t a=block+id*2;
    memory.put(a,static_cast<uint16_t>((s.size()<<6)|(wide?1:0)));
    for(size_t i=0;i<s.size();++i) {
        if(wide)memory.put(a+2+i*2,static_cast<uint16_t>(s[i]));
        else memory.put(a+2+i,static_cast<uint8_t>(s[i]));
    }
}
void object(uint64_t obj,uint64_t owner,uint64_t type=cls) {
    memory.put(obj+8,type);memory.put(obj+0x10,owner);
}
void arraysFixture() {
    memory=Memory{};
    memory.zero(level,0xD0);memory.put(level+0xA8,world);
    object(actor,level);object(other,level);
    memory.put(first,actor);memory.put(second,actor);memory.put(second+8,other);
    memory.put(level+0x40,Array{first,1,1});memory.put(level+0x80,Array{second,2,2});
}
#ifndef ENTITY_BASELINE
void characterFixture() {
    memory=Memory{};object(actor,level);
    const uint64_t offsets[]={0x3D0,0x3D8,0x3E0,0x10B8,0x10C0};
    for(size_t i=0;i<5;++i) {
        uint64_t component=0x700000000+i*0x10000;
        memory.put(actor+offsets[i],component);object(component,actor);
    }
    memory.put(actor+0x180,uint64_t{0x700020000});
    memory.put(actor+0x47C,40.0f);
    memory.put(0x700010000+0x1DC,600.0f);
    memory.put(0x700030000+DFMOffsets::UGPHealthDataComponent::HealthSet,uint64_t{0x800000000});
}
#endif
int main() {
    name(128,"GPCharacterBase");
    memory.put(cls+0x1C,uint32_t{128});memory.put(cls+0x40,uint64_t{0});
#ifdef ENTITY_BASELINE
    assert(ResolveBoneName(base,128).empty());
    assert(!ClassChainMatches(cls,base,[](const std::string &s){return s=="GPCharacterBase";}));
    std::cout<<"BASELINE REPRODUCED: readable 15-byte class name rejected by fixed 64-byte read; character rejected\n";
    name(256,std::string(80,'A'));assert(ResolveBoneName(base,256).empty());
    name(384,"DFMCharacter",true);assert(ResolveBoneName(base,384).empty());
    std::cout<<"BASELINE REPRODUCED: 80-byte and UTF-16 class names rejected\n";
    arraysFixture();const auto address=ActorArrayAddress(memory,level);
    assert(address==level+0x40);Array a{};assert(memory(address,&a,sizeof(a)));assert(a.count==1);
    std::cout<<"BASELINE REPRODUCED: first valid array exposes 1 of 2 actors; second array omitted\n";
#else
    assert(Name(memory,base,128)=="GPCharacterBase");
    auto resolve=[](uint64_t obj){uint32_t id=0;return memory(obj+0x1C,&id,sizeof(id))?Name(memory,base,id):std::string{};};
    assert(CharacterClass(memory,cls,resolve)==ClassResult::Character);
    name(256,std::string(80,'A'));assert(Name(memory,base,256)==std::string(80,'A'));
    name(384,"DFMCharacter",true);assert(Name(memory,base,384)=="DFMCharacter");
    name(0,"None");assert(Name(memory,base,0)=="None");
    memory.put(block+512*2,uint16_t{(2<<6)|1});memory.put(block+512*2+2,uint16_t{0xD83C});
    memory.put(block+512*2+4,uint16_t{0xDF38});assert(Name(memory,base,512)=="\xF0\x9F\x8C\xB8");
    memory.put(block+512*2+4,uint16_t{'A'});assert(Name(memory,base,512).empty());
    memory.bytes.erase(block+128*2+3);assert(Name(memory,base,128).empty());
    assert(CharacterClass(memory,cls,resolve)==ClassResult::Unknown);
    name(128,"GPCharacterBase");memory.put(cls+0x1C,uint32_t{256});memory.put(cls+0x40,super);
    memory.put(super+0x1C,uint32_t{128});memory.put(super+0x40,uint64_t{0});
    assert(CharacterClass(memory,cls,resolve)==ClassResult::Character);
    memory.put(super+0x1C,uint32_t{256});memory.put(super+0x40,cls);
    assert(CharacterClass(memory,cls,resolve)==ClassResult::Unknown);
    memory.put(super+0x40,uint64_t{0});assert(CharacterClass(memory,cls,resolve)==ClassResult::Other);
    std::cout<<"NAME/CLASS PASS: exact length, long/wide/surrogate names; short read, cycle and unresolved chain distinguished\n";

    characterFixture();assert(CharacterStructure(memory,actor));
    memory.put(actor+0x47C,65.0f);assert(CharacterStructure(memory,actor));
    memory.put(0x700010000+0x10,other);assert(!CharacterStructure(memory,actor));
    characterFixture();memory.put(actor+0x180,other);assert(!CharacterStructure(memory,actor));
    memory=Memory{};memory.put(actor+0x47C,40.0f);assert(!CharacterStructure(memory,actor));
    std::cout<<"STRUCTURE PASS: owned character/GP components accepted; 40-only impostor, wrong owner and root rejected\n";

    arraysFixture();auto found=CollectActors(memory,world,level);
    assert(found.actors==std::vector<uint64_t>({actor,other}));assert(found.trace.arrays==2 && found.trace.duplicates==1);
    memory.put(level+0x80,Array{second,2,1});found=CollectActors(memory,world,level);
    assert(found.actors.size()==1);
    arraysFixture();memory.put(level+0x80,Array{});
    constexpr uint64_t cluster=0x900000000,stream=0x900010000,levelData=0x900020000;
    memory.put(level+0xC8,cluster);memory.put(cluster+0x28,Array{second,2,2});
    found=CollectActors(memory,world,level);assert(found.actors.size()==2 && found.trace.clusters==1);
    memory.put(cluster+0x28,Array{});memory.zero(stream,0xD0);memory.put(stream+0xA8,world);
    memory.put(world+DFMOffsets::UWorld::Levels,Array{levelData,2,2});memory.put(levelData,level);memory.put(levelData+8,stream);
    object(other,stream);memory.put(stream+0x80,Array{second+8,1,1});
    found=CollectActors(memory,world,level);assert(found.actors.size()==2 && found.trace.levels==2);
    memory.put(stream+0xA8,other);found=CollectActors(memory,world,level);assert(found.actors.size()==1);
    std::cout<<"ARRAYS PASS: all candidates merged; deduplication, bad capacity, clusters, streamed-level ownership checked\n";

    arraysFixture();memory.put(level+0x80,Array{});
    constexpr uint64_t state=0xA00000000,ps=0xA00010000,playerData=0xA00020000;
    memory.put(world+DFMOffsets::UWorld::GameState,state);
    memory.put(state+DFMOffsets::AGameStateBase::PlayerArray,Array{playerData,1,1});memory.put(playerData,ps);
    memory.put(ps+DFMOffsets::APlayerState::PawnPrivate,other);memory.put(other+DFMOffsets::APawn::PlayerState,ps);
    found=CollectActors(memory,world,level);assert(found.actors.size()==2 && found.trace.players==1);
    memory.put(other+DFMOffsets::APawn::PlayerState,state);
    found=CollectActors(memory,world,level);assert(found.actors.size()==1);
    std::cout<<"PLAYER ARRAY PASS: bidirectional pawn/player-state relation adds missing player; stale relation rejected\n";

    arraysFixture();EntityCache cache;
    assert(cache.Get(memory,1,world,level,1).actors.size()==2);size_t reads=memory.reads;
    assert(cache.Get(memory,1,world,level,1.1).actors.size()==2 && memory.reads==reads);
    memory.put(level+0x80,Array{});
    assert(cache.Get(memory,1,world,level,1.5).actors.size()==1);
    arraysFixture();assert(cache.Get(memory,2,world,level,1.6).actors.size()==2);
    assert(cache.Get(memory,2,other,level,1.7).actors.empty());
    assert(cache.Get(memory,2,world,level,1.8).actors.size()==2);
    memory.put(level+0x80,Array{});assert(cache.Get(memory,2,world,level,1.0).actors.size()==1);
    std::cout<<"CACHE PASS: no per-frame discovery reads; 2 Hz refresh; generation/world/time reset discards stale snapshots\n";
#endif
}
