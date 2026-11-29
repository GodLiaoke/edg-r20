#import "PDSSelector5.h"

#import "DSMemory.h"
#import "Protection/ProtectedStrings.h"

#include <dlfcn.h>
#include <mach/mach.h>
#include <sys/stat.h>
#include <unistd.h>
#include <xpc/xpc.h>

#include <atomic>
#include <cstdio>
#include <cstring>

// Private XPC pipe API used by Dopamine/jbclient and the PDS sample.
// Only used after filesystem jailbreak markers are present. Calling this on a
// random task special-port under pure TrollStore has been observed to hard
// reboot some 16.6.x A15/A16 devices before any useful log is left behind.
extern "C" {
xpc_object_t xpc_pipe_create_from_port(mach_port_t port, uint32_t flags);
int xpc_pipe_routine_with_flags(xpc_object_t pipe,
                                xpc_object_t request,
                                xpc_object_t *reply,
                                uint32_t flags);
}

namespace {

std::atomic<PDSBackendKind> gActiveBackend{PDSBackendNone};

struct ProbeResult {
    bool ok = false;
    bool jailbreakLikely = false;
    const char *route = "none";
    mach_port_t port = MACH_PORT_NULL;
    uint64_t singlePTE = 0;
    size_t sysinfoCount = 0;
    int64_t resultCode = -1;
    char detail[192]{};
};

using JailbreakdPortFn = mach_port_t (*)(void);

// Pure TrollStore does not install a jb XPC service. Only probe XPC when the
// device already looks jailbroken; otherwise selector-4 KFD owns the path.
bool FilesystemLooksJailbroken(void) {
    const char *markers[] = {
        "/var/jb",
        "/var/jb/.installed_dopamine",
        "/var/jb/basebin",
        "/var/LIY",
        "/procursus",
        "/var/LIB",
        "/usr/lib/ellekit/libellekit.dylib",
        "/usr/lib/TweakInject",
        "/var/mobile/Library/Preferences/com.opa334.Dopamine.plist",
    };
    for (const char *path : markers) {
        if (access(path, F_OK) == 0) return true;
    }
    // Root-hide style jbroot directories under /var/containers/Bundle/Application
    // are expensive to scan fully; a shallow check for ".jbroot" is enough.
    // Keep this light to avoid delaying pure-Troll startup.
    return false;
}

xpc_object_t SendJBDomainRequest(mach_port_t port,
                                 uint64_t action,
                                 xpc_object_t extraFields) {
    if (port == MACH_PORT_NULL || !MACH_PORT_VALID(port)) return nullptr;

    xpc_object_t request = xpc_dictionary_create(nullptr, nullptr, 0);
    if (!request) return nullptr;
    xpc_dictionary_set_uint64(request, "jb-domain", 4);
    xpc_dictionary_set_uint64(request, "action", action);
    if (extraFields && xpc_get_type(extraFields) == XPC_TYPE_DICTIONARY) {
        xpc_dictionary_apply(extraFields,
                             ^bool(const char *key, xpc_object_t value) {
                                 xpc_dictionary_set_value(request, key, value);
                                 return true;
                             });
    }

    xpc_object_t pipe = xpc_pipe_create_from_port(port, 0);
    if (!pipe) return nullptr;

    xpc_object_t reply = nullptr;
    const int status =
        xpc_pipe_routine_with_flags(pipe, request, &reply, 0);
    if (status != 0 || !reply) return nullptr;
    return reply;
}

bool FetchSinglePTE(mach_port_t port, uint64_t *outHandle, int64_t *outResult) {
    xpc_object_t extra = xpc_dictionary_create(nullptr, nullptr, 0);
    xpc_dictionary_set_bool(extra, "single-pte", true);
    xpc_object_t reply = SendJBDomainRequest(port, 1, extra);
    if (!reply) return false;
    if (outResult) *outResult = xpc_dictionary_get_int64(reply, "result");
    if (outHandle) {
        *outHandle = xpc_dictionary_get_uint64(reply, "single-pte-asid-ptr");
        if (*outHandle == 0) {
            *outHandle = xpc_dictionary_get_uint64(reply, "single-pte-page-table");
        }
    }
    return xpc_dictionary_get_int64(reply, "result") == 0 &&
           outHandle && *outHandle != 0;
}

bool FetchSysinfo(mach_port_t port,
                  size_t *outCount,
                  int64_t *outResult) {
    xpc_object_t reply = SendJBDomainRequest(port, 3, nullptr);
    if (!reply) return false;
    if (outResult) *outResult = xpc_dictionary_get_int64(reply, "result");
    xpc_object_t nested = xpc_dictionary_get_dictionary(reply, "sysinfo");
    if (!nested) {
        if (xpc_get_type(reply) == XPC_TYPE_DICTIONARY &&
            xpc_dictionary_get_count(reply) > 4) {
            nested = reply;
        }
    }
    if (!nested || xpc_get_type(nested) != XPC_TYPE_DICTIONARY) return false;
    if (outCount) *outCount = xpc_dictionary_get_count(nested);
    return xpc_dictionary_get_int64(reply, "result") == 0 ||
           (outCount && *outCount > 0);
}

void CollectSafePorts(mach_port_t *ports, const char **names, size_t *count, size_t cap) {
    *count = 0;
    auto push = [&](const char *name, mach_port_t port) {
        if (*count >= cap || !MACH_PORT_VALID(port)) return;
        for (size_t i = 0; i < *count; ++i) {
            if (ports[i] == port) return;
        }
        names[*count] = name;
        ports[*count] = port;
        ++(*count);
    };

    // Prefer explicit jailbreakd helper ports when the client is loaded.
    auto trySym = [](const char *sym) -> mach_port_t {
        auto fn = reinterpret_cast<JailbreakdPortFn>(dlsym(RTLD_DEFAULT, sym));
        return fn ? fn() : MACH_PORT_NULL;
    };
    push("helper-fast", trySym("jailbreakdClientPortFastGet"));
    push("helper", trySym("jailbreakdClientPort"));

    // Only after filesystem markers: PDS primary special port 4.
    mach_port_t taskPort = MACH_PORT_NULL;
    if (task_get_special_port(mach_task_self(), 4, &taskPort) == KERN_SUCCESS) {
        push("task-special-4", taskPort);
    }
    // Do NOT probe host special port 16 here. On pure Troll 16.6.x A15/A16 it
    // has been implicated in hard reboots when treated as an XPC pipe.
}

ProbeResult ProbeOnce(void) {
    ProbeResult result{};
    if (getuid() != 0) {
        std::snprintf(result.detail, sizeof(result.detail), "getuid!=0");
        return result;
    }

    result.jailbreakLikely = FilesystemLooksJailbroken();
    if (!result.jailbreakLikely) {
        std::snprintf(result.detail, sizeof(result.detail),
                      "pure-troll: skip XPC (no jbroot markers)");
        return result;
    }

    mach_port_t ports[6] = {};
    const char *names[6] = {};
    size_t count = 0;
    CollectSafePorts(ports, names, &count, 6);
    if (count == 0) {
        std::snprintf(result.detail, sizeof(result.detail),
                      "jb markers present but no usable ports");
        return result;
    }

    for (size_t i = 0; i < count; ++i) {
        uint64_t singlePTE = 0;
        int64_t pteResult = -1;
        const bool pteOK = FetchSinglePTE(ports[i], &singlePTE, &pteResult);

        size_t infoCount = 0;
        int64_t infoResult = -1;
        const bool infoOK = FetchSysinfo(ports[i], &infoCount, &infoResult);
        if (infoOK && infoCount > 0) {
            result.ok = true;
            result.route = names[i];
            result.port = ports[i];
            result.singlePTE = singlePTE;
            result.sysinfoCount = infoCount;
            result.resultCode = infoResult;
            std::snprintf(result.detail,
                          sizeof(result.detail),
                          "route=%s pte=%s pteResult=%lld asid=0x%llx sysinfo=%zu result=%lld",
                          names[i],
                          pteOK ? "ok" : "skip",
                          (long long)pteResult,
                          (unsigned long long)singlePTE,
                          infoCount,
                          (long long)infoResult);
            return result;
        }
    }

    std::snprintf(result.detail, sizeof(result.detail),
                  "jb markers present ports=%zu but no sysinfo", count);
    return result;
}

} // namespace

PDSBackendKind PDSActiveBackend(void) {
    return gActiveBackend.load(std::memory_order_acquire);
}

void PDSSetActiveBackend(PDSBackendKind backend) {
    gActiveBackend.store(backend, std::memory_order_release);
}

NSString *PDSBackendName(PDSBackendKind backend) {
    switch (backend) {
        case PDSBackendSelector4KFD: return SJZ_NSSTR("selector4-kfd");
        case PDSBackendSelector5XPC: return SJZ_NSSTR("selector5-xpc");
        case PDSBackendRelaxinDS:     return SJZ_NSSTR("relaxin-ds");
        case PDSBackendNone:         return SJZ_NSSTR("none");
    }
    return SJZ_NSSTR("none");
}

BOOL PDSSelector5ServiceAvailable(void) {
    return ProbeOnce().ok ? YES : NO;
}

NSString *PDSSelector5ProbeSummary(void) {
    const ProbeResult probe = ProbeOnce();
    return [NSString stringWithFormat:SJZ_NSSTR("uid=%d jb=%d ok=%d %s"),
            getuid(),
            probe.jailbreakLikely ? 1 : 0,
            probe.ok ? 1 : 0,
            probe.detail];
}

BOOL PDSSelector5TryInitialize(void) {
    DSDiagnosticsLog("selector5", "probe %s",
                     PDSSelector5ProbeSummary().UTF8String ?: "");

    if (getuid() != 0) {
        DSDiagnosticsLog("selector5", "reject: not root");
        return NO;
    }

    const ProbeResult probe = ProbeOnce();
    if (!probe.jailbreakLikely) {
        DSDiagnosticsLog("selector5",
                         "skip on pure TrollStore (no jailbreak markers)");
        return NO;
    }
    if (!probe.ok) {
        DSDiagnosticsLog("selector5", "service unavailable (%s)", probe.detail);
        return NO;
    }
    DSDiagnosticsLog("selector5",
                     "native XPC ok route=%s sysinfoKeys=%zu singlePTE=0x%llx",
                     probe.route,
                     probe.sysinfoCount,
                     (unsigned long long)probe.singlePTE);

    if (!DSMemoryTrySelector5XPC()) {
        DSDiagnosticsLog("selector5", "jbclient/physrw bootstrap failed after XPC probe");
        return NO;
    }

    if (!DSMemoryIsReady() || !DSMemoryUsingSelector5Backend()) {
        DSDiagnosticsLog("selector5", "reader not ready after jbclient init");
        return NO;
    }

    PDSSetActiveBackend(PDSBackendSelector5XPC);
    DSDiagnosticsLog("selector5",
                     "ready backend=%s memoryReady=1 s5=1",
                     PDSBackendName(PDSBackendSelector5XPC).UTF8String);
    return YES;
}
