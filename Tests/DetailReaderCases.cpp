#ifdef __APPLE__
#include <CoreFoundation/CoreFoundation.h>
#endif
#include "DeltaForceDetails.h"
#include "DeltaForceWeaponTable.h"
#include <cassert>
#include <iostream>
#include <map>
#include <limits>

struct Memory {
    std::map<uint64_t,uint8_t> bytes;
    std::vector<std::pair<uint64_t,size_t>> reads;
    bool operator()(uint64_t a,void *out,size_t size) {
        reads.push_back({a,size});
        for(size_t i=0;i<size;++i)if(!bytes.count(a+i))return false;
        for(size_t i=0;i<size;++i)static_cast<uint8_t*>(out)[i]=bytes[a+i];
        return true;
    }
    void zero(uint64_t a,size_t n) {for(size_t i=0;i<n;++i)bytes[a+i]=0;}
    template<class T> void put(uint64_t a,const T &v) {
        for(size_t i=0;i<sizeof(v);++i)bytes[a+i]=reinterpret_cast<const uint8_t*>(&v)[i];
    }
    void string(uint64_t a,uint64_t data,const std::u16string &s) {
        put(a,dfmreader::Array{data,static_cast<int>(s.size()+1),static_cast<int>(s.size()+1)});
        utf16z(data,s);
    }
    void utf16z(uint64_t data,const std::u16string &s) {
        for(size_t i=0;i<s.size();++i)put(data+i*2,s[i]);
        put(data+s.size()*2,uint16_t{0});
    }
} memory;

// Compile the actual UI-facing production functions from each source tree.
#define IS_VALID_UVA(a) ((a)>=0x100000000ULL && (a)<=0x3FFFFFFFFFULL)
template<class T> T Read(uint64_t a) {T value{};if(!memory(a,&value,sizeof(value)))return {};return value;}
template<class T> bool DSReadTargetValue(uint64_t a,T &value) {return memory(a,&value,sizeof(value));}
int DSTargetRead(uint64_t a,void *out,size_t size) {return memory(a,out,size)?0:1;}
struct TArrayView64 {uint64_t data=0;int32_t count=0,max=0;};
bool ReadTArrayView(uint64_t a,TArrayView64 &out,int limit) {
    return DSReadTargetValue(a,out) && IS_VALID_UVA(out.data) && out.count>0 &&
        out.count<=limit && (out.max<=0 || out.count<=out.max);
}
int ClampIntValue(int v,int lo,int hi) {return std::max(lo,std::min(hi,v));}
bool IsValidNameText(const std::string &s) {return !s.empty() && s.size()<=256;}
struct JuesheEspOffsets {
    static constexpr uint64_t PlayerState=DFMOffsets::APawn::PlayerState;
    static constexpr uint64_t PlayerName=DFMOffsets::APlayerState::PlayerNamePrivate;
    static constexpr uint64_t HeldWeaponRoot=DFMOffsets::AGPCharacterBase::CacheCurWeapon;
    static constexpr uint64_t HeldWeaponCode=DFMOffsets::AWeaponBase::WeaponID;
};
struct Stats {int names=0,armor=0,equipmentRows=0,armorRows=0,weapons=0;uint64_t lastWeaponID=0;} gDetailStats;
struct ImDrawList {};
struct EspBoxRect {float left=0,right=100,top=100,bottom=200;};
struct ImVec2 {float x,y;ImVec2(float a,float b):x(a),y(b){}};
using ImU32=uint32_t;
#define IM_COL32(r,g,b,a) (uint32_t{0})
float ESPGetPlayerTextScale(){return 1.f;}
float ScaleUI(float v){return v;}
ImU32 EspNameColor(bool){return 0;}
std::vector<std::string> labels;
void DrawOutlinedText(ImDrawList*,const char *label,ImVec2,ImU32,float,bool){labels.push_back(label);}
#include "actual-details.inc"

constexpr uint64_t actor=0x210000000,state=0x220000000,data=0x230000000;
constexpr uint64_t component=0x240000000,weapon=0x250000000,mesh=0x260000000;
constexpr uint64_t healthComponent=0x2a0000000,healthSet=0x2b0000000;

int main() {
    memory.put(actor+0x390,state);
    memory.string(state+0x470,data,u"abcdefghijklmnop樱");
#ifdef BASELINE
    assert(JuesheReadPlayerName(actor).empty());
#else
    assert(JuesheReadPlayerName(actor)=="abcdefghijklmnop樱");
#endif
    memory.put(state+0x470,dfmreader::Array{});
    memory.string(state+0x378,data,u"备用姓名😀");
#ifdef BASELINE
    assert(JuesheReadPlayerName(actor).empty());
#else
    assert(JuesheReadPlayerName(actor)=="备用姓名😀");
#endif
    memory.put(actor+0x24e0,component);
    memory.put(component+0x1d8,dfmreader::Array{});
    memory.put(component+0x1e8,dfmreader::Array{data,2,2});memory.zero(data,2*0x88);
    memory.put(data+8,uint64_t{11010006002});memory.put(data+0x80,int32_t{6});
    memory.put(data+0x18,42.0f);memory.put(data+0x1c,50.0f);
    // Unknown catalog variant: the replicated armor level is still authoritative.
    memory.put(data+0x88+8,uint64_t{11050004999});memory.put(data+0x88+0x80,int32_t{4});
    memory.put(data+0x88+0x20,67.0f);memory.put(data+0x88+0x24,80.0f);
    int h=0,v=0;const bool armor=JuesheReadHeadArmor(actor,h,v);
#ifdef BASELINE
    assert(!armor && h==0 && v==0);
#else
    assert(armor && h==6 && v==4);
    auto defense=JuesheReadDefense(actor);
    assert(defense.helmetDurabilityValid && defense.helmetDurability==42.0f &&
           defense.helmetMaxDurability==50.0f);
    assert(defense.vestDurabilityValid && defense.vestDurability==67.0f &&
           defense.vestMaxDurability==80.0f);

    memory.put(actor+DFMOffsets::AGPCharacterBase::HealthComp,healthComponent);
    memory.put(healthComponent+DFMOffsets::UGPHealthDataComponent::HealthSet,healthSet);
    const uint64_t value=DFMOffsets::FGPGameplayAttributeData::CurrentValue;
    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::HelmetArmorHealth+value,40.0f);
    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::MaxHelmetArmorHealth+value,50.0f);
    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::ArmorHealth+value,60.0f);
    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::MaxArmorHealth+value,80.0f);
    defense=JuesheReadDefense(actor);
    assert(defense.helmetDurabilityValid && defense.helmetDurability==40.0f);
    assert(defense.vestDurabilityValid && defense.vestDurability==60.0f);

    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::HelmetArmorHealth+value,0.0f);
    defense=JuesheReadDefense(actor);
    assert(defense.helmetDurabilityValid && defense.helmetDurability==0.0f);

    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::HelmetArmorHealth+value,
               std::numeric_limits<float>::quiet_NaN());
    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::ArmorHealth+value,-1.0f);
    defense=JuesheReadDefense(actor);
    assert(defense.helmetDurability==42.0f && defense.vestDurability==67.0f);

    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::HelmetArmorHealth+value,51.0f);
    memory.put(healthSet+DFMOffsets::UGPAttributeSetHealth::MaxHelmetArmorHealth+value,40.0f);
    defense=JuesheReadDefense(actor);
    assert(defense.helmetDurability==42.0f);
#endif
    memory.put(actor+0x1788,weapon);memory.put(weapon+0x838,uint64_t{18010000099});
#ifdef BASELINE
    assert(JuesheReadHeldWeaponName(actor).empty());
    memory.put(weapon+0x838,uint64_t{18100000009ULL});
    assert(JuesheReadHeldWeaponName(actor)=="武器[18100000009]");
#else
    assert(JuesheReadHeldWeaponName(actor)=="步枪");
    memory.put(actor+0x1788,weapon|0xabcd000000000000ULL);
    memory.put(weapon+0x838,uint64_t{0x4317aca81});
    assert(JuesheReadHeldWeaponName(actor)=="M4A1");
    memory.put(weapon+0x838,uint64_t{18100000009ULL});
    assert(JuesheReadHeldWeaponName(actor)=="黑鹰");
#endif
    ImDrawList draw;JuesheDrawInfo(&draw,{},false,2,"Name","威龙",false,true);
#ifdef BASELINE
    assert(labels.empty());
    std::cout<<"BASELINE REPRODUCED: captured weapon 18100000009 renders as raw ID; long/fallback names empty; armor-only array ignored; hero-only toggle draws nothing\n";
    return 0;
#else
    assert(labels.size()==1 && labels[0]=="威龙");
    std::cout<<"DETAILS PASS: live helmet/vest durability with strict validation and FArmorInfo fallback; captured weapon 18100000009=黑鹰; names and hero toggle\n";
#endif

    memory=Memory{};memory.put(actor+0x390,state|0xabcd000000000000ULL);
    memory.string(state+0x470,data,u"樱😀");
    assert(dfmdetails::PlayerName(memory,actor)=="樱😀");
    memory.bytes.erase(data+2);assert(dfmdetails::PlayerName(memory,actor).empty());
    memory.string(state+0x470,data,std::u16string{char16_t{0xD800}});
    assert(dfmdetails::PlayerName(memory,actor).empty());

    memory=Memory{};
    memory.string(actor+DFMOffsets::AInventoryPickupDeadBody::PlayerName,
                  data,u"in_异常前缀(阵亡玩家樱)_suffix");
    assert(dfmdetails::DeadBodyPlayerName(memory,actor)=="阵亡玩家樱");
    memory=Memory{};
    memory.string(actor+DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer,
                  data,u"in_异常前缀（缓冲区玩家）_suffix");
    assert(dfmdetails::DeadBodyPlayerName(memory,actor)=="缓冲区玩家");
    memory=Memory{};
    memory.put(actor+DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer,data);
    memory.utf16z(data,u"指针玩家😀");
    assert(dfmdetails::DeadBodyPlayerName(memory,actor)=="指针玩家😀");
    assert(dfmdetails::DeadBodyDisplayName("in[a](真实名称)")=="真实名称");
    assert(dfmdetails::DeadBodyDisplayName("无括号名称")=="无括号名称");
    memory=Memory{};
    memory.utf16z(actor+DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer,
                  u"盒主");
    assert(dfmdetails::DeadBodyPlayerName(memory,actor)=="盒主");
    memory=Memory{};
    memory.put(actor+DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer,data);
    memory.utf16z(data,std::u16string{char16_t{0xD800}});
    assert(dfmdetails::DeadBodyPlayerName(memory,actor).empty());
    memory=Memory{};
    memory.put(actor+DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer,data);
    for(int i=0;i<=64;++i)memory.put(data+i*2,uint16_t{'A'});
    assert(dfmdetails::DeadBodyPlayerName(memory,actor).empty());
    memory=Memory{};
    for(int i=0;i<16;++i)memory.put(
        actor+DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer+i,
        uint8_t{0x41});
    assert(dfmdetails::DeadBodyPlayerName(memory,actor).empty());
    memory.put(actor+0x26c0,uint64_t{2100654105});
    assert(dfmdetails::HeroID(memory,actor)==2100654105);

    using namespace dfmreader;
    memory=Memory{};memory.zero(component,0x240);
    memory.put(component+0x168,Vec{1,2,3});memory.put(component+0x184,Vec{1,1,1});
    memory.put(component+0x108,actor);memory.put(component+0x110,uint64_t{42});
    Transform native;native.t={100,200,300};memory.put(component+0x210,native);
    Transform out;bool usedNative=false;
    assert(!WorldTransform(memory,component,out));
    assert(dfmdetails::ComponentWorld(memory,component,out,&usedNative));
    assert(usedNative && out.t.x==100 && out.t.y==200 && out.t.z==300);
    Transform invalid;invalid.q={0,0,0,0};
    memory.put(component+0x210,invalid);
    assert(!dfmdetails::ComponentWorld(memory,component,out));
    std::cout<<"COMPONENT PASS: strict multi-layout death-box UTF-16 names; socket-bound container/mesh fallback; malformed transform rejected; reflected projection unchanged\n";

    const uint64_t asset=0x270000000,treeObj=0x280000000,treeData=0x290000000;
    memory=Memory{};memory.put(mesh+0x718,asset);memory.put(asset+0x60,treeObj);
    memory.put(treeObj+0x38,Array{treeData,3,3});
    memory.put(treeData,dfmdetails::Bone{1,0,-1,0});
    memory.put(treeData+16,dfmdetails::Bone{2,0,0,0});
    memory.put(treeData+32,dfmdetails::Bone{3,0,1,0});
    memory.put(mesh+0xa08,Array{data,3,3});
    Transform t;t.t={10,0,0};memory.put(data,t);t.t={0,0,20};memory.put(data+48,t);memory.put(data+96,t);
    dfmdetails::Pose pose;
    assert(dfmdetails::ReadPose(memory,mesh,pose));
    assert(pose.source==dfmdetails::PoseSource::LocalCache);
    assert(pose.bones[2].t.x==10 && pose.bones[2].t.z==40);
    memory.put(treeData+32,dfmdetails::Bone{3,0,2,0});
    assert(!dfmdetails::ReadPose(memory,mesh,pose));

    memory=Memory{};memory.put(mesh+0x750,data);
    for(int i=0;i<65;++i){t.t={0,0,float(i*2)};memory.put(data+i*48,t);}
    assert(dfmdetails::ReadPose(memory,mesh,pose));
    assert(pose.source==dfmdetails::PoseSource::Native750 && pose.bones.size()==65 && pose.tree.empty());
    // No read past the known fixed-joint span in a raw buffer.
    for(auto [address,size]:memory.reads)if(address>=data && address<data+65*48)assert(address+size<=data+65*48);
    memory.put(data+31*48,invalid);
    assert(!dfmdetails::ReadPose(memory,mesh,pose));
    memory=Memory{};memory.put(mesh+0xa18,Array{data,65,65});
    for(int i=0;i<65;++i){t.t={0,0,float(i*2)};memory.put(data+i*48,t);}
    assert(dfmdetails::ReadPose(memory,mesh,pose) && pose.source==dfmdetails::PoseSource::ComponentCache);
    std::cout<<"POSE PASS: local-to-component composition; raw 65-joint native fallback; missing optional tree; malformed/cyclic/truncated poses rejected\n";
}
