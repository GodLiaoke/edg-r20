#pragma once
#ifdef __cplusplus
#include <array>
#include <cstddef>
#include <cstdint>

namespace sjz_protected {
constexpr uint8_t KeyFor(size_t line, size_t length) {
    const uint32_t mixed = static_cast<uint32_t>(
        (line * 131u) ^ (length * 197u) ^ 0xA7u);
    return static_cast<uint8_t>((mixed % 251u) + 1u);
}

template<uint8_t Key, size_t N>
constexpr std::array<uint8_t, N> Encrypt(const char (&plain)[N]) {
    std::array<uint8_t, N> bytes{};
    for (size_t index = 0; index < N; ++index) {
        bytes[index] = static_cast<uint8_t>(plain[index]) ^
            static_cast<uint8_t>(Key + index * 17u);
    }
    return bytes;
}
} // namespace sjz_protected

#define SJZ_CSTR(text)                                                        \
    ([]() -> const char * {                                                   \
        constexpr uint8_t sjzKey =                                            \
            sjz_protected::KeyFor(__LINE__, sizeof(text));                    \
        constexpr auto sjzBytes = sjz_protected::Encrypt<sjzKey>(text);       \
        thread_local std::array<char, sizeof(text)> sjzPlain{};               \
        volatile uint8_t sjzRuntimeKey = sjzKey;                              \
        for (size_t sjzIndex = 0; sjzIndex < sizeof(text); ++sjzIndex) {       \
            sjzPlain[sjzIndex] = static_cast<char>(                           \
                sjzBytes[sjzIndex] ^                                          \
                static_cast<uint8_t>(sjzRuntimeKey + sjzIndex * 17u));        \
        }                                                                     \
        return sjzPlain.data();                                               \
    }())
#else
#define SJZ_CSTR(text) (text)
#endif

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#endif
#ifdef __OBJC__
#define SJZ_NSSTR(text) [NSString stringWithUTF8String:SJZ_CSTR(text)]
#endif
