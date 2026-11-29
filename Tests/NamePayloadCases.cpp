#include "DeltaForceEntities.h"
#include <cassert>
#include <cstring>
#include <iostream>
#include <map>
struct Memory {
    std::map<uint64_t,uint8_t> data;
    bool operator()(uint64_t address,void *out,size_t n) {
        for(size_t i=0;i<n;++i)if(!data.count(address+i))return false;
        for(size_t i=0;i<n;++i)static_cast<uint8_t*>(out)[i]=data[address+i];
        return true;
    }
    template<class T> void put(uint64_t address,const T &value) {
        for(size_t i=0;i<sizeof(T);++i)data[address+i]=reinterpret_cast<const uint8_t*>(&value)[i];
    }
};
struct Case {const char *hex,*expected;};
const Case captured[]={
    {"af9e8891","Pawn"},
    {"be9c8b908d","Actor"},
    {"b09d959a9c8b","Object"},
    {"af8d908f9a8d8b86ad9a8f93969c9e8b969091be9c8b908d","PropertyReplicationActor"},
    {"bdafa0bbb9b2bc979e8d9e9c8b9a8da0ac9e999ab7908a8c9aa0bc","BP_DFMCharacter_SafeHouse_C"},
    {"bdafa0bbb9b2bc979e8d9e9c8b9a8da0bc","BP_DFMCharacter_C"},
    {"acb0b3bc979e8d9e9c8b9a8dbd9e8c9a","SOLCharacterBase"},
    {"bbb9b2af939e869a8dbc979e8d9e9c8b9a8d","DFMPlayerCharacter"},
    {"b8afbc979e8d9e9c8b9a8dbd9e8c9a","GPCharacterBase"},
    {"bc979e8d9e9c8b9a8dbd9e8c9a","CharacterBase"},
    {"bcb7beadbebcabbaad","CHARACTER"},
};
int main() {
    Memory m;constexpr uint64_t entry=0x200000000,cls=0x300000000;
    std::map<uint64_t,std::string> names;
    for(size_t i=0;i<std::size(captured);++i) {
        const Case &c=captured[i];std::string raw;
        for(size_t n=0;n<std::strlen(c.hex);n+=2)raw+=static_cast<char>(std::stoul(std::string(c.hex+n,2),nullptr,16));
        m.put(entry,static_cast<uint16_t>(raw.size()<<6));
        for(size_t n=0;n<raw.size();++n)m.put(entry+2+n,raw[n]);
        const auto value=dfmreader::NameEntry(m,entry);
#ifdef BASELINE
        assert(value==raw && value!=c.expected);
#else
        assert(value==c.expected);
#endif
        names[cls+i*0x1000]=value;
        m.put(cls+i*0x1000+DFMOffsets::UStruct::SuperStruct,
            i+1==std::size(captured)?uint64_t{0}:cls+(i+1)*0x1000);
    }
    auto resolve=[&](uint64_t c){return names[c];};
#ifdef BASELINE
    assert(dfmreader::CharacterClass(m,cls,resolve)==dfmreader::ClassResult::Other);
    std::cout<<"BASELINE REPRODUCED: 11 captured FName payloads remain invalid text; GPCharacterBase chain classified Other\n";
#else
    assert(dfmreader::CharacterClass(m,cls,resolve)==dfmreader::ClassResult::Character);
    for(const std::string &s:{std::string("Actor"),std::string("骨骼"),std::string("\xCE\xB1")})
        assert(dfmreader::NormalizeNameBytes(s)==s);
    for(const std::string &s:{std::string("\xC0\x80"),std::string("\xFF"),std::string("\xED\xA0\x80"),std::string("A\x81")})
        assert(dfmreader::NormalizeNameBytes(s).empty());
    std::cout<<"NAME PAYLOAD PASS: all 11 captured names decoded; GPCharacterBase accepted; plain ASCII/UTF8 retained; malformed text rejected\n";
#endif
}
