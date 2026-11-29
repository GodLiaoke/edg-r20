#pragma once

#include <cstdint>

// Current DeltaForce container taxonomy. Class, enum and field data come from
// the local DeltaForce_UEDump; public radar tables are used as a cross-check.
enum class DeltaForceContainerType : uint8_t {
    DeathBox = 0,
    DefaultBox,
    WeaponBox,
    ArmorBox,
    SundriesBox,
    StrongholdBox,
    GiftBox,
    Fridge,
    SingleWeaponBox,
    Cabinet,
    TrashCan,
    ShippingContainer,
    SafeBox,
    MixerTruck,
    PAKMachine,
    ItemHeap,
    DeltaShell,
    JailToilet,
    LotteryContainer,
    ReplacementContainer,
    FirecrackerLauncher,
    FootballGoalReward,
    AmmoBox,
    OtherContainer,
    Count
};

static_assert(static_cast<uint8_t>(DeltaForceContainerType::Count) < 64,
              "container type mask must fit in uint64_t");

constexpr uint64_t DeltaForceContainerTypeBit(DeltaForceContainerType type) {
    return 1ULL << static_cast<uint8_t>(type);
}

constexpr uint64_t kDeltaForceContainerAllTypesMask =
    (1ULL << static_cast<uint8_t>(DeltaForceContainerType::Count)) - 1ULL;

constexpr uint64_t DeltaForceContainerDrawMask(bool boxes, bool containers) {
    constexpr uint64_t death = DeltaForceContainerTypeBit(DeltaForceContainerType::DeathBox);
    return (boxes ? death : 0) | (containers ? kDeltaForceContainerAllTypesMask & ~death : 0);
}

// A dead-body actor can remain replicated after its visual box has already
// been removed. Both flags are terminal states for the HUD; never keep the old
// owner label alive just because the UObject still exists.
constexpr bool DeltaForceDeathBoxVisible(bool isEmpty, bool looted) {
    return !isEmpty && !looted;
}

static inline const char *DeltaForceContainerTypeName(
    DeltaForceContainerType type) {
    switch (type) {
        case DeltaForceContainerType::DeathBox: return "死亡盒";
        case DeltaForceContainerType::DefaultBox: return "物资箱";
        case DeltaForceContainerType::WeaponBox: return "武器箱";
        case DeltaForceContainerType::ArmorBox: return "护甲箱";
        case DeltaForceContainerType::SundriesBox: return "杂物箱";
        case DeltaForceContainerType::StrongholdBox: return "据点物资箱";
        case DeltaForceContainerType::GiftBox: return "赠礼箱";
        case DeltaForceContainerType::Fridge: return "冰箱";
        case DeltaForceContainerType::SingleWeaponBox: return "武器箱";
        case DeltaForceContainerType::Cabinet: return "柜子";
        case DeltaForceContainerType::TrashCan: return "垃圾桶";
        case DeltaForceContainerType::ShippingContainer: return "集装箱";
        case DeltaForceContainerType::SafeBox: return "保险箱";
        case DeltaForceContainerType::MixerTruck: return "搅拌货车";
        case DeltaForceContainerType::PAKMachine: return "PAK机";
        case DeltaForceContainerType::ItemHeap: return "物品堆";
        case DeltaForceContainerType::DeltaShell: return "Deltashell";
        case DeltaForceContainerType::JailToilet: return "监狱厕所";
        case DeltaForceContainerType::LotteryContainer: return "抽奖容器";
        case DeltaForceContainerType::ReplacementContainer: return "置换容器";
        case DeltaForceContainerType::FirecrackerLauncher: return "鞭炮发射器";
        case DeltaForceContainerType::FootballGoalReward: return "足球门奖励";
        case DeltaForceContainerType::AmmoBox: return "弹药箱";
        case DeltaForceContainerType::OtherContainer: return "其他容器";
        case DeltaForceContainerType::Count: break;
    }
    return "容器";
}
