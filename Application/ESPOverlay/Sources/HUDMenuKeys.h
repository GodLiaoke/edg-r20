#pragma once
#include <cstdint>

namespace hudkeys {
enum class Command : int { None, Open, Close };
struct State {
    bool up = false, down = false;
    Command Update(uint32_t page, uint32_t usage, bool pressed) {
        const bool increment = (page == 0x0c && usage == 0xe9) ||
                               (page == 0x07 && usage == 0x80);
        const bool decrement = (page == 0x0c && usage == 0xea) ||
                               (page == 0x07 && usage == 0x81);
        if (!increment && !decrement) return Command::None;
        bool &held = increment ? up : down;
        const bool edge = pressed && !held;
        held = pressed;
        return edge ? (increment ? Command::Open : Command::Close) : Command::None;
    }
};
}
