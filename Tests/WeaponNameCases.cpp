#include <cstdint>
#include <cstring>
#include <iostream>
#include <string>

#include "DeltaForceWeaponTable.h"
#include "actual-weapon.inc"

struct ExpectedWeaponName {
    uint64_t id;
    const char *name;
};

static constexpr ExpectedWeaponName kObservedLogCases[] = {
    {18010000001ULL, "M4A1"},
    {18010000008ULL, "QBZ95-1"},
    {18010000015ULL, "AUG"},
    {18010000016ULL, "M7"},
    {18010000017ULL, "SG552"},
    {18010000021ULL, "SCAR-H"},
    {18010000023ULL, "G3"},
    {18010000031ULL, "CAR-15"},
    {18010000038ULL, "腾龙"},
    {18010000040ULL, "K437"},
    {18020000004ULL, "UZI"},
    {18020000010ULL, "MP7"},
    {18040000001ULL, "PKM"},
    {18050000005ULL, "M14"},
    {18060000007ULL, "SV-98"},
    {18060000009ULL, "M700"},
    {18070000005ULL, "G18"},
    {18100000002ULL, "战术匕首"},
    {18100000009ULL, "黑鹰"},
    {18110000000ULL, "空手"},
    {18130000001ULL, "电击箭"},
    {21020300032ULL, "寻猎蜘蛛"},
    {21020300034ULL, "哨兵母巢"},
};

int main() {
    bool pass = true;

    for (std::size_t i = 0; i < kDeltaForceWeaponNameCount; ++i) {
        const auto &entry = kDeltaForceWeaponNames[i];
        if (i > 0 && kDeltaForceWeaponNames[i - 1].id >= entry.id) {
            std::cerr << "TABLE ORDER FAIL: " << entry.id << "\n";
            pass = false;
        }
        const char *actual = JuesheWeaponNameFromCode(entry.id);
        if (!actual || !actual[0] || std::strcmp(actual, entry.name) != 0) {
            std::cerr << "TABLE LOOKUP FAIL: " << entry.id << "\n";
            pass = false;
            continue;
        }
        const std::string label(actual);
        if (label.find("武器[") != std::string::npos ||
            label.find("未知") != std::string::npos) {
            std::cerr << "RAW LABEL FAIL: " << entry.id << '=' << label << "\n";
            pass = false;
        }
    }

    for (const auto &expected : kObservedLogCases) {
        const char *actual = JuesheWeaponNameFromCode(expected.id);
        if (!actual || std::strcmp(actual, expected.name) != 0) {
            std::cerr << "LOG CASE FAIL: " << expected.id << '='
                      << (actual ? actual : "") << " expected="
                      << expected.name << "\n";
            pass = false;
        }
    }

    if (JuesheWeaponNameFromCode(99999999999ULL) != nullptr) {
        std::cerr << "UNKNOWN LOOKUP FAIL\n";
        pass = false;
    }
    if (std::strcmp(DeltaForceWeaponCategoryName(18010000999ULL), "步枪") != 0 ||
        std::strcmp(DeltaForceWeaponCategoryName(21020300999ULL), "战术装备") != 0) {
        std::cerr << "CATEGORY FALLBACK FAIL\n";
        pass = false;
    }

    std::cout << (pass ? "WEAPON TABLE PASS" : "WEAPON TABLE FAIL")
              << ": entries=" << kDeltaForceWeaponNameCount
              << " observed_log_ids="
              << (sizeof(kObservedLogCases) / sizeof(kObservedLogCases[0]))
              << " raw_id_labels=0\n";
    return pass ? 0 : 1;
}
