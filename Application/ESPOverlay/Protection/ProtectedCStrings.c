#include "ProtectedCStrings.h"

#include <dispatch/dispatch.h>
#include <stddef.h>
#include <stdint.h>

__attribute__((noinline, optnone))
void SJZRevealProtectedBytes(const uint8_t *encrypted,
                             size_t size,
                             uint64_t seed,
                             char *plaintext) {
    for (size_t index = 0; index < size; ++index) {
        volatile uint64_t value =
            seed + 0x9e3779b97f4a7c15ULL * (index + 1);
        value ^= value >> 30;
        value *= 0xbf58476d1ce4e5b9ULL;
        value ^= value >> 27;
        value *= 0x94d049bb133111ebULL;
        value ^= value >> 31;
        plaintext[index] =
            (char)(encrypted[index] ^ (uint8_t)(value >> 56));
    }
    plaintext[size] = '\0';
}

__attribute__((noinline))
static void SJZReveal(const uint8_t *encrypted,
                      size_t size,
                      uint8_t seed,
                      char *plaintext) {
    volatile uint8_t state = seed;
    for (size_t index = 0; index < size; ++index) {
        state = (uint8_t)(state * 73u + 41u + (uint8_t)index);
        plaintext[index] = (char)(encrypted[index] ^ state);
    }
    plaintext[size] = '\0';
}

const char *SJZFlavorPhyspuppet(void) {
    static const uint8_t encrypted[] = {224, 82, 204, 186, 14, 105, 91, 3, 153, 122};
    static char plaintext[sizeof(encrypted) + 1];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SJZReveal(encrypted, sizeof(encrypted), 47, plaintext);
    });
    return plaintext;
}

const char *SJZFlavorSmith(void) {
    static const uint8_t encrypted[] = {133, 61, 146, 203, 204};
    static char plaintext[sizeof(encrypted) + 1];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SJZReveal(encrypted, sizeof(encrypted), 101, plaintext);
    });
    return plaintext;
}

const char *SJZFlavorLanda(void) {
    static const uint8_t encrypted[] = {200, 143, 103, 217, 115};
    static char plaintext[sizeof(encrypted) + 1];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SJZReveal(encrypted, sizeof(encrypted), 163, plaintext);
    });
    return plaintext;
}

const char *SJZKFDLockName(void) {
    static const uint8_t encrypted[] = {63, 120, 221, 192, 178, 239, 220, 126, 184, 223, 70, 52, 35, 21, 59, 243, 3, 116, 148};
    static char plaintext[sizeof(encrypted) + 1];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SJZReveal(encrypted, sizeof(encrypted), 211, plaintext);
    });
    return plaintext;
}

#define SJZ_DEFINE_ROLLING_STRING(functionName, seedValue, ...)       \
    const char *functionName(void) {                                  \
        static const uint8_t encrypted[] = {__VA_ARGS__};             \
        static char plaintext[sizeof(encrypted) + 1];                 \
        static dispatch_once_t once;                                  \
        dispatch_once(&once, ^{                                       \
            SJZReveal(encrypted, sizeof(encrypted), seedValue,        \
                      plaintext);                                     \
        });                                                           \
        return plaintext;                                             \
    }

SJZ_DEFINE_ROLLING_STRING(
    SJZHUDStateNotify, 37,
    213, 127, 214, 81, 7, 200, 223, 140, 209, 20, 153, 17,
    5, 72, 121, 132, 163, 157, 221, 244, 200, 187, 29, 84)
SJZ_DEFINE_ROLLING_STRING(
    SJZHUDSpawnNotify, 74,
    32, 42, 181, 234, 114, 125, 0, 43, 28, 169, 58, 154, 40,
    213, 254, 251, 182, 200, 190, 63, 153, 206, 81, 120, 226, 165)
SJZ_DEFINE_ROLLING_STRING(
    SJZHUDStopNotify, 111,
    179, 21, 152, 39, 221, 38, 69, 214, 79, 62, 95, 31,
    63, 62, 115, 94, 133, 7, 3, 98, 98, 235, 147)
SJZ_DEFINE_ROLLING_STRING(
    SJZHUDShowNotify, 148,
    62, 192, 127, 96, 8, 203, 134, 125, 122, 179, 224, 128,
    66, 139, 240, 181, 152, 114, 228, 165, 43, 54, 215)
SJZ_DEFINE_ROLLING_STRING(
    SJZHUDHideNotify, 185,
    137, 139, 66, 189, 123, 124, 203, 24, 165, 72, 5, 5,
    81, 20, 117, 232, 111, 169, 73, 243, 25, 74, 56)
SJZ_DEFINE_ROLLING_STRING(
    SJZHUDRenderNotify, 222,
    20, 118, 33, 246, 166, 33, 12, 135, 208, 221, 166, 142,
    100, 97, 10, 79, 98, 228, 42, 18, 248, 109, 126, 207, 201)
SJZ_DEFINE_ROLLING_STRING(
    SJZMemorystatusControlSymbol, 17,
    111, 217, 170, 132, 66, 167, 14, 161, 143, 100, 182, 188,
    99, 49, 246, 183, 110, 214, 144, 159)
SJZ_DEFINE_ROLLING_STRING(
    SJZAssertionServicesPath, 53,
    105, 115, 50, 252, 128, 167, 236, 214, 126, 29, 37, 1,
    97, 68, 228, 210, 14, 122, 234, 225, 45, 158, 156, 7,
    184, 189, 146, 158, 175, 177, 231, 174, 5, 223, 250, 236,
    215, 119, 3, 253, 11, 43, 217, 208, 213, 244, 251, 228,
    237, 189, 128, 137, 154, 72, 136, 188, 159, 219, 0, 121,
    227, 1, 196, 38, 213, 165, 89, 219, 61, 13, 15, 74,
    247, 102, 81, 250, 3, 179, 14)
SJZ_DEFINE_ROLLING_STRING(
    SJZProcessAssertionClassName, 89,
    200, 207, 156, 99, 202, 201, 230, 120, 5, 171,
    138, 100, 183, 127, 211, 85, 203, 3, 105)
SJZ_DEFINE_ROLLING_STRING(
    SJZProcessAssertionInitializerName, 127,
    9, 228, 236, 109, 25, 5, 143, 171, 156, 23, 69, 71,
    188, 12, 246, 32, 11, 72, 207, 68, 199, 231, 28, 101,
    94, 168, 216, 104, 215, 50, 248, 102, 228, 50, 189, 72,
    144, 216, 135, 54, 142, 20)
SJZ_DEFINE_ROLLING_STRING(
    SJZHostKeepAliveName, 193,
    96, 25, 153, 239, 9, 227, 200, 165, 118, 175, 128,
    11, 76, 105, 172, 236, 58, 53, 67, 202, 206, 211)
