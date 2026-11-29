#include "DeltaForceDetails.h"
#include <map>
#include <iostream>
#include <cstring>
struct Memory {
    std::map<uint64_t, uint64_t> words;
    bool operator()(uint64_t address, void *out, size_t size) {
        auto i = words.find(address);
        if (i == words.end() || size != 8) return false;
        std::memcpy(out, &i->second, size); return true;
    }
};
int main() {
    constexpr uint64_t actor=0x210000000, state=0x220000000, fashion=0x230000000;
    Memory m; int failed=0;
    auto check=[&](const char *name, uint64_t expected) {
        uint64_t actual=dfmdetails::HeroID(m,actor);
        std::cout << (actual==expected?"PASS ":"FAIL ") << name << " expected=" << expected << " actual=" << actual << '\n';
        failed += actual!=expected;
    };
    m.words[actor+0x390]=state;
    m.words[state+0x9f0]=1;
    m.words[actor+0x26c0]=2100654105;
    check("invalid nonzero state must use fallback",2100654105);
    m.words[actor+0x26a8]=fashion|0xabcd000000000000ULL;
    m.words[fashion+0x508]=2100654127;
    check("current fashion takes priority over default",2100654127);
    m.words[state+0x9f0]=2100654126;
    check("replicated state takes priority",2100654126);
    m.words.erase(state+0x9f0);
    check("unreadable state still uses current fashion",2100654127);
    m.words[fashion+0x508]=0xffffffffffffffffULL;
    check("invalid fashion uses default",2100654105);
    m.words[actor+0x26c0]=2100654998;
    check("unknown future operator remains observable",2100654998);
#ifdef HERO_BASELINE
    m.words[state+0x9f0]=88000000030ULL;
    m.words[fashion+0x508]=0;
    m.words[actor+0x26c0]=0;
    check("baseline rejects current 64-bit hero id",0);
    std::cout << "HERO BASELINE " << (failed?"FAIL":"REPRODUCED")
              << ": current ids collapse to zero; failures=" << failed << '\n';
    return failed?1:0;
#else
    m.words[state+0x9f0]=88000000030ULL;
    check("current 64-bit replicated state wins",88000000030ULL);
    m.words[state+0x9f0]=88000000041ULL;
    check("latest current operator remains valid",88000000041ULL);
    m.words.erase(state+0x9f0);
    m.words[fashion+0x508]=88000000029ULL;
    check("current fashion id is accepted",88000000029ULL);
    m.words[fashion+0x508]=0;
    m.words[actor+0x26c0]=88000000025ULL;
    check("current default id is accepted",88000000025ULL);
    const struct { uint32_t legacyNumber; const char *name; } names[] = {
        {5,  "\xE5\xA8\x81\xE9\xBE\x99"},
        {6,  "\xE9\xAA\x87\xE7\x88\xAA"},
        {7,  "\xE8\x9C\x82\xE5\x8C\xBB"},
        {8,  "\xE9\x9C\xB2\xE5\xA8\x9C"},
        {9,  "\xE7\x89\xA7\xE7\xBE\x8A\xE4\xBA\xBA"},
        {10, "\xE7\xBA\xA2\xE7\x8B\xBC"},
        {15, "\xE4\xB9\x8C\xE9\xB2\x81\xE9\xB2\x81"},
        {16, "\xE8\x9B\x8A"},
        {17, "\xE6\xB7\xB1\xE8\x93\x9D"},
        {18, "\xE6\x97\xA0\xE5\x90\x8D"},
        {19, "\xE7\x96\xBE\xE9\xA3\x8E"},
        {20, "\xE8\xBF\x85\xE7\x8C\x9B"},
        {21, "\xE6\xAF\x94\xE7\x89\xB9"},
        {22, "\xE5\x9B\x9E\xE5\x93\x8D"},
        {23, "\xE6\xB6\xB2\xE6\xB0\xAE"},
        {24, "\xE8\x9D\xB6"},
        {25, "\xE9\x93\xB6\xE7\xBF\xBC"},
        {27, "\xE6\x97\x85\xE4\xBA\xBA"},
    };
    for (const auto &entry : names) {
        for (uint64_t id : {2100654100ULL + entry.legacyNumber,
                            88000000020ULL + entry.legacyNumber}) {
            const std::string actual=dfmdetails::HeroDisplayName(id);
            const bool pass=actual==entry.name;
            std::cout << (pass?"PASS ":"FAIL ") << "official name id=" << id
                      << " expected=" << entry.name << " actual=" << actual << '\n';
            failed += !pass;
        }
    }
    const std::string live41=dfmdetails::HeroDisplayName(88000000041ULL);
    const bool live41Pass=live41=="\xE6\xAF\x94\xE7\x89\xB9";
    std::cout << (live41Pass?"PASS ":"FAIL ")
              << "captured current id 88000000041 is 比特 actual=" << live41 << '\n';
    failed += !live41Pass;
    for (uint64_t id : {88000000022ULL, 88000000046ULL, 88000000999ULL}) {
        const std::string unknown=dfmdetails::HeroDisplayName(id);
        const bool pass=unknown.empty();
        std::cout << (pass?"PASS ":"FAIL ")
                  << "unverified id is never rendered as a name id=" << id
                  << " actual=" << unknown << '\n';
        failed += !pass;
    }
    const bool invalidNamePass=dfmdetails::HeroDisplayName(0).empty();
    std::cout << (invalidNamePass?"PASS ":"FAIL ")
              << "invalid id has no misleading label" << '\n';
    failed += !invalidNamePass;
#endif
    m.words[actor+0x26c0]=1;
    check("invalid identifiers are rejected",0);
    std::cout << "HERO FALLBACK " << (failed?"FAIL":"PASS") << ": failures=" << failed << '\n';
    return failed?1:0;
}
