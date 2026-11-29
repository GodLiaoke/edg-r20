#pragma once
#include <stdbool.h>

typedef enum {
    DOSakuraRouteKeep,
    DOSakuraRouteWelcome,
    DOSakuraRouteOverlay
} DOSakuraRoute;

// A running operation owns its screen until finalization/error. Otherwise,
// the current service response is the only authority, never a historical flag.
static inline DOSakuraRoute DOSakuraResolveRoute(bool currentJailbreak,
                                                bool operationInFlight,
                                                bool hasScreen,
                                                bool showingOverlay) {
    if (operationInFlight) return DOSakuraRouteKeep;
    if (currentJailbreak) return showingOverlay ? DOSakuraRouteKeep : DOSakuraRouteOverlay;
    return (!hasScreen || showingOverlay) ? DOSakuraRouteWelcome : DOSakuraRouteKeep;
}
