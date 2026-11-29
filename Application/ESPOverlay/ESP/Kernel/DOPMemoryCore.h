#pragma once
#include <cerrno>
#include <cstddef>
#include <cstdint>
#include <cstring>

namespace dopmemory {
constexpr uint64_t MinimumAddress = 0x100000000ULL;
constexpr uint64_t MaximumAddress = 0x0000FFFFFFFFFFFFULL;
constexpr size_t MaximumTransfer = 2 * 1024 * 1024;

inline bool ValidRange(uint64_t address, size_t size) {
    return address >= MinimumAddress && address <= MaximumAddress &&
           size <= MaximumTransfer &&
           (size == 0 || size - 1 <= MaximumAddress - address);
}

// The callback is the live Dopamine page-table transfer. A failed read
// must never expose a partly updated value to the existing ESP code.
template<class Reader>
int ReadChecked(uint64_t address, void *buffer, size_t size, Reader reader) {
    if (size > MaximumTransfer || (!buffer && size)) return EINVAL;
    if (!ValidRange(address, size)) {
        if (buffer && size) std::memset(buffer, 0, size);
        return EFAULT;
    }
    if (!size) return 0;
    int result = reader(address, buffer, size);
    if (result) std::memset(buffer, 0, size);
    return result;
}
}
