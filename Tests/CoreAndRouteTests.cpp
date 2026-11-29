#include "DOPMemoryCore.h"
#include "DOSakuraRoute.h"
#include <cassert>
#include <cstdio>
#include <limits>

int main() {
    using namespace dopmemory;
    unsigned char data[16];
    bool called = false;
    auto good = [&](uint64_t, void *p, size_t n) { called = true; memset(p, 0x5a, n); return 0; };
    memset(data, 0xff, sizeof(data));
    assert(ReadChecked(MinimumAddress - 1, data, sizeof(data), good) == EFAULT && !called);
    for (auto b : data) assert(b == 0);
    assert(ReadChecked(MaximumAddress, data, sizeof(data), good) == EFAULT && !called);
    assert(ReadChecked(MinimumAddress, nullptr, 4, good) == EINVAL && !called);
    assert(ReadChecked(MinimumAddress, data, MaximumTransfer + 1, good) == EINVAL && !called);
    assert(ReadChecked(MinimumAddress, data, 0, good) == 0 && !called);
    assert(ReadChecked(MinimumAddress, data, sizeof(data), good) == 0 && called);
    for (auto b : data) assert(b == 0x5a);
    assert(ReadChecked(MinimumAddress, data, sizeof(data), [](uint64_t, void *p, size_t) {
        memset(p, 0xab, 8); return EIO;
    }) == EIO);
    for (auto b : data) assert(b == 0);
    assert(ValidRange(MaximumAddress, 1));
    assert(!ValidRange(std::numeric_limits<uint64_t>::max(), 2));
    puts("MEMORY PASS: invalid ranges rejected; failed partial reads cleared; valid reads preserved");
    // First install / full reboot; current service false regardless of prior success.
    assert(DOSakuraResolveRoute(false, false, false, false) == DOSakuraRouteWelcome);
    // Close and reopen IPA in a jailbroken boot.
    assert(DOSakuraResolveRoute(true, false, false, false) == DOSakuraRouteOverlay);
    // Existing control screen remains stable; expired runtime returns to welcome.
    assert(DOSakuraResolveRoute(true, false, true, true) == DOSakuraRouteKeep);
    assert(DOSakuraResolveRoute(false, false, true, true) == DOSakuraRouteWelcome);
    // Service can become available before finalization: never interrupt progress UI.
    assert(DOSakuraResolveRoute(true, true, true, false) == DOSakuraRouteKeep);
    assert(DOSakuraResolveRoute(false, true, true, false) == DOSakuraRouteKeep);
    assert(DOSakuraResolveRoute(true, false, true, false) == DOSakuraRouteOverlay);
    puts("ROUTE PASS: cold boot, reopen, lost service, in-flight finalization, completed transition");
}
