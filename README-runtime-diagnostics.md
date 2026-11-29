# 樱 · 诊断 R1

构建标识：`sakura-runtime-20261101-r1`。

本次输入的 DopamineESP.log 记录了 5 次后端 read/write/restore 自检成功和 645 次目标附加。最后同一 PID 746、同一映像基址 0x100734000 每秒重新附加，generation 每次增加 3。旧实现连续 8 帧数据校验失败就重置目标，即使内存读取成功也会重置。主机测试复现：9000 个无效数据帧导致 1125 次重置。

新实现连续失败后最多每秒探测一次目标存活状态和 Mach-O 映像头，仅探测失败才重绑。恢复计数随 HUD 状态保存，不随 GCD 工作线程切换重置。游戏数据校验失败会保留目标连接并记录失败阶段。日志限频：阶段变化最多每秒一次，相同阶段每 5 秒一次。

这解决已复现的反复重绑问题；原始日志没有 World/Actors/相机等阶段信息，因此尚未确认最初不绘制的根因，也未完成设备绘制验收。

## 安装与采集

1. 从多任务界面彻底结束旧「樱」，等悬浮退出后覆盖安装新 IPA。仅点击“关闭悬浮”会隐藏窗口，旧进程仍在。
2. 打开「樱」并开启悬浮。在悬浮菜单「设置」里确认出现 `sakura-runtime-20261101-r1`。未出现就仍在使用旧 HUD。
3. 进入对局并停留约 15 秒，记录「数据：」状态，再导出本次 DopamineESP.log 和 DopamineESP.last-step.txt。

本次应用更新本身不要求重启设备或重新执行越狱。越狱服务若已失效，按启动器检测结果处理。

## 诊断字段

| stage | 含义 |
| --- | --- |
| waiting-target / backend / paused / canvas | 目标、后端、开关或画布尚未就绪 |
| world / level | 世界或关卡指针与归属校验未通过 |
| actors | 对象列表候选、数量或对象归属未通过 |
| controller / camera-manager | 本地控制器或相机对象读取未通过 |
| camera-read | 相机结构读取失败 |
| camera-encrypted | 相机位置字段带加密标记，本帧跳过 |
| camera-invalid | 相机数值校验未通过 |
| no-entities | 本帧未生成绘制顶点，结合筛选计数分析 |
| frame-ready | 已生成绘制顶点，不代表设备显示验收完成 |

每条 `[esp]` 日志包含 PID、映像基址、generation 和该阶段具体值。帧结束计数中的 `health_invalid` 包含血量无效但仍按死亡状态继续处理的对象；`projection_rejected` 包含屏幕范围和包围框校验失败，部分对象可能已生成背敌提示或骨骼顶点。

偏移继续来自 `/Users/caibai/Downloads/DeltaForce_UEDump-1`，207 个绑定保持原值；成员集合 SHA256 为 `2eeae3049de93c313ed187b3a03c60112e88575a06e67e2fe5ef8b7f35df6473`。本次没有恢复坐标解密实现、接口或依赖；越狱权限不会自动解密游戏字段。

## 构建与回滚

在源码目录执行：

```sh
python3 Tools/run_hud_recovery_tests.py
python3 Tools/run_uedump_tests.py
xcodebuild -project Application/Dopamine.xcodeproj -scheme Dopamine \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath ../Dopamine-ESP-delivery/runtime-build \
  ARCHS=arm64 IPHONEOS_DEPLOYMENT_TARGET=15.0 CODE_SIGNING_ALLOWED=NO build
python3 Tools/verify_integration.py ../Dopamine-ESP-delivery/runtime-build/Build/Products/Release-iphoneos/Dopamine.app
python3 Tools/package_ipa.py ../Dopamine-ESP-delivery/runtime-build/Build/Products/Release-iphoneos/Dopamine.app ../Dopamine-ESP-delivery/runtime-diagnostics/樱-诊断R1.ipa
```

打包沿用工作区 `Tools/ldid`；也可通过 `SAKURA_LDID` 指定其绝对路径。当前版本基于既有 Dopamine 核心 3.0.12，此诊断改动不扩展系统支持范围。

交付目录 `runtime-diagnostics/ROLLBACK.sh` 接收源码目录绝对路径，校验后恢复本次修改前的 1509 个文件，并将修改版留在旁边的备份目录。回滚保留最新偏移和解密移除状态，恢复旧重绑逻辑。该脚本仅回滚本地源码，不操作设备安装包。
