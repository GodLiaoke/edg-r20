#pragma once

#include <array>
#include <cmath>
#include <cstdint>

namespace DSAimPart {

enum Part : int {
    Head = 0,
    Neck = 1,
    Chest = 2,
    Abdomen = 3,
    Pelvis = 4,
    Count = 5,
};

struct Point {
    float x = 0.0f;
    float y = 0.0f;
};

struct Box {
    float left = 0.0f;
    float top = 0.0f;
    float right = 0.0f;
    float bottom = 0.0f;
};

inline int Clamp(int part) {
    return part >= Head && part < Count ? part : Head;
}

inline float FallbackRatio(int part) {
    constexpr float ratios[Count] = {0.00f, 0.18f, 0.32f, 0.48f, 0.62f};
    return ratios[Clamp(part)];
}

inline bool Finite(Point point) {
    return std::isfinite(point.x) && std::isfinite(point.y);
}

inline bool Select(int part,
                   const std::array<Point, Count> &skeleton,
                   uint8_t validMask,
                   Box box,
                   Point &result) {
    const int selected = Clamp(part);
    if ((validMask & (uint8_t{1} << selected)) != 0 &&
        Finite(skeleton[static_cast<size_t>(selected)])) {
        result = skeleton[static_cast<size_t>(selected)];
        return true;
    }

    const float width = box.right - box.left;
    const float height = box.bottom - box.top;
    if (!std::isfinite(width) || !std::isfinite(height) ||
        width <= 0.0f || height <= 0.0f) {
        result = {};
        return false;
    }
    result = {(box.left + box.right) * 0.5f,
              box.top + height * FallbackRatio(selected)};
    return Finite(result);
}

} // namespace DSAimPart
