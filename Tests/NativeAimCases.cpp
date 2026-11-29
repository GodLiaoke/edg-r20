#include "NativeAimAssist.h"
#include "AimPartSelection.h"
#include "DeltaForceOffsets.h"

#include <cassert>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <unordered_map>

namespace {

struct AimParams {
    float reserved00;
    float reserved04;
    float adsTrack;
    float adsFire;
    float hipTrack;
    float hipFire;
};
static_assert(sizeof(AimParams) == 0x18, "aim parameter ABI changed");

class MockMemory final : public DSNativeAim::Memory {
public:
    bool read(uint64_t address, void *buffer, size_t size) override {
        auto *bytes = static_cast<unsigned char *>(buffer);
        for (size_t index = 0; index < size; ++index) {
            const auto item = memory.find(address + index);
            if (item == memory.end()) return false;
            bytes[index] = item->second;
        }
        return true;
    }

    bool write(uint64_t address, const void *buffer, size_t size) override {
        ++writeAttempts;
        if (address == failingWriteAddress) return false;
        const auto *bytes = static_cast<const unsigned char *>(buffer);
        for (size_t index = 0; index < size; ++index)
            memory[address + index] = bytes[index];
        ++successfulWrites;
        return true;
    }

    template <typename T>
    void put(uint64_t address, const T &value) {
        const auto *bytes = reinterpret_cast<const unsigned char *>(&value);
        for (size_t index = 0; index < sizeof(value); ++index)
            memory[address + index] = bytes[index];
    }

    template <typename T>
    T get(uint64_t address) {
        T value{};
        assert(read(address, &value, sizeof(value)));
        return value;
    }

    std::unordered_map<uint64_t, unsigned char> memory;
    uint64_t failingWriteAddress = 0;
    size_t writeAttempts = 0;
    size_t successfulWrites = 0;
};

struct Fixture {
    static constexpr uint64_t pawn = 0x110000000ULL;
    static constexpr uint64_t root0 = 0x120000000ULL;
    static constexpr uint64_t root1 = 0x130000000ULL;
    static constexpr uint64_t root2 = 0x140000000ULL;
    static constexpr uint64_t vtable = 0x150000000ULL;
    static constexpr uint64_t assistor =
        root2 + DFMOffsets::NativeAim::FireAimAssistor;

    Fixture() {
        memory.put(pawn + DFMOffsets::NativeAim::Root0, root0);
        memory.put(root0 + DFMOffsets::NativeAim::Root1, root1);
        memory.put(root1 + DFMOffsets::NativeAim::Root2, root2);
        memory.put(assistor + DFMOffsets::NativeAim::VTable, vtable);
        memory.put(assistor + DFMOffsets::NativeAim::Fov, originalFov);
        memory.put(assistor + DFMOffsets::NativeAim::AimParams,
                   originalParams);
    }

    MockMemory memory;
    float originalFov = 1.25f;
    AimParams originalParams{7.0f, 8.0f, 1.0f, 2.0f, 3.0f, 4.0f};
};

bool NearlyEqual(float left, float right) {
    return std::fabs(left - right) < 0.0001f;
}

void RunUntilWrite(DSNativeAim::Controller &controller,
                   MockMemory &memory,
                   uint64_t rootObject,
                   uint64_t generation,
                   const DSNativeAim::Config &config) {
    for (int frame = 0; frame < 40; ++frame) {
        if (controller.tick(memory, rootObject, generation, config)) return;
    }
    assert(false && "controller did not reach an active write");
}

void TestSelection() {
    assert(DSNativeAim::TargetInsideCircle(false, true, false,
                                           30.0f, 40.0f, 50.0f));
    assert(!DSNativeAim::TargetInsideCircle(false, false, true,
                                            30.0f, 40.0f, 50.0f));
    assert(DSNativeAim::TargetInsideCircle(true, false, true,
                                           30.0f, 40.0f, 50.0f));
    assert(!DSNativeAim::TargetInsideCircle(true, true, false,
                                            30.0f, 40.0f, 50.0f));
    assert(!DSNativeAim::TargetInsideCircle(false, true, true,
                                            51.0f, 0.0f, 50.0f));
    assert(!DSNativeAim::TargetInsideCircle(false, true, true,
                                            NAN, 0.0f, 50.0f));

    std::array<DSAimPart::Point, DSAimPart::Count> points{};
    points[DSAimPart::Chest]={320.0f,240.0f};
    DSAimPart::Point selected{};
    assert(DSAimPart::Select(DSAimPart::Chest,points,
                             uint8_t{1}<<DSAimPart::Chest,
                             {100.0f,100.0f,300.0f,500.0f},selected));
    assert(NearlyEqual(selected.x,320.0f)&&NearlyEqual(selected.y,240.0f));
    for(int part=DSAimPart::Head;part<DSAimPart::Count;++part) {
        assert(DSAimPart::Select(part,points,0,
                                 {100.0f,100.0f,300.0f,500.0f},selected));
        assert(NearlyEqual(selected.x,200.0f));
        assert(NearlyEqual(selected.y,
            100.0f+400.0f*DSAimPart::FallbackRatio(part)));
    }
}

void TestStableGateStrengthAndRestore() {
    Fixture fixture;
    DSNativeAim::Controller controller;
    DSNativeAim::Config config;
    config.enabled = true;
    config.targetInRange = true;
    config.fovRange = 84.0f;
    config.speedX = config.speedY = 2.5f;

    for (int frame = 0; frame < 29; ++frame)
        assert(!controller.tick(fixture.memory, Fixture::pawn, 1, config));
    assert(fixture.memory.successfulWrites == 0);
    assert(controller.tick(fixture.memory, Fixture::pawn, 1, config));

    const float fov = fixture.memory.get<float>(
        Fixture::assistor + DFMOffsets::NativeAim::Fov);
    const AimParams params = fixture.memory.get<AimParams>(
        Fixture::assistor + DFMOffsets::NativeAim::AimParams);
    assert(NearlyEqual(fov, 4.0f));
    assert(NearlyEqual(params.reserved00, 7.0f));
    assert(NearlyEqual(params.reserved04, 8.0f));
    assert(NearlyEqual(params.adsTrack, 37.5f));
    assert(NearlyEqual(params.adsFire, 37.5f));
    assert(NearlyEqual(params.hipTrack, 3.0f));
    assert(NearlyEqual(params.hipFire, 4.0f));

    config.adsEnabled = false;
    config.hipEnabled = true;
    RunUntilWrite(controller, fixture.memory, Fixture::pawn, 1, config);
    const AimParams switched = fixture.memory.get<AimParams>(
        Fixture::assistor + DFMOffsets::NativeAim::AimParams);
    assert(NearlyEqual(switched.adsTrack, 1.0f));
    assert(NearlyEqual(switched.adsFire, 2.0f));
    assert(NearlyEqual(switched.hipTrack, 37.5f));
    assert(NearlyEqual(switched.hipFire, 37.5f));

    config.targetInRange = false;
    assert(!controller.tick(fixture.memory, Fixture::pawn, 1, config));
    assert(NearlyEqual(fixture.memory.get<float>(
        Fixture::assistor + DFMOffsets::NativeAim::Fov), fixture.originalFov));

    config.enabled = false;
    assert(!controller.tick(fixture.memory, Fixture::pawn, 1, config));
    assert(controller.status().state == DSNativeAim::RuntimeState::Off);
}

void TestVerifiedWriteFailureAndGenerationGuard() {
    Fixture fixture;
    DSNativeAim::Controller controller;
    DSNativeAim::Config config;
    config.enabled = true;
    config.targetInRange = true;
    fixture.memory.failingWriteAddress =
        Fixture::assistor + DFMOffsets::NativeAim::Fov;

    for (int frame = 0; frame < 30; ++frame)
        assert(!controller.tick(fixture.memory, Fixture::pawn, 7, config));
    assert(controller.status().state == DSNativeAim::RuntimeState::Cooldown);
    assert(controller.status().consecutiveFailures == 1);

    fixture.memory.failingWriteAddress = 0;
    RunUntilWrite(controller, fixture.memory, Fixture::pawn, 7, config);
    const size_t writes = fixture.memory.successfulWrites;
    config.enabled = false;
    assert(!controller.tick(fixture.memory, Fixture::pawn, 8, config));
    assert(fixture.memory.successfulWrites == writes);
}

} // namespace

int main() {
    TestSelection();
    TestStableGateStrengthAndRestore();
    TestVerifiedWriteFailureAndGenerationGuard();
    std::cout << "NATIVE AIM PASS: five-part skeleton/fallback targeting, human/AI circle gate, 30-frame stabilization, "
                 "single strength, ADS/hip switching, verified writes, restore "
                 "and generation guard\n";
    return 0;
}
