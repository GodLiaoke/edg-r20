#pragma once
#include "DeltaForceOffsets.h"
#include <array>
#include <cmath>
#include <cstdint>
#include <cstddef>
#include <cstring>

namespace dfmreader {
inline uint64_t Pointer(uint64_t p) { return p & 0x0000FFFFFFFFFFFFULL; }
inline bool Valid(uint64_t p) { return p >= 0x100000000ULL && p < 0x0001000000000000ULL && (p & 7) == 0; }
struct Array { uint64_t data = 0; int32_t count = 0, capacity = 0; };
struct Vec { float x=0, y=0, z=0; };
struct Quat { float x=0, y=0, z=0, w=1; };
struct Transform { Quat q; Vec t; Vec s{1,1,1}; uint8_t pad[8]{}; };
static_assert(sizeof(Transform)==DFMOffsets::FTransform::Size_C);
static_assert(sizeof(Array)==16);
inline bool Finite(Vec v) { return std::isfinite(v.x)&&std::isfinite(v.y)&&std::isfinite(v.z); }
inline bool Plain(uint32_t handler) { return ((handler >> (DFMOffsets::FEncHandler::bEncrypted*8)) & 255)==0; }
template<class Read> bool Ptr(Read &read, uint64_t address, uint64_t &out) {
    out=0; if (!read(address,&out,sizeof(out))) return false; out=Pointer(out); return Valid(out);
}
struct WorldTrace {
    uint64_t global=0,engine=0,viewport=0,world=0,level=0,owner=0;
};
template<class Read> bool WorldValid(Read &read, uint64_t world, WorldTrace *trace=nullptr) {
    uint64_t level=0,owner=0;
    const bool valid = Valid(world) && Ptr(read,world+DFMOffsets::UWorld::PersistentLevel,level) &&
        Ptr(read,level+DFMOffsets::ULevel::OwningWorld,owner) && owner==world;
    if(trace){trace->world=world;trace->level=level;trace->owner=owner;}
    return valid;
}
template<class Read> uint64_t World(Read &read, uint64_t base, WorldTrace *trace=nullptr) {
    uint64_t engine=0,viewport=0,world=0;
    if(trace)*trace={};
    if (DFMOffsets::Global::GWorld != 0) {
        const bool loaded=Ptr(read,base+DFMOffsets::Global::GWorld,world);
        if(trace)trace->global=world;
        if (loaded && WorldValid(read,world,trace)) return world;
    }
    const bool valid = Ptr(read,base+DFMOffsets::Global::GEngine,engine) &&
        Ptr(read,engine+DFMOffsets::UEngine::GameViewport,viewport) &&
        Ptr(read,viewport+DFMOffsets::UGameViewportClient::World,world) &&
        WorldValid(read,world,trace);
    if(trace){trace->engine=engine;trace->viewport=viewport;}
    return valid?world:0;
}
// Native ULevel::Actors is absent from reflection. Verify candidate headers
// and a bounded object sample; an empty or unreadable sample is inconclusive.
struct ActorArrayTrace {
    uint64_t address=0,object=0,owner=0,cls=0;
    Array array{};
    unsigned headers=0;
    const char *reason="no-candidate";
};
template<class Read> bool ActorArrayValid(Read &read, uint64_t address, uint64_t level, ActorArrayTrace *trace=nullptr) {
    Array a{};
    if(trace)++trace->headers;
    if (!read(address, &a, sizeof(a))) return false;
    a.data = Pointer(a.data);
    if (!Valid(a.data) || a.count <= 0 || a.count > 20000 ||
        a.capacity < a.count || a.capacity > 100000) return false;
    if(trace){trace->address=address;trace->array=a;trace->reason="sample-read";}
    std::array<uint64_t,32> objects{};
    const size_t n = static_cast<size_t>(a.count) < objects.size()
        ? static_cast<size_t>(a.count) : objects.size();
    if (!read(a.data, objects.data(), n * sizeof(uint64_t))) return false;
    unsigned matched = 0;
    for (size_t i = 0; i < n; ++i) {
        if (!objects[i]) continue;
        const uint64_t obj = Pointer(objects[i]);
        uint64_t owner = 0, cls = 0;
        if (!Valid(obj) || !Ptr(read, obj + DFMOffsets::UObject::OuterPrivate, owner) ||
            owner != level || !Ptr(read, obj + DFMOffsets::UObject::ClassPrivate, cls)) {
            if(trace){trace->object=obj;trace->owner=owner;trace->cls=cls;trace->reason="object-validation";}
            return false;
        }
        ++matched;
    }
    if(trace)trace->reason=matched?"valid":"empty-sample";
    return matched != 0;
}
template<class Read> uint64_t ActorArrayAddress(Read &read, uint64_t level, ActorArrayTrace *trace=nullptr) {
    if(trace)*trace={};
    if (!Valid(level)) return 0;
    for (uint64_t off = DFMOffsets::ULevel::NativeActorSearchBegin;
         off + sizeof(Array) <= DFMOffsets::ULevel::OwningWorld; off += sizeof(uint64_t)) {
        if (ActorArrayValid(read, level + off, level, trace)) return level + off;
    }
    uint64_t cluster = 0;
    if (!Ptr(read, level + DFMOffsets::ULevel::ActorCluster, cluster)) return 0;
    const uint64_t address = cluster + DFMOffsets::ULevelActorContainer::Actors;
    return ActorArrayValid(read, address, level, trace) ? address : 0;
}
inline Quat Multiply(Quat a,Quat b){return {
 a.w*b.x+a.x*b.w+a.y*b.z-a.z*b.y,
 a.w*b.y-a.x*b.z+a.y*b.w+a.z*b.x,
 a.w*b.z+a.x*b.y-a.y*b.x+a.z*b.w,
 a.w*b.w-a.x*b.x-a.y*b.y-a.z*b.z};}
inline Vec Rotate(Quat q,Vec v){
 const Vec t{2*(q.y*v.z-q.z*v.y),2*(q.z*v.x-q.x*v.z),2*(q.x*v.y-q.y*v.x)};
 return {v.x+q.w*t.x+q.y*t.z-q.z*t.y,v.y+q.w*t.y+q.z*t.x-q.x*t.z,v.z+q.w*t.z+q.x*t.y-q.y*t.x};
}
// Reflected local transforms compose through attachment parents. Socket-bound
// components are rejected because this dump does not describe socket poses.
// Assumption: attached components use relative location/rotation/scale. The dump
// gives no usable bAbsolute* bit masks; absolute attachment semantics require
// device validation and are not inferred from the obsolete native offset.
template<class Read> bool WorldTransform(Read &read,uint64_t component,Transform &out) {
    out = {};
    std::array<uint64_t,16> seen{};std::array<Transform,16> chain{};size_t count=0;
    while(Valid(component)&&count<chain.size()){
        for(size_t i=0;i<count;++i)if(seen[i]==component)return false;
        seen[count]=component;
        struct Local { Vec t;uint32_t handler;Vec rotation;Vec scale; } local{};
        static_assert(sizeof(Local)==40);
        static_assert(offsetof(Local, rotation) == DFMOffsets::USceneComponent::RelativeRotation_C - DFMOffsets::USceneComponent::RelativeLocation_C);
        static_assert(offsetof(Local, scale) == DFMOffsets::USceneComponent::RelativeScale3D_C - DFMOffsets::USceneComponent::RelativeLocation_C);
        if(!read(component+DFMOffsets::USceneComponent::RelativeLocation,&local,sizeof(local)) ||
            !Plain(local.handler)||!Finite(local.t)||!Finite(local.rotation)||!Finite(local.scale))return false;
        if(std::fabs(local.t.x)>1.e8f||std::fabs(local.t.y)>1.e8f||std::fabs(local.t.z)>1.e8f)return false;
        constexpr float radians=0.008726646259971648f;
        const float sp=std::sin(local.rotation.x*radians),cp=std::cos(local.rotation.x*radians);
        const float sy=std::sin(local.rotation.y*radians),cy=std::cos(local.rotation.y*radians);
        const float sr=std::sin(local.rotation.z*radians),cr=std::cos(local.rotation.z*radians);
        chain[count++]={{cr*sp*sy-sr*cp*cy,-cr*sp*cy-sr*cp*sy,cr*cp*sy-sr*sp*cy,cr*cp*cy+sr*sp*sy},local.t,local.scale,{}};
        uint64_t parent=0;if(!read(component+DFMOffsets::USceneComponent::AttachParent,&parent,sizeof(parent)))return false;
        parent=Pointer(parent);if(!parent){component=0;break;}
        uint64_t socket=0;if(!read(component+DFMOffsets::USceneComponent::AttachSocketName,&socket,sizeof(socket))||socket)return false;
        if(!Valid(parent))return false;component=parent;
    }
    if(component||!count)return false;
    Transform result=chain[--count];
    while(count){const Transform child=chain[--count];const Vec scaled{child.t.x*result.s.x,child.t.y*result.s.y,child.t.z*result.s.z};
        const Vec rotated=Rotate(result.q,scaled);result.t={result.t.x+rotated.x,result.t.y+rotated.y,result.t.z+rotated.z};
        result.q=Multiply(result.q,child.q);result.s={result.s.x*child.s.x,result.s.y*child.s.y,result.s.z*child.s.z};}
    if (!Finite(result.t) || !Finite(result.s) || !Finite({result.q.x,result.q.y,result.q.z}) || !std::isfinite(result.q.w)) return false;
    out=result;return true;
}
} // namespace dfmreader
