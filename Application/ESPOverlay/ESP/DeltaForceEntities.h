#pragma once
#include "DeltaForceRuntime.h"
#include <algorithm>
#include <cctype>
#include <string>
#include <unordered_set>
#include <vector>

namespace dfmreader {
inline bool ValidNameUTF8(const std::string &value) {
    for(size_t i=0;i<value.size();) {
        uint32_t c=static_cast<unsigned char>(value[i++]);
        if(c<0x80) {if(c<32 || c==127)return false;continue;}
        unsigned count=0;uint32_t minimum=0;
        if(c>=0xC2 && c<=0xDF){count=1;minimum=0x80;c&=31;}
        else if(c>=0xE0 && c<=0xEF){count=2;minimum=0x800;c&=15;}
        else if(c>=0xF0 && c<=0xF4){count=3;minimum=0x10000;c&=7;}
        else return false;
        if(i+count>value.size())return false;
        while(count--) {
            const unsigned char next=value[i++];
            if((next&0xC0)!=0x80)return false;
            c=(c<<6)|(next&63);
        }
        if(c<minimum || c>0x10FFFF || (c>=0xD800 && c<=0xDFFF))return false;
    }
    return !value.empty();
}
inline std::string NormalizeNameBytes(std::string value) {
    if(ValidNameUTF8(value))return value;
    // Captured R2 bytes AF 9E 88 91 -> Pawn, BE 9C 8B 90 8D -> Actor,
    // B8 AF BC ... -> GPCharacterBase: complemented narrow FName payloads.
    // Accept this representation only when every decoded byte forms a name.
    for(char &byte:value) {
        const unsigned char c=static_cast<unsigned char>(byte)^0xFF;
        const bool letter=(c>='A'&&c<='Z') || (c>='a'&&c<='z');
        if(!letter && !(c>='0'&&c<='9') && c!='_' && c!='/' && c!='.' && c!='-' && c!=':')return {};
        byte=static_cast<char>(c);
    }
    return value;
}
// FNameEntry strings are length-delimited. Reading a fixed 64-byte buffer can
// cross an unreadable boundary even though the complete name is readable.
template<class Read> std::string NameEntry(Read &read, uint64_t address) {
    uint16_t header=0;
    if (!read(address+DFMOffsets::FNamePoolEntry::Header,&header,sizeof(header))) return {};
    const size_t count=header>>6;
    if (!count || count>1023) return {};
    const uint64_t data=address+DFMOffsets::FNamePoolEntry::Header+sizeof(header);
    if (!(header&1)) {
        std::string value(count,'\0');
        if (!read(data,value.data(),count)) return {};
        return NormalizeNameBytes(std::move(value));
    }
    std::vector<uint16_t> units(count);
    if (!read(data,units.data(),count*sizeof(uint16_t))) return {};
    std::string value;
    for (size_t i=0;i<count;++i) {
        uint32_t c=units[i];
        if (c>=0xD800 && c<=0xDBFF) {
            if (++i==count || units[i]<0xDC00 || units[i]>0xDFFF) return {};
            c=0x10000+((c-0xD800)<<10)+(units[i]-0xDC00);
        } else if (c>=0xDC00 && c<=0xDFFF) return {};
        if (c<32 || c==127) return {};
        if (c<0x80) value+=static_cast<char>(c);
        else if (c<0x800) {
            value+=static_cast<char>(0xC0|(c>>6)); value+=static_cast<char>(0x80|(c&63));
        } else if (c<0x10000) {
            value+=static_cast<char>(0xE0|(c>>12)); value+=static_cast<char>(0x80|((c>>6)&63));
            value+=static_cast<char>(0x80|(c&63));
        } else {
            value+=static_cast<char>(0xF0|(c>>18)); value+=static_cast<char>(0x80|((c>>12)&63));
            value+=static_cast<char>(0x80|((c>>6)&63)); value+=static_cast<char>(0x80|(c&63));
        }
    }
    return value;
}
template<class Read> std::string Name(Read &read,uint64_t base,uint32_t id) {
    const uint32_t block=id>>DFMOffsets::FNamePool::BlocksBit;
    if (block>=8192) return {};
    const uint64_t offset=(id&((1u<<DFMOffsets::FNamePool::BlocksBit)-1u))*DFMOffsets::FNamePool::Stride;
    const uint64_t global=base+DFMOffsets::Global::FNamePool;
    auto resolve=[&](uint64_t pool) {
        uint64_t data=0;
        if (!Ptr(read,pool+DFMOffsets::FNamePool::BlocksOff+block*8,data)) return std::string{};
        return NameEntry(read,data+offset);
    };
    auto result=resolve(global);
    if (result.empty()) {
        uint64_t indirect=0;
        if (Ptr(read,global,indirect) && indirect!=global) result=resolve(indirect);
    }
    const auto slash=result.find_last_of('/');
    return slash==std::string::npos?result:result.substr(slash+1);
}

enum class ClassResult { Unknown, Other, Character };
template<class Read,class Resolve> ClassResult CharacterClass(Read &read,uint64_t cls,Resolve &resolve) {
    std::array<uint64_t,32> seen{};
    bool complete=true;
    for (size_t depth=0;depth<seen.size();++depth) {
        if (!Valid(cls)) return ClassResult::Unknown;
        if (std::find(seen.begin(),seen.begin()+depth,cls)!=seen.begin()+depth) return ClassResult::Unknown;
        seen[depth]=cls;
        std::string name=resolve(cls);
        if (name.empty()) complete=false;
        std::transform(name.begin(),name.end(),name.begin(),[](unsigned char c){return std::tolower(c);});
        if (name=="gpcharacterbase" || name=="dfmcharacter") return ClassResult::Character;
        uint64_t parent=0;
        if (!read(cls+DFMOffsets::UStruct::SuperStruct,&parent,sizeof(parent))) return ClassResult::Unknown;
        parent=Pointer(parent);
        if (!parent) return complete?ClassResult::Other:ClassResult::Unknown;
        cls=parent;
    }
    return ClassResult::Unknown;
}
template<class Read> bool OwnedComponent(Read &read,uint64_t actor,uint64_t offset,uint64_t &component) {
    uint64_t owner=0,cls=0;
    return Ptr(read,actor+offset,component) && Ptr(read,component+DFMOffsets::UObject::OuterPrivate,owner) &&
        owner==actor && Ptr(read,component+DFMOffsets::UObject::ClassPrivate,cls);
}
// This is only used for unresolved class chains. 0x47C is CrouchedEyeHeight,
// not a type discriminator: the old magic 40.0 test alone is insufficient.
template<class Read> bool CharacterStructure(Read &read,uint64_t actor) {
    uint64_t mesh=0,movement=0,capsule=0,root=0,health=0,team=0,set=0;
    if (!Valid(actor) || !OwnedComponent(read,actor,DFMOffsets::ACharacter::Mesh,mesh) ||
        !OwnedComponent(read,actor,DFMOffsets::ACharacter::CharacterMovement,movement) ||
        !OwnedComponent(read,actor,DFMOffsets::ACharacter::CapsuleComponent,capsule) ||
        !Ptr(read,actor+DFMOffsets::AActor::RootComponent,root) || root!=capsule ||
        mesh==movement || mesh==capsule || movement==capsule) return false;
    if (!OwnedComponent(read,actor,DFMOffsets::AGPCharacterBase::HealthComp,health) ||
        !OwnedComponent(read,actor,DFMOffsets::AGPCharacterBase::TeamComp,team) ||
        !Ptr(read,health+DFMOffsets::UGPHealthDataComponent::HealthSet,set)) return false;
    float eye=0,speed=0;
    return read(actor+DFMOffsets::ACharacter::CrouchedEyeHeight,&eye,sizeof(eye)) &&
        read(movement+DFMOffsets::UCharacterMovementComponent::MaxWalkSpeed,&speed,sizeof(speed)) &&
        std::isfinite(eye) && eye>=0 && eye<=200 && std::isfinite(speed) && speed>=0 && speed<=10000;
}

struct EntityTrace {
    unsigned arrays=0,clusters=0,levels=0,players=0,duplicates=0,invalid=0,readFailures=0;
    size_t raw=0;
    bool capped=false;
};
struct EntitySnapshot { std::vector<uint64_t> actors; EntityTrace trace; };
// Discovery is bounded and happens at most twice a second. Only addresses are
// cached; health, position, camera and skeleton continue to read the live target.
template<class Read,class Yield>
EntitySnapshot CollectActorsBatched(Read &read,uint64_t world,uint64_t persistent,
                                    Yield &yield,size_t batchSize=128) {
    EntitySnapshot out;
    constexpr size_t limit=50000;
    if(!batchSize)batchSize=128;
    size_t visited=0;
    auto pulse=[&]() {if(++visited%batchSize==0)yield(visited);};
    std::unordered_set<uint64_t> seen,arrays,levels;
    auto append=[&](uint64_t actor) {
        if (seen.insert(actor).second) out.actors.push_back(actor);
        else ++out.trace.duplicates;
    };
    auto collectArray=[&](uint64_t address,uint64_t level,bool cluster) {
        if (out.trace.raw>=limit) {out.trace.capped=true;return;}
        if (!ActorArrayValid(read,address,level)) return;
        Array a{};
        if (!read(address,&a,sizeof(a))) {++out.trace.readFailures;return;}
        a.data=Pointer(a.data);
        if (!Valid(a.data) || a.count<=0 || a.count>20000 || a.capacity<a.count || a.capacity>100000) return;
        if (!arrays.insert(a.data).second) return;
        const size_t n=std::min<size_t>(a.count,limit-out.trace.raw);
        if (n<static_cast<size_t>(a.count)) out.trace.capped=true;
        out.trace.raw+=n;
        std::vector<uint64_t> objects(n);
        if (!read(a.data,objects.data(),n*8)) {++out.trace.readFailures;return;}
        ++out.trace.arrays;if(cluster)++out.trace.clusters;
        for (auto actor:objects) {
            pulse();
            actor=Pointer(actor);
            uint64_t owner=0,cls=0;
            if (!Valid(actor) || !Ptr(read,actor+DFMOffsets::UObject::OuterPrivate,owner) || owner!=level ||
                !Ptr(read,actor+DFMOffsets::UObject::ClassPrivate,cls)) {++out.trace.invalid;continue;}
            append(actor);
        }
    };
    auto collectLevel=[&](uint64_t level) {
        if (out.trace.raw>=limit) {out.trace.capped=true;return;}
        uint64_t owner=0;
        if (!Valid(level) || !levels.insert(level).second ||
            !Ptr(read,level+DFMOffsets::ULevel::OwningWorld,owner) || owner!=world) return;
        ++out.trace.levels;
        for(uint64_t off=DFMOffsets::ULevel::NativeActorSearchBegin;
            off+sizeof(Array)<=DFMOffsets::ULevel::OwningWorld;off+=8) collectArray(level+off,level,false);
        uint64_t cluster=0;
        if(Ptr(read,level+DFMOffsets::ULevel::ActorCluster,cluster))
            collectArray(cluster+DFMOffsets::ULevelActorContainer::Actors,level,true);
    };
    collectLevel(persistent);
    Array view{};
    if (read(world+DFMOffsets::UWorld::Levels,&view,sizeof(view)) && Valid(Pointer(view.data)) &&
        view.count>0 && view.count<=1024 && view.capacity>=view.count && view.capacity<=4096) {
        std::vector<uint64_t> snapshot(view.count);
        if (read(Pointer(view.data),snapshot.data(),snapshot.size()*8)) {
            for(auto level:snapshot) collectLevel(Pointer(level));
        } else ++out.trace.readFailures;
    }
    uint64_t state=0;
    if(Ptr(read,world+DFMOffsets::UWorld::GameState,state) &&
        read(state+DFMOffsets::AGameStateBase::PlayerArray,&view,sizeof(view)) && Valid(Pointer(view.data)) &&
        view.count>0 && view.count<=1024 && view.capacity>=view.count && view.capacity<=4096) {
        std::vector<uint64_t> players(view.count);
        if(read(Pointer(view.data),players.data(),players.size()*8)) {
            for(auto ps:players) {
                pulse();
                if(out.actors.size()>=limit){out.trace.capped=true;break;}
                ps=Pointer(ps);
                uint64_t pawn=0,back=0,level=0,owner=0,cls=0;
                if(!Valid(ps) || !Ptr(read,ps+DFMOffsets::APlayerState::PawnPrivate,pawn) ||
                    !Ptr(read,pawn+DFMOffsets::APawn::PlayerState,back) || back!=ps ||
                    !Ptr(read,pawn+DFMOffsets::UObject::OuterPrivate,level) ||
                    !Ptr(read,level+DFMOffsets::ULevel::OwningWorld,owner) || owner!=world ||
                    !Ptr(read,pawn+DFMOffsets::UObject::ClassPrivate,cls)) continue;
                ++out.trace.players;append(pawn);
            }
        } else ++out.trace.readFailures;
    }
    yield(visited);
    return out;
}
template<class Read> EntitySnapshot CollectActors(Read &read,uint64_t world,uint64_t persistent) {
    auto noYield=[](size_t){};
    return CollectActorsBatched(read,world,persistent,noYield);
}
class EntityCache {
    uint64_t generation_=0,world_=0,level_=0;
    double next_=0,last_=0;
    EntitySnapshot snapshot_;
public:
    template<class Read> const EntitySnapshot &Get(Read &read,uint64_t generation,uint64_t world,uint64_t level,double now) {
        if(generation!=generation_ || world!=world_ || level!=level_ || !std::isfinite(now) || now<last_ || now>=next_) {
            snapshot_=CollectActors(read,world,level);
            generation_=generation;world_=world;level_=level;next_=now+0.5;
        }
        last_=now;
        return snapshot_;
    }
};
} // namespace dfmreader
