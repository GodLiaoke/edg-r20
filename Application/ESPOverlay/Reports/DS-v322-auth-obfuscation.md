# DS v322 授权混淆构建记录

## 目标

- 授权协议常量、端点、证书 Pin、公钥和跨进程授权键在客户端采用运行时解码。
- 授权核心使用 DeClang/OLLVM 前端与 Hikari 第二阶段；UIKit、HUD、触摸、DS 读取和 ImGui ABI 单元保留 Apple Clang Release 降级路径。
- 服务器签名私钥和卡密库仅保留在服务端。

## 变更

- `Protection/SDAuthProtectedCore.c/.h`
  - 71 项运行时保护条目；XOR/状态流解码、FNV 标签、自检、缓冲区清零。
  - 端口、卡密长度和时间窗口均在保护核心校验。
- `Sources/SDAuthClient.mm`
  - 端点、路径、JSON 字段、HTTP Header、Pin、公钥和 Keychain 标识改为短生命周期解码。
  - 本地完整性检查先执行保护表自检，再进入授权请求。
- `Sources/LauncherViewController.mm`
  - HUD grant、设备标识和父 PID 的环境键在构造子进程环境时解码。
- `ESPOnlyPureTrollLive.xcodeproj/project.pbxproj`
  - 将保护核心加入 Sources build phase。
- `Scripts/build_obfuscated_ipa.sh`
  - 选择性双层混淆入口；输出编译器审计和 Hikari 日志。
- `Scripts/verify_ipa.sh`
  - 增加授权明文扫描和保护核心接入检查。

## 验证

- `clang -std=c17 -Wall -Wextra -Werror -fsyntax-only Protection/SDAuthProtectedCore.c`：通过。
- 保护核心 host harness：自检、端口、版本、长度边界：通过。
- `build_obfuscated_ipa.sh`：`BUILD SUCCEEDED`。
- `verify_ipa.sh`：`VERIFY_IPA=PASS`。
- 架构：arm64；包大小约 4.99 MB；HUD/DS/触摸/60-90-120 Hz/容器检查均通过。
- 敏感授权明文扫描：通过。

## 发布产物

- IPA：`dist/ESPOnlyPureTrollLive-DS-v322-auth-obfuscated-final3.ipa`
- 授权摘要：`87e0e53214a76d65489983e501dfc419b9a7997ef46606e5aa252bff96dae9b2`
- IPA SHA-256：`057600271a7420c5833c585d6fb97083bbb5fb632891e79259f9f82be0b46c2b`
- 服务端已登记该摘要为 active；中间测试摘要已停用。

## 构建注意

Hikari 的随机化阶段会让每次全新构建产生不同的 Mach-O 授权摘要。发布流程必须先生成 IPA、运行 `verify_ipa.sh`，再将该次输出的摘要登记到 `app_builds`；不要复用其他构建的摘要。
