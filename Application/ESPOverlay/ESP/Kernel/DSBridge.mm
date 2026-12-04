//
//  DSBridge.mm
//  EDG / ESPOverlay
//
//  DarkSword 免越狱后端。提供和 jbclient 完全相同的一组原语，
//  实现方式是直接把 ds_kreadbuf / ds_kwritebuf 装进 gPrimitives。
//
//  为什么这样做而不是自己写一套 kread64：
//    DopamineMemory.mm 里的 kread64/kwrite64/kread_ptr 全部走 gPrimitives，
//    所以只要把 gPrimitives 的两个函数指针换掉，上层一行都不用改，
//    越狱/免越狱共用同一份读写代码路径（也就共用同一份 bug 修复）。
//

#include "DSBridge.h"

#include <atomic>
#include <cstring>

#import <Foundation/Foundation.h>

extern "C" {
#include <libjailbreak/primitives.h>

// DarkSword 链的 C 接口（ESP/Kernel/DS/darksword.h）
int  ds_run(void);
bool ds_is_ready(void);
bool ds_isvalid(uint64_t addr);
void ds_kreadbuf(uint64_t addr, void *buf, uint64_t len);
void ds_kwritebuf(uint64_t addr, const void *buf, uint64_t len);
}

namespace {

std::atomic<bool> gInstalled{false};
const char *gLastError = "not started";

// 内核地址形态检查：DS 的 ds_isvalid 会拒掉明显不是内核态的值，
// 但我们在桥里再挡一次，避免把坏地址喂进 exploit 的读写通道。
// iOS 内核虚拟地址一律在 0xffff_0000_0000_0000 以上（T1SZ/KASLR 都落在这之上），
// 用户态指针（含 shared cache 的 0x0000_0001...）必须拒绝。
inline bool LooksLikeKernelVa(uint64_t addr)
{
    return addr >= 0xffff000000000000ULL;
}

int BridgeKRead(uint64_t kaddr, void *output, size_t size)
{
    if (!output || size == 0) return -1;
    if (!ds_is_ready()) { gLastError = "ds not ready"; return -1; }
    if (!LooksLikeKernelVa(kaddr) || !ds_isvalid(kaddr)) {
        gLastError = "bad kernel va";
        return -1;
    }
    ds_kreadbuf(kaddr, output, (uint64_t)size);
    return 0;
}

int BridgeKWrite(uint64_t kaddr, const void *input, size_t size)
{
    if (!input || size == 0) return -1;
    if (!ds_is_ready()) { gLastError = "ds not ready"; return -1; }
    if (!LooksLikeKernelVa(kaddr) || !ds_isvalid(kaddr)) {
        gLastError = "bad kernel va";
        return -1;
    }
    ds_kwritebuf(kaddr, input, (uint64_t)size);
    return 0;
}

} // namespace

// darksword.m 里把它声明成 weak：Aurorion 用 JFCore 装"早期安全读"钩子，
// EDG 没有 JFCore，所以这里给出明确的"不启用"。不写这个桩的话，
// 即使声明了 weak，ld64 在没有 -undefined dynamic_lookup 时仍会报未定义。
extern "C" bool jf_early_install_safe_reader(void)
{
    return false;
}

extern "C" bool DSBridgeRun(void)
{
    if (ds_is_ready()) {
        gLastError = "";
        return true;
    }

    // ds_run 自身带 offsets 解析与 kernelcache 获取，不需要外部喂参数。
    const int rc = ds_run();
    if (rc != 0 || !ds_is_ready()) {
        gLastError = "ds_run failed";
        NSLog(@"[EDG] DarkSword run failed rc=%d ready=%d", rc, (int)ds_is_ready());
        return false;
    }
    gLastError = "";
    return true;
}

extern "C" bool DSBridgeReady(void)
{
    return ds_is_ready();
}

extern "C" void DSBridgeInstallPrimitives(void)
{
    // 只在 DS 真正 ready 之后覆盖，避免把还在用越狱通道的进程打断。
    if (!ds_is_ready()) {
        gLastError = "install before ready";
        return;
    }

    // 关键：先把旧通道清干净再装新的。
    // kreadbuf 的 else 分支是「physreadbuf && vtophys」，如果这两个还留着
    // 越狱侧的函数指针，任何一次 kreadbuf 失败都会悄悄走到旧的物理读路径，
    // 和 DS 的通道抢同一块内核内存。所以四个指针要么全换、要么全清。
    gPrimitives.kreadbuf     = BridgeKRead;
    gPrimitives.kwritebuf    = BridgeKWrite;
    gPrimitives.physreadbuf  = NULL;
    gPrimitives.physwritebuf = NULL;
    gPrimitives.vtophys      = NULL;

    gInstalled.store(true, std::memory_order_release);
    gLastError = "";
}

extern "C" bool DSBridgePrimitivesInstalled(void)
{
    return gInstalled.load(std::memory_order_acquire);
}

extern "C" const char *DSBridgeLastError(void)
{
    return gLastError ? gLastError : "unknown";
}

extern "C" void DSBridgeReset(void)
{
    // 只复位我们自己的状态；gPrimitives 留给上层重新决定用哪条通道。
    gInstalled.store(false, std::memory_order_release);
    gLastError = "reset";
}
