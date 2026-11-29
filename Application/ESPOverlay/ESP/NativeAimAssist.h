#pragma once

#include <cstddef>
#include <cstdint>

namespace DSNativeAim {

struct Config {
    bool enabled = false;
    bool targetInRange = false;
    bool adsEnabled = true;
    bool hipEnabled = false;
    float fovRange = 42.0f;
    float speedX = 2.0f;
    float speedY = 2.0f;
};

struct ReadRequest {
    uint64_t address;
    void *buffer;
    size_t size;
};

class Memory {
public:
    virtual ~Memory() = default;
    virtual bool read(uint64_t address, void *buffer, size_t size) = 0;
    virtual bool readBatch(const ReadRequest *requests, size_t count);
    virtual bool write(uint64_t address, const void *buffer, size_t size) = 0;
};

enum class RuntimeState : int {
    Off = 0,
    Resolving = 1,
    Stabilizing = 2,
    Active = 3,
    Cooldown = 4,
    Guarded = 5,
    RestorePending = 6,
};

struct Status {
    RuntimeState state = RuntimeState::Off;
    uint32_t stableFrames = 0;
    uint32_t cooldown = 0;
    uint32_t consecutiveFailures = 0;
};

bool TargetInsideCircle(bool isAI,
                        bool humansEnabled,
                        bool aiEnabled,
                        float deltaX,
                        float deltaY,
                        float radius);

class Controller {
public:
    bool tick(Memory &memory, uint64_t rootObject, uint64_t generation,
              const Config &config);
    void reset();
    Status status() const;

private:
    struct AimParams {
        float reserved00 = 0.0f;
        float reserved04 = 0.0f;
        float adsTrack = 0.0f;
        float adsFire = 0.0f;
        float hipTrack = 0.0f;
        float hipFire = 0.0f;
    };
    static_assert(sizeof(AimParams) == 0x18, "native aim parameter ABI changed");

    bool resolve(Memory &memory, uint64_t rootObject,
                 uint64_t &assistor) const;
    bool restoreOriginal(Memory &memory, uint64_t assistor);
    bool writeVerified(Memory &memory, uint64_t address,
                       const void *buffer, size_t size);
    void clearObjectState();
    void recordNormalFailure();
    void recordSeriousFailure();

    uint64_t generation_ = 0;
    uint64_t lastAssistor_ = 0;
    uint64_t knownVTable_ = 0;
    uint32_t frameCounter_ = 0;
    uint32_t stableFrames_ = 0;
    uint32_t cooldown_ = 0;
    uint32_t consecutiveFailures_ = 0;
    uint32_t vtableMismatchCount_ = 0;
    bool writeDisabled_ = false;
    bool hasOriginal_ = false;
    float originalFov_ = 0.0f;
    AimParams originalParams_{};
    RuntimeState runtimeState_ = RuntimeState::Off;
};

} // namespace DSNativeAim
