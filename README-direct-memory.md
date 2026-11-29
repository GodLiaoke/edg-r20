# 樱 — HUD 本进程读写

数据路径：HUD 内部读线程 → DSTargetRead → 本帧页表根 → vreadbuf → vtophys → physreadbuf → HUD 进程内物理映射 memcpy。启动时 XPC 交接能力，逐次读取不走 XPC。后台读线程与 Metal 显示线程属于同一 HUD 进程，完成的 ImGui 快照只在这些线程间共享。

读取按帧校验 PID、启动时间和 task/map/pmap/ttep。帧内保留 PID 与页表根检查，并逐次遍历实时页表；不缓存 VA→PA。帧外读取和每次写入重新校验完整上下文。proc_find 没有内核引用计数，检查并不等于固定目标地址空间：目标退出或并发重映射仍可能与物理访问竞争，须在真机验证。失败读取清空整个输出；跨页写入可能部分完成，调用方必须检查返回值。

显示线程查询 ready/attached/generation 采用原子值，避免等待附加或扫描操作；重置后丢弃旧代次快照。60/90/120Hz 菜单、ImGui/Metal、现有菜单和渲染设置保留；坐标解密实现、接口和依赖已移除。设置页展示队列等待、采样加构建耗时、采样到显示的年龄；每 64 次读取抽样一次锁等待和调用耗时，均值为进程累计抽样值，失败数也是进程累计值。它们不是屏幕端到端延迟或设备性能承诺。

## 构建

在 Dopamine-ESP-uedump 目录执行，需要 Xcode、Python 3、可在宿主机运行的 ldid。现有工作区的 ldid 位于 ../Tools/ldid；其他环境通过 SAKURA_LDID 指定。

```sh
export SAKURA_LDID=/absolute/path/to/ldid
python3 Tools/prepare_dependencies.py /absolute/path/to/Dopamine-3.0.12-upstream.ipa
xcodebuild -project Application/Dopamine.xcodeproj -scheme Dopamine \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath ../Dopamine-ESP-delivery/uedump-build \
  ARCHS=arm64 IPHONEOS_DEPLOYMENT_TARGET=15.0 CODE_SIGNING_ALLOWED=NO build
python3 Tools/package_ipa.py \
  ../Dopamine-ESP-delivery/uedump-build/Build/Products/Release-iphoneos/Dopamine.app \
  ../Dopamine-ESP-delivery/uedump-latest/樱.ipa
```

先创建输出目录。prepare_dependencies.py 校验官方 IPA SHA256，暂存依赖后自动从本地修正源码重新构建 arm64/arm64e libjailbreak，避免官方预编译库覆盖修复。只更新内存库可执行 `python3 Tools/build_memory_runtime.py`。

本次修复 HUD 附带库的 proc_vwritebuf 自递归分支；HUD 自检与写入直接调用 vwritebuf。越狱安装用 basebin.tar/basebin.tc 保留官方原件。没有更改内核利用链或扩大设备/系统版本支持范围。

## 验证

```sh
python3 Tools/run_direct_memory_tests.py
python3 Tools/run_direct_memory_tests.py --tsan
python3 Tools/verify_integration.py ../Dopamine-ESP-delivery/uedump-build/Build/Products/Release-iphoneos/Dopamine.app
```

主机测试从生产源文件提取函数体，替换内核/系统依赖，实际编译运行：4K/16K 非连续三页读写与恢复、失败清零、PID 复用、代次失效、地址空间变化、并发读取、reset 等待和显示状态无锁查询。ASan/UBSan 与 TSan 分开运行。它们不证明实际内核偏移、设备跨进程读写、目标字段的运行时语义或流畅度。

设备验收需要当前支持且成功越狱的设备：观察自检 read/write/restore、目标识别、悬浮绘制与触摸，重启目标进程验证重附加，并在 60/90/120Hz 各档记录队列/构建/年龄与失败数。完整重启后仍需重新越狱；应用退出后同次开机再次打开按当前服务状态进入悬浮控制。

## 当前数据源

权威输入为 `/Users/caibai/Downloads/DeltaForce_UEDump-1` 的五个文件。`Config/DeltaForceDumpManifest.json` 记录成员 SHA256、字段宽度和来源；207 个绑定统一生成，不混用旧 ZIP。

```sh
python3 Tools/import_uedump.py /Users/caibai/Downloads/DeltaForce_UEDump-1
python3 Tools/import_uedump.py /Users/caibai/Downloads/DeltaForce_UEDump-1 --check
python3 Tools/run_uedump_tests.py
```

GWorld 使用模块基址加 RVA `0x178B44E0`，并校验 World→PersistentLevel→OwningWorld；校验失败再尝试 Engine→GameViewport→World。Names/Engine 等地址同样从 dump 的静态 VM 地址减去 `0x100000000`，避免重复加映像基址。

相机、人物、骨骼缓存、队伍、血量、装备、武器、物资和容器读取使用生成字段；HeroID 按 int64 读取。运行时类识别使用类名及继承链，不把 Objects.txt 中单次导出的序号当作稳定类型标识。目标代次变化会失效相关缓存。

目录版仍未反射原生 ULevel::Actors 与 ComponentToWorld。Actors 由有限范围内的数组头与对象归属校验定位；坐标以 RelativeLocation/Rotation/Scale 沿父组件合成，假设父子使用相对变换。Socket 附着、循环/过深附着、加密标记和无效坐标会跳过。bAbsolute* 位掩码在 dump 中仍为零，绝对变换语义未验证；其他单字节布尔状态暂按整字节非零处理，也需真机核实。

物品名称、价格、稀有度与装备分类采用现有本地表；该目录不含新表数据。主机测试与构建通过不代表游戏内全部绘制功能已验收。
