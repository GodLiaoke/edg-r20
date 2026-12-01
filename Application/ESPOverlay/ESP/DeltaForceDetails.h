#pragma once
#include "DeltaForceEntities.h"
#include "DeltaForceItemTable.h"
#include <string>
#include <vector>

namespace dfmdetails {
using namespace dfmreader;

template<class Read> bool ArrayAt(Read &read, uint64_t address, Array &out, int limit) {
    out = {};
    if (!read(address, &out, sizeof(out))) return false;
    out.data = Pointer(out.data);
    return Valid(out.data) && out.count > 0 && out.count <= limit &&
        out.capacity >= out.count && out.capacity <= 65536;
}

inline void AppendUTF8(std::string &out, uint32_t c) {
    if (c < 0x80) out += static_cast<char>(c);
    else if (c < 0x800) {
        out += static_cast<char>(0xC0 | (c >> 6)); out += static_cast<char>(0x80 | (c & 63));
    } else if (c < 0x10000) {
        out += static_cast<char>(0xE0 | (c >> 12)); out += static_cast<char>(0x80 | ((c >> 6) & 63));
        out += static_cast<char>(0x80 | (c & 63));
    } else {
        out += static_cast<char>(0xF0 | (c >> 18)); out += static_cast<char>(0x80 | ((c >> 12) & 63));
        out += static_cast<char>(0x80 | ((c >> 6) & 63)); out += static_cast<char>(0x80 | (c & 63));
    }
}

template<class Read> std::string FString(Read &read, uint64_t address, int limit = 64) {
    Array a{};
    if (limit <= 0 || limit > 128 || !ArrayAt(read, address, a, limit + 1)) return {};
    std::vector<uint16_t> units(a.count);
    if (!read(a.data, units.data(), units.size() * sizeof(uint16_t))) return {};
    // FString's Num includes its terminator. Never turn an unreadable byte into NUL.
    if (units.back() != 0) return {};
    std::string result;
    for (size_t i = 0; i + 1 < units.size(); ++i) {
        uint32_t c = units[i];
        if (c < 32 || c == 127) return {};
        if (c >= 0xD800 && c <= 0xDBFF) {
            if (++i + 1 >= units.size() || units[i] < 0xDC00 || units[i] > 0xDFFF) return {};
            c = 0x10000 + ((c - 0xD800) << 10) + units[i] - 0xDC00;
        } else if (c >= 0xDC00 && c <= 0xDFFF) return {};
        AppendUTF8(result, c);
    }
    while (!result.empty() && result.back() == ' ') result.pop_back();
    return result;
}

template<class Read> std::string UTF16Z(Read &read, uint64_t address, int limit = 64) {
    address = Pointer(address);
    if (!Valid(address) || limit <= 0 || limit > 128) return {};
    std::string result;
    bool terminated = false;
    for (int index = 0; index <= limit; ++index) {
        uint16_t unit = 0;
        if (!read(address + static_cast<uint64_t>(index) * 2,
                  &unit,
                  sizeof(unit))) return {};
        if (unit == 0) { terminated = true; break; }
        if (index == limit || unit < 32 || unit == 127) return {};
        uint32_t codepoint = unit;
        if (unit >= 0xD800 && unit <= 0xDBFF) {
            uint16_t low = 0;
            if (++index > limit ||
                !read(address + static_cast<uint64_t>(index) * 2,
                      &low,
                      sizeof(low)) ||
                low < 0xDC00 || low > 0xDFFF) return {};
            codepoint = 0x10000 + ((unit - 0xD800) << 10) + low - 0xDC00;
        } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
            return {};
        }
        AppendUTF8(result, codepoint);
    }
    while (!result.empty() && result.back() == ' ') result.pop_back();
    return terminated && !result.empty() ? result : std::string{};
}

inline std::string DeadBodyDisplayName(const std::string &decoded) {
    struct Brackets { const char *open; const char *close; };
    constexpr Brackets brackets[] = {
        {"(", ")"}, {"（", "）"}, {"[", "]"}, {"【", "】"},
    };
    std::string selected;
    size_t selectedClose = 0;
    bool found = false;
    for (const auto &pair : brackets) {
        const size_t close = decoded.rfind(pair.close);
        if (close == std::string::npos) continue;
        const size_t open = decoded.rfind(pair.open, close);
        if (open == std::string::npos) continue;
        const size_t begin = open + std::char_traits<char>::length(pair.open);
        if (begin >= close) continue;
        std::string candidate = decoded.substr(begin, close - begin);
        const size_t first = candidate.find_first_not_of(" \t\r\n");
        const size_t last = candidate.find_last_not_of(" \t\r\n");
        if (first == std::string::npos || last == std::string::npos) continue;
        candidate = candidate.substr(first, last - first + 1);
        if (!found || close > selectedClose) {
            selected = candidate;
            selectedClose = close;
            found = true;
        }
    }
    return found ? selected : decoded;
}

template<class Read> std::string DeadBodyPlayerName(Read &read, uint64_t actor) {
    if (!Valid(actor)) return {};
    for (uint64_t offset : {DFMOffsets::AInventoryPickupDeadBody::PlayerName,
                            DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer}) {
        auto name = FString(read, actor + offset, 64);
        if (!name.empty()) return DeadBodyDisplayName(name);
    }

    uint64_t pointer = 0;
    const uint64_t buffer = actor +
        DFMOffsets::AInventoryPickupDeadBody::PlayerNameBuffer;
    if (read(buffer, &pointer, sizeof(pointer))) {
        auto name = UTF16Z(read, pointer, 64);
        if (!name.empty()) return DeadBodyDisplayName(name);
    }

    // The reflected buffer occupies 16 bytes before PlayerName. Keep an
    // inline fallback bounded to that field so adjacent metadata can never be
    // rendered as a name.
    return DeadBodyDisplayName(UTF16Z(read, buffer, 7));
}

template<class Read> std::string PlayerName(Read &read, uint64_t actor) {
    uint64_t state = 0;
    if (!dfmreader::Ptr(read, actor + DFMOffsets::APawn::PlayerState, state)) return {};
    for (uint64_t offset : {DFMOffsets::APlayerState::PlayerNamePrivate,
                            DFMOffsets::APlayerState::PlayerName}) {
        auto name = FString(read, state + offset);
        if (!name.empty()) return name;
    }
    return {};
}

struct HeroTrace {
    uint64_t state = 0, fashion = 0, stateID = 0, fashionID = 0, defaultID = 0;
    unsigned source = 0;
};
inline bool LegacyHeroID(uint64_t id) {
    return id >= 2100654000ULL && id <= 2100654999ULL;
}
inline bool CurrentHeroID(uint64_t id) {
    return id >= 88000000000ULL && id <= 88000000999ULL;
}
inline bool ValidHeroID(uint64_t id) {
    return LegacyHeroID(id) || CurrentHeroID(id);
}
inline uint32_t HeroNumber(uint64_t id) {
    // The current 88_000_000_xxx family is shifted by +20 from the legacy
    // two-digit roster suffix: current 025 is legacy 105, current 041 is
    // legacy 121, etc. Normalize both families to the legacy roster number.
    if (id >= 88000000020ULL && id <= 88000000119ULL)
        return static_cast<uint32_t>(id - 88000000020ULL);
    if (id >= 2100654100ULL && id <= 2100654199ULL)
        return static_cast<uint32_t>(id - 2100654100ULL);
    return 0;
}
inline const char *HeroName(uint64_t id) {
    // Verified player-state roster. The current family is +20 relative to the
    // legacy two-digit suffix (88000000041 == 2100654121 == 比特). NPC/boss
    // and unverified IDs stay absent so the HUD never invents a label.
    switch (HeroNumber(id)) {
        case 5: return "\xE5\xA8\x81\xE9\xBE\x99";
        case 6: return "\xE9\xAA\x87\xE7\x88\xAA";
        case 7: return "\xE8\x9C\x82\xE5\x8C\xBB";
        case 8: return "\xE9\x9C\xB2\xE5\xA8\x9C";
        case 9: return "\xE7\x89\xA7\xE7\xBE\x8A\xE4\xBA\xBA";
        case 10: return "\xE7\xBA\xA2\xE7\x8B\xBC";
        case 15: return "\xE4\xB9\x8C\xE9\xB2\x81\xE9\xB2\x81";
        case 16: return "\xE8\x9B\x8A";
        case 17: return "\xE6\xB7\xB1\xE8\x93\x9D";
        case 18: return "\xE6\x97\xA0\xE5\x90\x8D";
        case 19: return "\xE7\x96\xBE\xE9\xA3\x8E";
        case 20: return "\xE8\xBF\x85\xE7\x8C\x9B";
        case 21: return "\xE6\xAF\x94\xE7\x89\xB9";
        case 22: return "\xE5\x9B\x9E\xE5\x93\x8D";
        case 23: return "\xE6\xB6\xB2\xE6\xB0\xAE";
        case 24: return "\xE8\x9D\xB6";
        case 25: return "\xE9\x93\xB6\xE7\xBF\xBC";
        case 27: return "\xE6\x97\x85\xE4\xBA\xBA";
        default: return nullptr;
    }
}
inline std::string HeroDisplayName(uint64_t id) {
    if (!ValidHeroID(id)) return {};
    if (const char *name = HeroName(id); name && name[0]) return std::string(name);
    return {};
}
template<class Read> uint64_t HeroID(Read &read, uint64_t actor, HeroTrace *trace = nullptr) {
    HeroTrace t;
    auto finish = [&](uint64_t id, unsigned source) {
        t.source = source;
        if (trace) *trace = t;
        return id;
    };
    if (!Valid(actor)) return finish(0, 0);
    if (dfmreader::Ptr(read, actor + DFMOffsets::APawn::PlayerState, t.state) &&
        read(t.state + DFMOffsets::ADFMPlayerState::HeroID, &t.stateID, sizeof(t.stateID)) &&
        ValidHeroID(t.stateID)) return finish(t.stateID, 1);
    if (dfmreader::Ptr(read, actor + DFMOffsets::ADFMCharacter::CharacterFashionComponent, t.fashion) &&
        read(t.fashion + DFMOffsets::UDFMCharacterFashionComponent::currentCharacterHeroID,
             &t.fashionID, sizeof(t.fashionID)) && ValidHeroID(t.fashionID)) return finish(t.fashionID, 2);
    if (read(actor + DFMOffsets::ADFMCharacter::DefaultHeroID, &t.defaultID, sizeof(t.defaultID)) &&
        ValidHeroID(t.defaultID)) return finish(t.defaultID, 3);
    return finish(0, 0);
}

template<class Read> uint64_t WeaponID(Read &read, uint64_t actor) {
    uint64_t weapon = 0, id = 0;
    if (!dfmreader::Ptr(read, actor + DFMOffsets::AGPCharacterBase::CacheCurWeapon, weapon) ||
        !read(weapon + DFMOffsets::AWeaponBase::WeaponID, &id, sizeof(id))) return 0;
    return id;
}

struct Armor {
    int helmet = 0, vest = 0;
    float helmetDurability = 0.0f, helmetMaxDurability = 0.0f;
    float vestDurability = 0.0f, vestMaxDurability = 0.0f;
    bool helmetDurabilityValid = false, vestDurabilityValid = false;
    unsigned equipmentRows = 0, armorRows = 0;
};

inline bool ValidDurability(float current, float maximum) {
    return std::isfinite(current) && std::isfinite(maximum) &&
        maximum > 0.0f && maximum <= 10000.0f &&
        current >= 0.0f && current <= maximum * 1.05f;
}

inline void SetDurability(Armor &out,
                          bool helmet,
                          float current,
                          float maximum,
                          bool overwrite = false) {
    if (!ValidDurability(current, maximum)) return;
    bool &valid = helmet ? out.helmetDurabilityValid : out.vestDurabilityValid;
    if (valid && !overwrite) return;
    float &value = helmet ? out.helmetDurability : out.vestDurability;
    float &limit = helmet ? out.helmetMaxDurability : out.vestMaxDurability;
    value = std::max(0.0f, std::min(current, maximum));
    limit = maximum;
    valid = true;
}

template<class Read> bool AttributeDurability(Read &read,
                                               uint64_t set,
                                               uint64_t currentOffset,
                                               uint64_t maximumOffset,
                                               float &current,
                                               float &maximum) {
    current = maximum = 0.0f;
    if (!Valid(set)) return false;
    const uint64_t valueOffset = DFMOffsets::FGPGameplayAttributeData::CurrentValue;
    if (!read(set + currentOffset + valueOffset, &current, sizeof(current)) ||
        !read(set + maximumOffset + valueOffset, &maximum, sizeof(maximum))) {
        return false;
    }
    return ValidDurability(current, maximum);
}
inline void ApplyArmorID(Armor &out, uint64_t id, int replicatedLevel = 0) {
    const uint64_t category = id / 1000000ULL;
    if (category != 11010 && category != 11050) return;
    int level = replicatedLevel;
    if (level < 1 || level > 6) {
        const auto *item = LookupDeltaForceLootItem(id);
        if (!item || item->level < 1 || item->level > 6) return;
        level = item->level;
    }
    (category == 11010 ? out.helmet : out.vest) = level;
}

template<class Read> Armor Equipment(Read &read, uint64_t actor) {
    Armor out;
    uint64_t component = 0;
    for (uint64_t healthOffset : {DFMOffsets::AGPCharacterBase::HealthComp,
                                  DFMOffsets::ADFMCharacter::DFMHealthDataComponent}) {
        uint64_t healthComponent = 0, healthSet = 0;
        if (!dfmreader::Ptr(read, actor + healthOffset, healthComponent) ||
            !dfmreader::Ptr(read,
                           healthComponent + DFMOffsets::UGPHealthDataComponent::HealthSet,
                           healthSet)) {
            continue;
        }
        float current = 0.0f, maximum = 0.0f;
        if (AttributeDurability(read,
                                healthSet,
                                DFMOffsets::UGPAttributeSetHealth::HelmetArmorHealth,
                                DFMOffsets::UGPAttributeSetHealth::MaxHelmetArmorHealth,
                                current,
                                maximum)) {
            SetDurability(out, true, current, maximum, true);
        }
        if (AttributeDurability(read,
                                healthSet,
                                DFMOffsets::UGPAttributeSetHealth::ArmorHealth,
                                DFMOffsets::UGPAttributeSetHealth::MaxArmorHealth,
                                current,
                                maximum)) {
            SetDurability(out, false, current, maximum, true);
        }
        if (out.helmetDurabilityValid && out.vestDurabilityValid) break;
    }

    if (!dfmreader::Ptr(read,
                        actor + DFMOffsets::ADFMCharacter::CharacterEquipComponentCache,
                        component)) {
        return out;
    }
    auto rows = [&](uint64_t offset, uint64_t stride, uint64_t idOffset, bool armor) {
        Array a{};
        if (!ArrayAt(read, component + offset, a, 64)) return;
        std::vector<uint8_t> bytes(static_cast<size_t>(a.count) * stride);
        if (!read(a.data, bytes.data(), bytes.size())) return;
        for (int i = 0; i < a.count; ++i) {
            const uint8_t *row = bytes.data() + static_cast<size_t>(i) * stride;
            uint64_t id = 0; int32_t level = 0;
            std::memcpy(&id, row + idOffset, sizeof(id));
            if (armor) {
                std::memcpy(&level,
                            row + DFMOffsets::FArmorInfo::ArmorLevel,
                            sizeof(level));
            }
            ApplyArmorID(out, id, level);
            if (armor) {
                const uint64_t category = id / 1000000ULL;
                if (category != 11010 && category != 11050) continue;
                const bool helmet = category == 11010;
                float armorHP = 0.0f, maxArmorHP = 0.0f;
                float durability = 0.0f, maxDurability = 0.0f;
                float sourceMaximum = 0.0f;
                std::memcpy(&armorHP,
                            row + DFMOffsets::FArmorInfo::ArmorHP,
                            sizeof(armorHP));
                std::memcpy(&maxArmorHP,
                            row + DFMOffsets::FArmorInfo::MaxArmorHP,
                            sizeof(maxArmorHP));
                std::memcpy(&durability,
                            row + DFMOffsets::FArmorInfo::Durability,
                            sizeof(durability));
                std::memcpy(&maxDurability,
                            row + DFMOffsets::FArmorInfo::MaxDurability,
                            sizeof(maxDurability));
                std::memcpy(&sourceMaximum,
                            row + DFMOffsets::FArmorInfo::SrcMaxDurability,
                            sizeof(sourceMaximum));
                if (ValidDurability(armorHP, maxArmorHP)) {
                    SetDurability(out, helmet, armorHP, maxArmorHP);
                } else if (ValidDurability(durability, maxDurability)) {
                    SetDurability(out, helmet, durability, maxDurability);
                } else if (ValidDurability(durability, sourceMaximum)) {
                    SetDurability(out, helmet, durability, sourceMaximum);
                }
            }
        }
        (armor ? out.armorRows : out.equipmentRows) = a.count;
    };
    rows(DFMOffsets::UCharacterEquipComponent::EquipmentInfoArray,
         DFMOffsets::FEquipmentInfo::Size, DFMOffsets::FEquipmentInfo::ItemID, false);
    rows(DFMOffsets::UCharacterEquipComponent::EquipedArmorInfoArray,
         DFMOffsets::FArmorInfo::Size, DFMOffsets::FArmorInfo::ItemID, true);
    return out;
}

inline bool ValidTransform(const Transform &t) {
    const float norm = t.q.x*t.q.x + t.q.y*t.q.y + t.q.z*t.q.z + t.q.w*t.q.w;
    if (!Finite(t.t) || !Finite(t.s) || !std::isfinite(norm) || norm < 0.9f || norm > 1.1f) return false;
    for (float v : {t.t.x,t.t.y,t.t.z}) if (std::fabs(v) > 1.e8f) return false;
    for (float v : {t.s.x,t.s.y,t.s.z}) if (std::fabs(v) < 0.0001f || std::fabs(v) > 100.f) return false;
    return true;
}

// Non-reflected layout retained from the original local source, separate from
// generated dump offsets. Used only after shape/pose validation. The original
// native bone slots were SkeletalMesh+0x38/+0x48; the current reflected mesh
// anchor moved to 0x718, making the candidates 0x750/0x760. Device logs identify
// which candidate, if any, is usable; these are not reflected dump guarantees.
inline constexpr uint64_t NativeComponentToWorld = 0x210;
inline constexpr uint64_t NativeBoneSlots[] = {
    DFMOffsets::USkinnedMeshComponent::SkeletalMesh + 0x38,
    DFMOffsets::USkinnedMeshComponent::SkeletalMesh + 0x48,
};

template<class Read> bool ComponentWorld(Read &read, uint64_t component, Transform &out, bool *native = nullptr) {
    if (native) *native = false;
    if (WorldTransform(read, component, out) && ValidTransform(out)) return true;
    out = {};
    Transform candidate{};
    if (!Valid(component) || !read(component + NativeComponentToWorld, &candidate, sizeof(candidate)) ||
        !ValidTransform(candidate)) return false;
    out = candidate;
    if (native) *native = true;
    return true;
}

enum class PoseSource { None, ComponentCache, LocalCache, Native750, Native760 };
inline const char *PoseName(PoseSource source) {
    switch (source) {
        case PoseSource::ComponentCache: return "component-cache";
        case PoseSource::LocalCache: return "local-cache";
        case PoseSource::Native750: return "native-750";
        case PoseSource::Native760: return "native-760";
        default: return "none";
    }
}
struct Bone { uint32_t name = 0, number = 0; int32_t parent = -1; uint32_t pad = 0; };
static_assert(sizeof(Bone) == DFMOffsets::FBoneNode::Stride_C);
struct Pose { std::vector<Transform> bones; std::vector<Bone> tree; PoseSource source = PoseSource::None; };

inline Transform Compose(const Transform &parent, const Transform &child) {
    Transform t;
    const Vec r = Rotate(parent.q, {child.t.x*parent.s.x,child.t.y*parent.s.y,child.t.z*parent.s.z});
    t.q = Multiply(parent.q,child.q);
    t.t = {parent.t.x+r.x,parent.t.y+r.y,parent.t.z+r.z};
    t.s = {parent.s.x*child.s.x,parent.s.y*child.s.y,parent.s.z*child.s.z};
    return t;
}

template<class Read> bool ReadPose(Read &read, uint64_t mesh, Pose &out) {
    out = {};
    if (!Valid(mesh)) return false;
    uint64_t asset = 0, skeleton = 0;
    Array tree{};
    if (dfmreader::Ptr(read,mesh+DFMOffsets::USkinnedMeshComponent::SkeletalMesh,asset) &&
        dfmreader::Ptr(read,asset+DFMOffsets::USkeletalMesh::Skeleton,skeleton) &&
        ArrayAt(read,skeleton+DFMOffsets::USkeleton::BoneTree,tree,4096)) {
        out.tree.resize(tree.count);
        if (!read(tree.data,out.tree.data(),out.tree.size()*sizeof(Bone))) out.tree.clear();
        for (size_t i=0;i<out.tree.size();++i) {
            if (out.tree[i].parent < -1 || out.tree[i].parent >= static_cast<int>(i)) {
                out.tree.clear(); break;
            }
        }
    }
    auto load = [&](uint64_t offset, PoseSource source, bool local) {
        Array a{};
        if (!ArrayAt(read,mesh+offset,a,4096) || a.count < 3) return false;
        // A local-space buffer needs the exact hierarchy to compose poses.
        if (local && out.tree.size() != static_cast<size_t>(a.count)) return false;
        std::vector<Transform> bones(std::min(a.count,512));
        if (!read(a.data,bones.data(),bones.size()*sizeof(Transform))) return false;
        size_t valid=0;
        for (const auto &bone:bones) if (ValidTransform(bone)) ++valid;
        if (valid < 3 || (local && valid != bones.size())) return false;
        if (source==PoseSource::Native750 || source==PoseSource::Native760) {
            if (bones.size()<65 || valid*5<bones.size()*4 ||
                !ValidTransform(bones[31]) || !ValidTransform(bones[64])) return false;
        }
        if (local) {
            for (size_t i=0;i<bones.size();++i) {
                const int parent=out.tree[i].parent;
                if (parent>=0) bones[i]=Compose(bones[parent],bones[i]);
                if (!ValidTransform(bones[i])) return false;
            }
        }
        // Reject an all-identical buffer; a reference pose can still be valid.
        bool spread=false;
        for (const auto &b:bones) {
            const Vec delta{b.t.x-bones[0].t.x,b.t.y-bones[0].t.y,b.t.z-bones[0].t.z};
            if (std::fabs(delta.x)+std::fabs(delta.y)+std::fabs(delta.z)>1.f) { spread=true;break; }
        }
        if (!spread) return false;
        out.bones=std::move(bones);out.source=source;return true;
    };
    if (load(DFMOffsets::USkeletalMeshComponent::CachedComponentSpaceTransforms,PoseSource::ComponentCache,false) ||
        load(DFMOffsets::USkeletalMeshComponent::CachedBoneSpaceTransforms,PoseSource::LocalCache,true)) return true;
    for (size_t i=0;i<2;++i) {
        const auto source=i==0?PoseSource::Native750:PoseSource::Native760;
        if (load(NativeBoneSlots[i],source,false)) return true;
        // The original native path stores a bare buffer pointer, not a TArray.
        // Read only the 65 transforms needed by its fixed joints, never an
        // invented 128-element array or a count taken from adjacent pointers.
        uint64_t data=0;
        if (!dfmreader::Ptr(read,mesh+NativeBoneSlots[i],data)) continue;
        std::vector<Transform> bones(65);
        if (!read(data,bones.data(),bones.size()*sizeof(Transform))) continue;
        size_t valid=0;
        for (const auto &bone:bones) if (ValidTransform(bone)) ++valid;
        if (valid<52 || !ValidTransform(bones[31]) || !ValidTransform(bones[64])) continue;
        const Vec delta{bones[31].t.x-bones[64].t.x,bones[31].t.y-bones[64].t.y,bones[31].t.z-bones[64].t.z};
        const float distance=std::sqrt(delta.x*delta.x+delta.y*delta.y+delta.z*delta.z);
        if (!std::isfinite(distance) || distance<5.f || distance>300.f) continue;
        out.bones=std::move(bones);out.tree.clear();out.source=source;return true;
    }
    return false;
}
} // namespace dfmdetails
