#pragma once

#include <cstddef>
#include <cstdint>

struct DeltaForceWeaponNameEntry {
    uint64_t id;
    const char *name;
};

// Player-facing names merged from the current radar catalog, the complete
// local weapon catalog and observed live IDs.  Keep this table sorted by ID;
// LookupDeltaForceWeaponName uses binary search on the render hot path.
inline constexpr DeltaForceWeaponNameEntry kDeltaForceWeaponNames[] = {
    {18010000001ULL, "M4A1"},
    {18010000006ULL, "AKM"},
    {18010000008ULL, "QBZ95-1"},
    {18010000010ULL, "AKS-74U"},
    {18010000011ULL, "QBZ-17"},
    {18010000012ULL, "ASh-12"},
    {18010000013ULL, "K416"},
    {18010000014ULL, "M16A4"},
    {18010000015ULL, "AUG"},
    {18010000016ULL, "M7"},
    {18010000017ULL, "SG552"},
    {18010000018ULL, "AK-12"},
    {18010000020ULL, "橙色AK"},
    {18010000021ULL, "SCAR-H"},
    {18010000022ULL, "CZ805"},
    {18010000023ULL, "G3"},
    {18010000024ULL, "PTR-32"},
    {18010000025ULL, "K33"},
    {18010000031ULL, "CAR-15"},
    {18010000033ULL, "M4A1-DF"},
    {18010000037ULL, "AS Val"},
    {18010000038ULL, "腾龙"},
    {18010000040ULL, "K437"},
    {18010000042ULL, "KC17"},
    {18010000043ULL, "MK47"},
    {18010000044ULL, "MCX LT"},
    {18010000045ULL, "AR57"},
    {18010000049ULL, "RM277"},

    {18020000001ULL, "MP5"},
    {18020000002ULL, "P90"},
    {18020000003ULL, "Vector"},
    {18020000004ULL, "UZI"},
    {18020000005ULL, "野牛"},
    {18020000006ULL, "SMG-45"},
    {18020000007ULL, "Micro-Uzi"},
    {18020000008ULL, "SR-3M"},
    {18020000009ULL, "勇士"},
    {18020000010ULL, "MP7"},
    {18020000011ULL, "QCQ171"},
    {18020000012ULL, "MK4"},

    {18030000001ULL, "M1014"},
    {18030000002ULL, "S12K"},
    {18030000003ULL, "S12K"},
    {18030000004ULL, "M870"},
    {18030000005ULL, "725双管"},
    {18030000006ULL, "FS-12"},

    {18040000001ULL, "PKM"},
    {18040000002ULL, "M249"},
    {18040000003ULL, "M250"},
    {18040000004ULL, "QJB201"},
    {18040000007ULL, "M135转轮机枪"},
    {18040000008ULL, "M135转轮机枪"},
    {18040000009ULL, "AI战车机枪"},
    {18040000010ULL, "RAID机枪01"},
    {18040000011ULL, "RAID机枪02"},
    {18040000012ULL, "RAID机枪03"},
    {18040000013ULL, "RAID机枪03"},

    {18050000001ULL, "SKS"},
    {18050000002ULL, "Mini-14"},
    {18050000003ULL, "VSS"},
    {18050000004ULL, "SVD"},
    {18050000005ULL, "M14"},
    {18050000006ULL, "SKS"},
    {18050000007ULL, "SR-25"},
    {18050000008ULL, "SR9"},
    {18050000031ULL, "PSG-1"},
    {18050000032ULL, "Marlin杠杆步枪"},
    {18050000033ULL, "SVCH"},

    {18060000001ULL, "CS/LR5"},
    {18060000007ULL, "SV-98"},
    {18060000008ULL, "R93"},
    {18060000009ULL, "M700"},
    {18060000011ULL, "AWM"},
    {18060000030ULL, "电磁爆炸"},
    {18060000031ULL, "CS/LR5（BOSS武器）"},
    {18060000032ULL, "M700"},
    {18060000033ULL, "M82"},

    {18070000002ULL, "QSZ92G"},
    {18070000003ULL, ".357左轮"},
    {18070000004ULL, "沙漠之鹰"},
    {18070000005ULL, "G18"},
    {18070000006ULL, "93R"},
    {18070000007ULL, "CF98-A"},
    {18070000008ULL, "M1911"},
    {18070000009ULL, "FN57"},
    {18070000010ULL, "G17"},
    {18070000030ULL, "激素枪"},
    {18070000031ULL, "弹药包"},
    {18070000032ULL, "医疗包"},
    {18070000033ULL, "M1911"},
    {18070000034ULL, ".357左轮"},
    {18070000887ULL, "G18C"},
    {18070000888ULL, "G18C"},

    {18080000001ULL, "RPG-7"},
    {18080000002ULL, "PVE-RPG-7"},
    {18080000003ULL, "AT-4发射器"},
    {18080000004ULL, "烟雾发射器"},
    {18080000005ULL, "毒刺发射器"},
    {18080000006ULL, "AT4"},
    {18080000007ULL, "RPG-7"},
    {18080000008ULL, "镭射指示器"},
    {18080000009ULL, "巡飞弹发射器"},
    {18080000010ULL, "三联装手炮"},
    {18080000011ULL, "虎蹲炮"},
    {18080000012ULL, "反人员榴弹"},
    {18080000013ULL, "EMP榴弹"},
    {18080000014ULL, "标枪发射器"},
    {18080000015ULL, "AI战车导弹"},
    {18080000016ULL, "AT-4发射器"},
    {18080000017ULL, "多功能钩爪枪"},
    {18080000018ULL, "喷火器"},
    {18080000019ULL, "高爆榴弹发射器"},
    {18080000020ULL, "烟雾榴弹发射器"},
    {18080000021ULL, "线控导弹发射器"},

    {18100000001ULL, "喷枪"},
    {18100000002ULL, "战术匕首"},
    {18100000003ULL, "多功能维修工具"},
    {18100000004ULL, "除颤仪"},
    {18100000006ULL, "维修锤"},
    {18100000008ULL, "赤枭"},
    {18100000009ULL, "黑鹰"},
    {18100000010ULL, "怜悯"},
    {18100000012ULL, "影锋"},
    {18100000013ULL, "战术匕首"},
    {18100000014ULL, "黑海"},
    {18100000015ULL, "北极星"},
    {18100000018ULL, "拳头"},
    {18110000000ULL, "空手"},
    {18110000001ULL, "特勤处空手"},

    {18120000001ULL, "7.62mm轻机枪"},
    {18120000002ULL, "火箭弹"},
    {18120000003ULL, "40mm机炮"},
    {18120000004ULL, "25mm机炮"},
    {18120000005ULL, "30mm机炮"},
    {18120000006ULL, "空对地导弹"},
    {18120000007ULL, "防空导弹"},
    {18120000008ULL, "120mm炮"},
    {18120000009ULL, "轻机枪"},
    {18120000010ULL, "榴弹发射器"},
    {18120000011ULL, "弹幕火箭"},
    {18120000012ULL, "霰弹发射器"},
    {18120000013ULL, "迫击炮"},
    {18120000014ULL, "火箭武器舱"},
    {18120000015ULL, "30mm机炮"},
    {18120000058ULL, "105mm多用途弹"},
    {18120000059ULL, "105mm炮射导弹"},
    {18120000060ULL, "同轴轻机枪"},
    {18120000061ULL, "同轴重机枪"},
    {18120000062ULL, "复合武器站-并列机枪"},
    {18120000063ULL, "复合武器站-榴弹发射器"},

    {18130000001ULL, "电击箭"},
    {18130000002ULL, "侦察箭"},
    {18140000001ULL, "喷枪"},
    {18150000001ULL, "复合弓"},

    {21010000001ULL, "破片手雷"},
    {21010000005ULL, "速凝掩体"},
    {21010000006ULL, "复合型燃烧弹"},
    {21010000012ULL, "磁吸炸弹"},
    {21010000017ULL, "流萤集群系统"},
    {21010000018ULL, "致盲毒雾"},
    {21010000024ULL, "旋刃飞行器"},
    {21020300001ULL, "运动探测器"},
    {21020300002ULL, "探测器"},
    {21020300006ULL, "声波陷阱"},
    {21020300008ULL, "C4炸弹"},
    {21020300010ULL, "重生信标"},
    {21020300013ULL, "ADS近防系统"},
    {21020300017ULL, "反坦克地雷"},
    {21020300018ULL, "阔剑地雷"},
    {21020300032ULL, "寻猎蜘蛛"},
    {21020300034ULL, "哨兵母巢"},
};

inline constexpr std::size_t kDeltaForceWeaponNameCount =
    sizeof(kDeltaForceWeaponNames) / sizeof(kDeltaForceWeaponNames[0]);

inline const char *LookupDeltaForceWeaponName(uint64_t id) {
    std::size_t first = 0;
    std::size_t last = kDeltaForceWeaponNameCount;
    while (first < last) {
        const std::size_t middle = first + (last - first) / 2;
        const uint64_t candidate = kDeltaForceWeaponNames[middle].id;
        if (candidate < id) {
            first = middle + 1;
        } else {
            last = middle;
        }
    }
    return first < kDeltaForceWeaponNameCount &&
                   kDeltaForceWeaponNames[first].id == id
        ? kDeltaForceWeaponNames[first].name
        : nullptr;
}

inline const char *DeltaForceWeaponCategoryName(uint64_t id) {
    if (id >= 18010000000ULL && id < 18020000000ULL) return "步枪";
    if (id >= 18020000000ULL && id < 18030000000ULL) return "冲锋枪";
    if (id >= 18030000000ULL && id < 18040000000ULL) return "霰弹枪";
    if (id >= 18040000000ULL && id < 18050000000ULL) return "机枪";
    if (id >= 18050000000ULL && id < 18060000000ULL) return "射手步枪";
    if (id >= 18060000000ULL && id < 18070000000ULL) return "狙击枪";
    if (id >= 18070000000ULL && id < 18080000000ULL) return "手枪";
    if (id >= 18080000000ULL && id < 18090000000ULL) return "发射器";
    if (id >= 18100000000ULL && id < 18120000000ULL) return "近战";
    if (id >= 18120000000ULL && id < 18130000000ULL) return "载具武器";
    if (id >= 18130000000ULL && id < 18160000000ULL) return "特殊武器";
    if (id >= 21010000000ULL && id < 21020000000ULL) return "投掷物";
    if (id >= 21020000000ULL && id < 21030000000ULL) return "战术装备";
    return nullptr;
}
