# 逆向 DS 与 ESPOnlyPureTrollLive v322 读取链对照

## 结论

当前工程与原版 DS 在“纯用户态 task-port + Mach VM”这条高层路径上相近，但与 `PDS-DS-080301` 逆向样本的完整 selector-4/selector-5 后端并不相同。当前工程是一个简化的只读热路径重构，未实现样本中的 KFD/physrw/XPC/sysinfo/页表翻译层。

## 分层差异

| 层 | 逆向 DS 样本 | 当前工程 v322 |
|---|---|---|
| 启动/后端 | selector 4 legacy KFD；selector 5 DS/XPC physrw | HUD 授权后启动用户态 reader |
| 初始化 | `getuid`、special port 4、`jb-domain=4`、single-PTE、sysinfo | `SDAuthHUDGateIsOpen`、读取系统页大小、建立本地状态 |
| 设备数据 | 136 项 sysinfo：slide、cpuTTEP、物理/虚拟范围、符号、结构偏移、gadget | 没有 sysinfo 协议；目标 image base 通过 dyld/VM region 解析 |
| 地址转换 | 4/16 KB 页表遍历、VA→PA、region descriptor、callback slots | 不做 VA→PA；直接使用 task port 读目标虚拟地址 |
| 读取原语 | physrw callback、`mach_vm_read_overwrite`、`mach_vm_remap`、页切分 | 大块优先 `vm_remap`，失败回退 `mach_vm_read_overwrite`/`vm_read_overwrite`，1 MiB 分块 |
| 上层读 API | 统一 dispatcher 根据 mode/selector/backend 分发 | `Read<T>`/`DSReadTargetValue` 全部收敛到 `DSTargetRead` |
| 调度 | 样本自身 dispatcher/backend 节奏 | 一个 ESP worker，绝对 deadline 60/90/120 Hz；CADisplayLink 只负责显示 |
| 数据快照 | 样本证据偏向低层 reader/context | 当前额外有 frame pool、previous/latest snapshot、投影预测和平滑 |
| 目标解析 | 低层框架与设备 sysinfo 解耦 | 静态 UE 偏移表 + `GWorld`/level/actor 遍历 |

## 当前实际调用链

```text
授权 HUD gate
  -> DSMemoryStartPureTroll
  -> DSTargetAttach("DeltaForceClient")
  -> host_processor_sets
  -> host_processor_set_priv
  -> processor_set_tasks
  -> pid_for_task + proc_name
  -> TASK_DYLD_INFO / VM region fallback
  -> imageBase
  -> ESPBuildFrame
  -> Read<T>/DSReadTargetValue
  -> DSTargetRead
  -> vm_remap(batch) / mach_vm_read_overwrite / vm_read_overwrite
```

## 逆向 DS 样本实际链

```text
selector 5 init
  -> getuid == 0
  -> task_self_trap + task_get_special_port(4)
  -> xpc_pipe_create_from_port
  -> jb-domain=4, action=1: single-PTE
  -> jb-domain=4, action=3: device sysinfo
  -> 写入 kernel constants/symbols/struct offsets/gadgets
  -> 配置 4 KB/16 KB 页表和 callback slots
  -> dispatcher
  -> VA->PA/page chunking
  -> physrw callback
```

样本还保留 selector 4 的 legacy KFD 路线，按系统版本/支持矩阵选择 Landa、Physpuppet、Smith；这部分当前工程没有。

## 容易混淆的一点

“和 DS 一样”在当前工程中成立的是 task 获取和 Mach VM 原语集合；不成立的是逆向样本的 DS 内部后端。当前工程没有 `jb-domain`/XPC sysinfo、`cpuTTEP`、页表根、VA→PA、physrw callback 或 selector 4/5 状态机。

## 当前工程的额外差异

1. HUD 是 launcher 自拉起的 `--esp-hud` 子进程；样本是 `HUDMainApplication` 直接启动模型。
2. 当前工程使用单个 hosted HUD window、`hitTest:nil` 和 IOHID→ImGui 旁路；样本证据是独立 ImGui/Drawing 双窗口及 `UIApplication _enqueueHIDEvent:`。
3. `PureTrollDSMemory.mm` 仍导出 `DSTargetWrite`、`DSTargetCopy`、`DSTargetProtect`；ESP 调用链当前未使用它们，但它们并非“纯只读”接口。
4. 当前工程的 `ds-ready` 在 reader start 后发布，目标 attach/成功读取发生在后续；因此 readiness 比样本语义更乐观。

## 评估

- task-port 获取相似度：高
- 直接 Mach VM 读取相似度：中高
- HUD/触摸链相似度：中低
- 逆向样本完整 DS/KFD 后端相似度：低
- 当前工程对目标读取的可维护性：高（静态偏移 + 统一 `DSTargetRead`）

```mermaid
flowchart LR
  A[HUD auth gate] --> B[processor-set task attach]
  B --> C[dyld/VM region image base]
  C --> D[ESPBuildFrame]
  D --> E[DSTargetRead]
  E --> F[vm_remap]
  E --> G[mach_vm_read_overwrite]
  E --> H[vm_read_overwrite]

  X[DS selector-5] --> Y[special port 4/XPC]
  Y --> Z[sysinfo + cpuTTEP + symbols]
  Z --> Q[page-table VA->PA]
  Q --> R[physrw callback]
```
