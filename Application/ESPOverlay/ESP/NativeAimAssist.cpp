#include "NativeAimAssist.h"
#include "DeltaForceOffsets.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <limits>

namespace DSNativeAim {
namespace {

constexpr uint64_t MinimumAddress = 0x100000000ULL;
constexpr uint64_t MaximumAddress = 0x3FFFFFFFFFULL;

bool ValidPointer(uint64_t value) {
    return value >= MinimumAddress && value <= MaximumAddress;
}

bool AddAddress(uint64_t base, uint64_t offset, uint64_t &result) {
    if (!ValidPointer(base) || offset > MaximumAddress - base) return false;
    result = base + offset;
    return ValidPointer(result);
}

} // namespace

bool TargetInsideCircle(bool isAI,
                        bool humansEnabled,
                        bool aiEnabled,
                        float deltaX,
                        float deltaY,
                        float radius) {
    if ((isAI ? !aiEnabled : !humansEnabled) ||
        !std::isfinite(deltaX) || !std::isfinite(deltaY) ||
        !std::isfinite(radius) || radius < 5.0f) {
        return false;
    }
    const float clampedRadius = std::min(radius, 300.0f);
    return deltaX * deltaX + deltaY * deltaY <=
           clampedRadius * clampedRadius;
}

bool Memory::readBatch(const ReadRequest *requests, size_t count) {
    if (!requests && count != 0) return false;
    for (size_t index = 0; index < count; ++index) {
        if (!read(requests[index].address,
                  requests[index].buffer,
                  requests[index].size)) return false;
    }
    return true;
}

void Controller::reset() {
    generation_ = 0;
    frameCounter_ = 0;
    clearObjectState();
    runtimeState_ = RuntimeState::Off;
}

Status Controller::status() const {
    return {runtimeState_, stableFrames_, cooldown_, consecutiveFailures_};
}

void Controller::clearObjectState() {
    lastAssistor_ = 0;
    knownVTable_ = 0;
    stableFrames_ = 0;
    cooldown_ = 0;
    consecutiveFailures_ = 0;
    vtableMismatchCount_ = 0;
    writeDisabled_ = false;
    hasOriginal_ = false;
    originalFov_ = 0.0f;
    originalParams_ = {};
}

bool Controller::resolve(Memory &memory, uint64_t rootObject,
                         uint64_t &assistor) const {
    uint64_t root0 = 0;
    uint64_t root1 = 0;
    uint64_t root2 = 0;
    if (!ValidPointer(rootObject) ||
        !memory.read(rootObject + DFMOffsets::NativeAim::Root0,
                     &root0, sizeof(root0)) ||
        !ValidPointer(root0) ||
        !memory.read(root0 + DFMOffsets::NativeAim::Root1,
                     &root1, sizeof(root1)) ||
        !ValidPointer(root1) ||
        !memory.read(root1 + DFMOffsets::NativeAim::Root2,
                     &root2, sizeof(root2)) ||
        !ValidPointer(root2)) return false;

    return AddAddress(root2, DFMOffsets::NativeAim::FireAimAssistor,
                      assistor);
}

bool Controller::writeVerified(Memory &memory, uint64_t address,
                               const void *buffer, size_t size) {
    if (!buffer || size == 0 || size > sizeof(AimParams)) return false;
    std::array<unsigned char, sizeof(AimParams)> check{};
    return memory.write(address, buffer, size) &&
        memory.read(address, check.data(), size) &&
        std::memcmp(check.data(), buffer, size) == 0;
}

bool Controller::restoreOriginal(Memory &memory, uint64_t assistor) {
    if (!hasOriginal_ || !ValidPointer(assistor)) return true;
    const bool fovRestored = writeVerified(
        memory,
        assistor + DFMOffsets::NativeAim::Fov,
        &originalFov_, sizeof(originalFov_));
    const bool paramsRestored = writeVerified(
        memory,
        assistor + DFMOffsets::NativeAim::AimParams,
        &originalParams_, sizeof(originalParams_));
    if (fovRestored && paramsRestored) hasOriginal_ = false;
    return fovRestored && paramsRestored;
}

void Controller::recordNormalFailure() {
    if (consecutiveFailures_ != std::numeric_limits<uint32_t>::max())
        ++consecutiveFailures_;
    cooldown_ = consecutiveFailures_ >= 3 ? 60 : 15;
    if (consecutiveFailures_ >= 8) {
        writeDisabled_ = true;
        cooldown_ = 300;
    }
    runtimeState_ = writeDisabled_ ? RuntimeState::Guarded
                                   : RuntimeState::Cooldown;
}

void Controller::recordSeriousFailure() {
    if (consecutiveFailures_ != std::numeric_limits<uint32_t>::max())
        ++consecutiveFailures_;
    cooldown_ = 60;
    if (consecutiveFailures_ >= 5) {
        writeDisabled_ = true;
        cooldown_ = 300;
    }
    runtimeState_ = writeDisabled_ ? RuntimeState::Guarded
                                   : RuntimeState::Cooldown;
}

bool Controller::tick(Memory &memory, uint64_t rootObject,
                      uint64_t generation, const Config &config) {
    if (generation_ != generation) {
        // Never drop an outstanding modification: a generation change (match
        // restart / pawn swap) previously reset the tracking state first, which
        // silently abandoned the original Fov/AimParams inside the old object -
        // exactly the residue an anti-cheat looks for.
        if (hasOriginal_ && lastAssistor_ != 0) {
            (void)restoreOriginal(memory, lastAssistor_);
        }
        reset();
        generation_ = generation;
    }

    if (!config.enabled) {
        if (hasOriginal_ && lastAssistor_ != 0) {
            runtimeState_ = RuntimeState::RestorePending;
            if (!restoreOriginal(memory, lastAssistor_)) return false;
        }
        clearObjectState();
        runtimeState_ = RuntimeState::Off;
        return false;
    }

    if (!ValidPointer(rootObject)) {
        if (hasOriginal_ && lastAssistor_ != 0)
            (void)restoreOriginal(memory, lastAssistor_);
        clearObjectState();
        runtimeState_ = RuntimeState::Resolving;
        return false;
    }

    if (cooldown_ != 0) --cooldown_;
    if (frameCounter_ != std::numeric_limits<uint32_t>::max())
        ++frameCounter_;
    if (frameCounter_ != 0 && frameCounter_ % 300 == 0) {
        writeDisabled_ = false;
        vtableMismatchCount_ = 0;
        knownVTable_ = 0;
        stableFrames_ = 0;
    }

    uint64_t assistor = 0;
    if (!resolve(memory, rootObject, assistor)) {
        if (hasOriginal_ && lastAssistor_ != 0)
            (void)restoreOriginal(memory, lastAssistor_);
        clearObjectState();
        runtimeState_ = RuntimeState::Resolving;
        return false;
    }

    if (assistor != lastAssistor_) {
        if (hasOriginal_ && lastAssistor_ != 0)
            (void)restoreOriginal(memory, lastAssistor_);
        clearObjectState();
        lastAssistor_ = assistor;
        stableFrames_ = 1;
        runtimeState_ = RuntimeState::Stabilizing;
        return false;
    }
    if (stableFrames_ != std::numeric_limits<uint32_t>::max())
        ++stableFrames_;
    if (stableFrames_ < 30) {
        runtimeState_ = RuntimeState::Stabilizing;
        return false;
    }

    uint64_t vtable = 0;
    if (!memory.read(assistor + DFMOffsets::NativeAim::VTable,
                     &vtable, sizeof(vtable)) ||
        !ValidPointer(vtable)) {
        recordSeriousFailure();
        return false;
    }

    if (knownVTable_ == 0) {
        knownVTable_ = vtable;
        vtableMismatchCount_ = 0;
    } else if (knownVTable_ != vtable) {
        if (vtableMismatchCount_ != std::numeric_limits<uint32_t>::max())
            ++vtableMismatchCount_;
        if (vtableMismatchCount_ >= 2) {
            writeDisabled_ = true;
            cooldown_ = 300;
        }
        runtimeState_ = writeDisabled_ ? RuntimeState::Guarded
                                       : RuntimeState::Stabilizing;
        return false;
    } else {
        vtableMismatchCount_ = 0;
    }

    if (!config.targetInRange) {
        if (hasOriginal_ && !restoreOriginal(memory, assistor)) {
            recordNormalFailure();
            return false;
        }
        runtimeState_ = RuntimeState::Resolving;
        return false;
    }

    if (writeDisabled_) {
        runtimeState_ = RuntimeState::Guarded;
        return false;
    }
    if (cooldown_ != 0) {
        runtimeState_ = RuntimeState::Cooldown;
        return false;
    }

    float currentFov = 0.0f;
    AimParams currentParams{};
    const ReadRequest stateReads[] = {
        {assistor + DFMOffsets::NativeAim::Fov,
         &currentFov, sizeof(currentFov)},
        {assistor + DFMOffsets::NativeAim::AimParams,
         &currentParams, sizeof(currentParams)},
    };
    if (!memory.readBatch(stateReads,
                          sizeof(stateReads) / sizeof(stateReads[0])) ||
        !std::isfinite(currentFov)) {
        recordSeriousFailure();
        return false;
    }

    if (!hasOriginal_) {
        originalFov_ = currentFov;
        originalParams_ = currentParams;
        hasOriginal_ = true;
    }

    const float wantedFov = config.fovRange / 21.0f;
    AimParams wantedParams = currentParams;
    if (config.adsEnabled) {
        wantedParams.adsTrack = config.speedX * 15.0f;
        wantedParams.adsFire = config.speedY * 15.0f;
    } else {
        wantedParams.adsTrack = originalParams_.adsTrack;
        wantedParams.adsFire = originalParams_.adsFire;
    }
    if (config.hipEnabled) {
        wantedParams.hipTrack = config.speedX * 15.0f;
        wantedParams.hipFire = config.speedY * 15.0f;
    } else {
        wantedParams.hipTrack = originalParams_.hipTrack;
        wantedParams.hipFire = originalParams_.hipFire;
    }
    if (!std::isfinite(wantedFov) ||
        !std::isfinite(wantedParams.adsTrack) ||
        !std::isfinite(wantedParams.adsFire) ||
        !std::isfinite(wantedParams.hipTrack) ||
        !std::isfinite(wantedParams.hipFire)) {
        recordSeriousFailure();
        return false;
    }

    if (!writeVerified(memory, assistor + DFMOffsets::NativeAim::Fov,
                       &wantedFov, sizeof(wantedFov))) {
        recordNormalFailure();
        return false;
    }
    if (std::memcmp(&wantedParams, &currentParams, sizeof(wantedParams)) != 0 &&
        !writeVerified(memory, assistor + DFMOffsets::NativeAim::AimParams,
                       &wantedParams, sizeof(wantedParams))) {
        recordNormalFailure();
        return false;
    }

    consecutiveFailures_ = 0;
    // Jittered re-arm interval (8..14 frames) instead of a fixed cadence: a
    // perfectly periodic write pattern is trivial to fingerprint.
    cooldown_ = 8u + (frameCounter_ % 7u);
    runtimeState_ = RuntimeState::Active;
    return true;
}

} // namespace DSNativeAim
