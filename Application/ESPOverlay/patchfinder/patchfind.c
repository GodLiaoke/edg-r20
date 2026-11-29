//
//  patchfind.c
//  TrollInstallerX
//
//  Created by Alfie on 22/03/2024.
//

#include "patchfind.h"
#include <dlfcn.h>
#include <fcntl.h>
#include <stdbool.h>
#include <sys/stat.h>
#include <time.h>
#include <sys/mman.h>
#include <unistd.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>

#include <libjailbreak/info.h>
#include <libjailbreak/translation.h>
#include "ESP/Kernel/DSMemory.h"

xpc_object_t _systemInfoXdict;

// KFD may retry a different PUAF flavor after the primitive itself fails.
// The offsets describe the running kernel, not the PUAF flavor, therefore a
// completed dictionary can be reused for the rest of this HUD process.  This
// also prevents a second full XPF parse from racing a just-failed primitive.
static bool gKernelInfoReady;
static char gKernelInfoPath[PATH_MAX];

// XPF is loaded only for selector-4/Relaxin after the OS route is known.
// Keeping these calls behind dlsym prevents iOS 15 from eagerly loading the
// arm64(e) XPF image (whose deployment minimum is iOS 16.5) at process start.
typedef int (*XPFStartFn)(const char *);
typedef bool (*XPFSetSupportedFn)(const char *);
typedef xpc_object_t (*XPFConstructDictionaryFn)(const char *sets[]);
typedef const char *(*XPFGetErrorFn)(void);
typedef void (*XPFStopFn)(void);

typedef struct {
    XPFStartFn start;
    XPFSetSupportedFn isSupported;
    XPFConstructDictionaryFn constructDictionary;
    XPFGetErrorFn getError;
    XPFStopFn stop;
    XPF *state;
} XPFAPI;

static XPFAPI resolve_xpf_api(void) {
    XPFAPI api = {0};
    api.start = (XPFStartFn)dlsym(RTLD_DEFAULT, "xpf_start_with_kernel_path");
    api.isSupported = (XPFSetSupportedFn)dlsym(RTLD_DEFAULT, "xpf_set_is_supported");
    api.constructDictionary =
        (XPFConstructDictionaryFn)dlsym(RTLD_DEFAULT, "xpf_construct_offset_dictionary");
    api.getError = (XPFGetErrorFn)dlsym(RTLD_DEFAULT, "xpf_get_error");
    api.stop = (XPFStopFn)dlsym(RTLD_DEFAULT, "xpf_stop");
    api.state = (XPF *)dlsym(RTLD_DEFAULT, "gXPF");
    return api;
}

static bool kernelcache_path_is_readable(const char *kernelPath) {
    if (!kernelPath || kernelPath[0] == '\0') return false;

    int fd = open(kernelPath, O_RDONLY);
    if (fd < 0) return false;

    struct stat info = {0};
    const bool valid = fstat(fd, &info) == 0 &&
        S_ISREG(info.st_mode) &&
        info.st_size > (1024 * 1024);
    close(fd);
    return valid;
}

bool initialise_kernel_info(const char *kernelPath, bool iOS14) {
    DSDiagnosticsLog("KFD", "patchfind entry iOS14=%d path=%s",
                     iOS14, kernelPath ? kernelPath : "<null>");
    if (!kernelcache_path_is_readable(kernelPath)) {
        DSDiagnosticsLog("KFD", "patchfind kernelcache readability check failed");
        return false;
    }
    if (!iOS14 && gKernelInfoReady &&
        strncmp(gKernelInfoPath, kernelPath, sizeof(gKernelInfoPath)) == 0) {
        DSDiagnosticsLog("KFD", "patchfind reuse completed kernel dictionary");
        return true;
    }
    DSDiagnosticsLog("KFD", "patchfind kernelcache readability check passed");

    if (!iOS14) {
        const XPFAPI xpf = resolve_xpf_api();
        if (!xpf.start || !xpf.isSupported || !xpf.constructDictionary ||
            !xpf.getError || !xpf.stop || !xpf.state) {
            DSDiagnosticsLog("KFD", "patchfind XPF runtime symbols unavailable");
            return false;
        }
        const char *requiredSets[] = {
            // These are the only dynamic XPF groups consumed by the selector-4
            // KFD/translation/PTE/local-proc route.  trustcache, sandbox and
            // devmode are unrelated to HUD reads and must not gate startup.
            "translation", "physmap", "struct", "physrw", "perfkrw", NULL,
        };
        const int startStatus = xpf.start(kernelPath);
        if (startStatus != 0) {
            DSDiagnosticsLog("KFD", "patchfind xpf start failed status=%d error=%s",
                             startStatus, xpf.getError() ? xpf.getError() : "<none>");
            xpf.stop();
            return false;
        }

        for (size_t i = 0; requiredSets[i]; ++i) {
            const bool supported = xpf.isSupported(requiredSets[i]);
            DSDiagnosticsLog("KFD", "patchfind XPF set=%s supported=%d",
                             requiredSets[i], supported ? 1 : 0);
            if (!supported) {
                DSDiagnosticsLog("KFD", "patchfind required XPF set unavailable=%s",
                                 requiredSets[i]);
                xpf.stop();
                return false;
            }
        }

        DSDiagnosticsMarkStep("patchfind.before-construct-offset-dictionary");
        DSDiagnosticsLog("KFD",
                         "patchfind construct enter kernelBase=0x%llx sets=translation,physmap,struct,physrw,perfkrw",
                         (unsigned long long)xpf.state->kernelBase);
        _systemInfoXdict = xpf.constructDictionary(requiredSets);
        DSDiagnosticsMarkStep(_systemInfoXdict
                                  ? "patchfind.after-construct-offset-dictionary-ok"
                                  : "patchfind.after-construct-offset-dictionary-fail");
        if (!_systemInfoXdict) {
            DSDiagnosticsLog("KFD", "patchfind construct failed error=%s",
                             xpf.getError() ? xpf.getError() : "<none>");
            // xpf_stop is mandatory on every path.  Without it, the next
            // landa/physpuppet/smith attempt inherits stale mappings/state.
            xpf.stop();
            return false;
        }

        xpc_dictionary_set_uint64(_systemInfoXdict,
                                  "kernelConstant.staticBase",
                                  xpf.state->kernelBase);
        DSDiagnosticsLog("KFD", "patchfind construct ok fields=%lu",
                         (unsigned long)xpc_dictionary_get_count(_systemInfoXdict));
        xpf.stop();
        DSDiagnosticsLog("KFD", "patchfind dynamic offsets enter dict=%p",
                         (void *)_systemInfoXdict);
        jbinfo_initialize_dynamic_offsets(_systemInfoXdict);
        DSDiagnosticsLog("KFD", "patchfind dynamic offsets complete");
    }
    DSDiagnosticsLog("KFD", "patchfind hardcoded offsets enter");
    jbinfo_initialize_hardcoded_offsets();
    DSDiagnosticsLog("KFD", "patchfind hardcoded offsets complete");
    if (!iOS14) {
        DSDiagnosticsLog("KFD", "patchfind serialized offsets enter");
        _systemInfoXdict = jbinfo_get_serialized();
        DSDiagnosticsLog("KFD", "patchfind serialized offsets dict=%p fields=%lu",
                         (void *)_systemInfoXdict,
                         _systemInfoXdict
                             ? (unsigned long)xpc_dictionary_get_count(_systemInfoXdict) : 0);
        if (_systemInfoXdict) {
            
            xpc_dictionary_apply(_systemInfoXdict, ^bool(const char *key, xpc_object_t value) {
                if (xpc_get_type(value) == XPC_TYPE_UINT64) {
                    if (xpc_uint64_get_value(value)) {
                        
                    }
                }
                return true;
            });
        }
    }
    if (!iOS14) {
        snprintf(gKernelInfoPath, sizeof(gKernelInfoPath), "%s", kernelPath);
        gKernelInfoReady = true;
    }
    DSDiagnosticsMarkStep("patchfind.initialise_kernel_info-complete");
    DSDiagnosticsLog(
        "KFD",
        "patchfind complete proc.fd=0x%llx proc.pid=0x%llx proc.proc_ro=0x%llx pmap.ttep=0x%llx",
        (unsigned long long)koffsetof(proc, fd),
        (unsigned long long)koffsetof(proc, pid),
        (unsigned long long)koffsetof(proc, proc_ro),
        (unsigned long long)koffsetof(pmap, ttep));
    return true;
}
