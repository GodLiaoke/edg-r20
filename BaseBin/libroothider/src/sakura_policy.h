#ifndef SAKURA_FORCED_SANDBOX_POLICY_H
#define SAKURA_FORCED_SANDBOX_POLICY_H

#include <stdbool.h>
#include <string.h>

#define SAKURA_FORCED_SANDBOX_BUNDLE_ID "com.tencent.tmgp.dfm"

// Always route this target through RootHide's non-injected spawn path. This
// preserves the stock app sandbox and rejects privileged RootHide IPC even if
// the on-disk configuration is unavailable.
static inline bool sakura_force_native_sandbox(const char *identifier) {
    return identifier &&
        strcmp(identifier, SAKURA_FORCED_SANDBOX_BUNDLE_ID) == 0;
}

#endif
