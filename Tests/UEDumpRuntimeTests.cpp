#include "DeltaForceRuntime.h"
#include <cassert>
#include <iostream>
#include <limits>
#include <unordered_map>
#include <vector>
using namespace dfmreader;
struct Memory {
    std::unordered_map<uint64_t,uint8_t> bytes;
    std::vector<uint64_t> reads;
    bool operator()(uint64_t a,void *out,size_t n) {
        reads.push_back(a);
        auto *dst=static_cast<uint8_t *>(out);
        for(size_t i=0;i<n;++i) {
            auto it=bytes.find(a+i);
            if(it==bytes.end()) { std::memset(out,0,n);return false; }
            dst[i]=it->second;
        }
        return true;
    }
    void zero(uint64_t a,size_t n) { for(size_t i=0;i<n;++i)bytes[a+i]=0; }
    template<class T> void put(uint64_t a,const T &v) {
        const auto *src=reinterpret_cast<const uint8_t *>(&v);
        for(size_t i=0;i<sizeof(v);++i) bytes[a+i]=src[i];
    }
};
constexpr uint64_t base=0x100000000, engine=0x200000000, viewport=0x200010000;
constexpr uint64_t world=0x200020000, level=0x200030000, actor=0x200040000;
constexpr uint64_t cls=0x200050000, array=0x200060000, cluster=0x200070000;
constexpr uint64_t child=0x300000000, parent=0x300010000;
bool near(float x,float y) { return std::fabs(x-y)<0.001f; }
void component(Memory &m,uint64_t address,Vec t,Vec rotation={},Vec scale={1,1,1},uint64_t attached=0) {
    m.zero(address,0x240);
    m.put(address+0x108,attached);
    m.put(address+0x168,t);
    m.put(address+0x178,rotation);
    m.put(address+0x184,scale);
}
int main() {
    Memory m;
    m.put(base+0x178b1c98,engine);m.put(engine+0x9a0,viewport);
    m.put(viewport+0x70,world);m.put(world+0xf8,level);m.put(level+0xa8,world);
    m.put(base+0x178b44e0,world);
    assert(World(m,base)==world);
    assert(m.reads.size()==3 && m.reads[0]==base+0x178b44e0);
    m.put(base+0x178b44e0,uint64_t{0});m.reads.clear();
    assert(World(m,base)==world);
    assert(m.reads.size()==6 && m.reads[1]==base+0x178b1c98);
    m.put(base+0x178b44e0,actor); // readable but invalid World: use viewport.
    assert(World(m,base)==world);
    m.put(level+0xa8,engine);
    WorldTrace worldTrace{};assert(World(m,base,&worldTrace)==0);
    assert(worldTrace.level==level && worldTrace.owner==engine && worldTrace.engine==engine);
    m.put(level+0xa8,world);m.bytes.erase(viewport+0x70);assert(World(m,base)==0);
    std::cout<<"WORLD PASS: directory GWorld primary; validated engine/viewport fallback; ownership mismatch and failed read rejected\n";

    m=Memory{};m.zero(level,0x100);m.zero(array,32*8);
    m.put(array+8,actor);m.put(actor+0x10,level);m.put(actor+8,cls);
    // Deliberately put the array at 0x80, not the obsolete 0x98.
    m.put(level+0x80,Array{array,32,32});
    assert(ActorArrayAddress(m,level)==level+0x80);
    m.put(level+0x80,Array{array,33,32});assert(ActorArrayAddress(m,level)==0);
    m.put(level+0x80,Array{array,32,32});m.put(actor+0x10,world);
    assert(ActorArrayAddress(m,level)==0);
    ActorArrayTrace trace{};
    assert(ActorArrayAddress(m,level,&trace)==0);
    assert(trace.address==level+0x80 && trace.object==actor && trace.owner==world);
    m.put(actor+0x10,level);m.put(level+0x80,Array{});
    m.put(level+0xc8,cluster);m.put(cluster+0x28,Array{array,32,32});
    assert(ActorArrayAddress(m,level)==cluster+0x28);
    m.put(cluster+0x28,Array{array,20001,30000});assert(ActorArrayAddress(m,level)==0);
    m.put(cluster+0x28,Array{array,32,32});m.put(array+8,uint64_t{0});
    assert(ActorArrayAddress(m,level)==0);
    assert(ActorArrayAddress(m,0)==0);
    std::cout<<"ACTORS PASS: bounded discovery, null entries, ownership/count validation, validated cluster fallback\n";

    assert(Plain(0x00001234));assert(Plain(0x80001234));
    assert(!Plain(0x00011234));assert(!Plain(0x00801234));
    m=Memory{};component(m,child,{1,2,3});Transform out;
    assert(WorldTransform(m,child,out));assert(near(out.t.x,1)&&near(out.t.y,2)&&near(out.t.z,3));
    m.put(child+0x174,uint32_t{0x10000});assert(!WorldTransform(m,child,out));
    assert(out.t.x==0&&out.t.y==0&&out.t.z==0);
    std::cout<<"PLAINTEXT PASS: handler byte 2 checked, encrypted coordinates skipped, no decode callback\n";

    component(m,parent,{10,20,30},{0,90,0},{2,2,2});
    component(m,child,{1,0,0},{},{1,1,1},parent);
    assert(WorldTransform(m,child,out));
    assert(near(out.t.x,10)&&near(out.t.y,22)&&near(out.t.z,30));
    assert(near(out.s.x,2)&&near(out.q.z,0.70710678f));
    m.put(child+0x110,uint64_t{1});assert(!WorldTransform(m,child,out));
    m.put(child+0x110,uint64_t{0});m.put(parent+0x108,child);
    assert(!WorldTransform(m,child,out));
    component(m,parent,{10,20,30});m.put(child+0x168,std::numeric_limits<float>::infinity());
    assert(!WorldTransform(m,child,out));
    component(m,child,{1,2,3});m.bytes.erase(child+0x108);
    assert(!WorldTransform(m,child,out));
    assert(!WorldTransform(m,0,out));
    for(int i=0;i<17;++i)component(m,child+i*0x10000,{1,0,0},{},{1,1,1},i==16?0:child+(i+1)*0x10000);
    assert(!WorldTransform(m,child,out));
    std::cout<<"TRANSFORMS PASS: relative translation/rotation/scale composition; socket, cycle, depth, invalid input rejected\n";
}
