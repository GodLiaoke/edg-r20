# CI 构建说明（GitHub Actions）

本仓库把 `SakuraRuntime-3.3.16.ipa` 的**打包链**放在 Actions 上跑，输出
`樱-R20-Transport.ipa`（R20 transport 身份，ad-hoc 签名）。

## 触发

- 手动：Actions → `sakura-r20-ipa` → Run workflow
- 推送：`main` 分支推送且未只改 `*.md` / `.gitignore`

## 构建链

```text
Tools/ci_preflight.py                    源树必需要件检查（47 项）
Tools/prepare_dependencies.py            下载官方 Dopamine 3.0.12 IPA（SHA256 校验）
  ├─ 抽 libjailbreak/libchoma/libxpf/basebin.tar/basebin.tc/bootstrap_*.tar.zst/*.deb
  ├─ 生成 BaseBin/.include（libjailbreak / choma / xpf 头）
  └─ Tools/build_memory_runtime.py       重建打过 proc_vwritebuf 修复的 libjailbreak
Tools/ci_preflight.py --after-deps       暂存产物检查（12 项）
make -C BaseBin/libroothider -B          重建定制 libroothider（sakura_policy.h 生效）
xcodebuild -target Dopamine ...          Release / arm64 / iPhoneOS SDK
  兜底拷贝                                exploit framework / palera1n / 4 个 dylib / *.deb
Tools/package_ipa.py                     transport 改名 + Mach-O 链接修复 + ldid 签名
```

产物：

- `dist/樱-R20-Transport.ipa`
- `dist/SHA256SUMS.txt`
- 失败时 `sakura-r20-diagnostics`（xcodebuild 日志 + 未签名 .app）

## 与作者本机构建的区别

作者用的是 **Hikari LLVM 20.1.5（clang 20.1.5）+ DeClang/OLLVM** 双层混淆
（`Tools/build_hikari20_ipa.sh` 会强制校验编译器指纹 `dfb9a486…` 与
`profile=selective-core-hikari20`）。Hikari 是私有工具链，无法放进公开 runner，
因此本 workflow 走**标准 Apple clang**：

- 目标、源码、transport 改名、签名流程一致；
- **没有控制流混淆和常量加密**，授权/保护相关单元（`Protection/*`、
  `SDAuthProtectedCore.c`）为明文编译；
- `SakuraBuild`/版本号仍由 `Tools/sanitize_transport_app.py` 写入
  `sakura-hanabi-roothide-r20-transport` / `3.3.16 (346)`，与 R20 一致。

如需混淆版，只能回到 macOS + Hikari 工具链下跑
`HIKARI20_INCREMENTAL=1 ./Tools/build_hikari20_ipa.sh`。

## 已知失败点与排查

| 现象 | 原因 | 处理 |
|---|---|---|
| `PREFLIGHT FAIL` | 源树缺文件 | 按清单补回；`Exploits/kfd/Exploit/libkfd` 必须是 sakura 的 17 个 .h |
| `Dependencies SHA256 mismatch` | 上游 release 资源被改 | 用 `Tools/prepare_dependencies.py <本地 ipa>` 指定 3.0.12 原件 |
| `ldid: command not found` | Procursus action 未提供 | `brew install ldid` 兜底已内置；`SAKURA_LDID` 会指向 `command -v ldid` |
| `Build input file cannot be found` | 某 target 引用了未提交文件 | 看 `sakura-r20-diagnostics` 里的 `xcodebuild.log` |
| `expected app bundle missing: …/SakuraRuntime.app` | `EXECUTABLE_NAME` 被改回 Dopamine | 确认 pbxproj 里 `"EXECUTABLE_NAME" = "SakuraRuntime"` |
| `blocked transport names remain: …` | 打包后仍出现 dopamine/kfd/basebin 等名字 | 说明有资源未被 `sanitize_transport_app.py` 改名，补 `RESOURCE_RENAMES` |
| `embedded application identifier does not match` | entitlements 的 `application-identifier` 没被 ldid 重签 | 检查 `Application/Dopamine/Dopamine.entitlements` |

## 仓库体积

源码约 200 MB（含 `bootstrap_*.tar.zst` 之外的依赖、`ChOma`/`XPF`/`libjailbreak`
源码、`Application/*` 全量）。`*.ipa` 与 `Build/` 已忽略：

- `bootstrap_*.tar.zst` 被 `Application/Dopamine/Resources/.gitignore` 忽略，
  CI 由 `prepare_dependencies.py` 从官方 IPA 抽出；
- 成品 IPA 只作为 artifact 产出，不进仓库。