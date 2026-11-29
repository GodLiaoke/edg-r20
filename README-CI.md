# EDG · R20 构建说明（GitHub Actions）

`EDG-R20.ipa` 在 GitHub 托管的 macOS runner 上打包，产物走 R20 transport 身份
（app 名 `EDG` / bundle `com.edg.dfm` / 可执行 `EDGRuntime`）。

## 触发

- 手动：Actions → `sakura-r20-ipa` → Run workflow
- 推送：`main` 分支（只改 `*.md` / `.gitignore` 不触发）

## 构建链

```text
Tools/ci_preflight.py                    源树必需要件检查（47 项）
Tools/prepare_dependencies.py            下载官方 Dopamine 3.0.12 IPA（SHA256 校验）
  ├─ 抽 libjailbreak/libchoma/libxpf/basebin.tar/basebin.tc/bootstrap_*.tar.zst/*.deb
  ├─ 生成 BaseBin/.include（libjailbreak / choma / xpf 头）
  └─ Tools/build_memory_runtime.py       重建打过 proc_vwritebuf 修复的 libjailbreak
Tools/ci_preflight.py --after-deps       暂存产物检查（12 项）
make -C BaseBin/libroothider -B          重建定制 libroothider（sakura_policy.h 生效）
xcodebuild -scheme Dopamine ...          Release / arm64 / iPhoneOS SDK
  兜底拷贝                                exploit framework / palera1n / 4 个 dylib / *.deb
Tools/macho_auth_hash.py                 计算客户端认的 __TEXT 归一化 SHA-256
POST /v1/admin/build                     把该摘要登记为 active build（需 secret）
Tools/package_ipa.py                     transport 改名 + Mach-O 链接修复 + ldid 签名
```

产物：`dist/EDG-R20.ipa` + `dist/SHA256SUMS.txt`；失败时 `sakura-r20-diagnostics`
（xcodebuild 日志 + 未签名 `.app`）。

## 授权服务对接

| 项 | 值 |
|---|---|
| 端点 | `https://ios.ouovo.cc/v1/{status,activate,hud/grant,hud/authorize,hud/heartbeat}` |
| 应用 ID | `com.edg.dfm`（服务端 `AUTH_APP_ID`、MySQL `apps.app_id=dfm-edg`） |
| Build / 版本 | `346` / `3.3.16`（客户端字符串表与服务端 claims 必须一致，`aud=esp-ds-v346`） |
| 卡密来源 | MySQL `cards`，`category=edg`、`code` 形如 `EDG-XXXX-XXXX-XXXX` |
| CDN 白名单头 | `X-EG-ed84fa2c: n7zuy6yCVJs5MG2zPA07zyFO`（客户端已带；默认防护关闭时不校验） |
| 响应签名 | ES256，公钥/`kid` 编译进客户端字符串表（`SigningPublicKeyBase64` / `SigningKeyID`） |
| 证书 pin | `0b9e00f50950d94a34fdd9c62651c8828880ae624ddfd177c2e4817309990ada`（源站与 CDN 边缘一致） |

卡密首次激活时由 `authserver/mysql_bridge.py` 从 MySQL 镜像进本地 SQLite
`licenses`（同一 peppered hash），因此发卡仍只在 PHP 后台做一次。

## 需要的仓库 Secret

| 名称 | 用途 | 缺失时 |
|---|---|---|
| `EDG_ADMIN_TOKEN` | 调 `/v1/admin/build` 登记本次构建摘要 | 构建仍成功，只在 Step Summary 打印摘要，客户端激活会得到 `BUILD_REJECTED` |

## 与作者本机构建的区别

作者用 **Hikari LLVM 20.1.5 + DeClang/OLLVM** 双层混淆（`Tools/build_hikari20_ipa.sh`
会强制校验编译器指纹与 `profile=selective-core-hikari20`）。Hikari 是私有工具链，
公开 runner 上不可得，因此本流水线走**标准 Apple clang**：

- 目标、源码、transport 改名、签名、摘要登记流程一致；
- **没有控制流混淆与常量加密**，授权单元（`Protection/*`、`SDAuthProtectedCore.c`）为明文编译；
- 授权协议常量仍然走 `SDAuthProtectedCore.c` 的 XOR 流 + FNV 标签表，可用
  `Tools/sd_auth_strings.py dump` 查看/改写。

## 已知失败点

| 现象 | 原因 | 处理 |
|---|---|---|
| `PREFLIGHT FAIL` | 源树缺文件 | 按清单补回 |
| `Dependencies SHA256 mismatch` | 上游 release 资源变化 | `python3 Tools/prepare_dependencies.py <本地 3.0.12 ipa>` |
| `expected app bundle missing: …/EDGRuntime.app` | `EXECUTABLE_NAME` 被改回 SakuraRuntime | 确认 pbxproj 里 `"EXECUTABLE_NAME" = "EDGRuntime"` |
| 客户端 `BUILD_REJECTED` | 服务端没有本次摘要的 active build | 看构建 Step Summary 的 `binary_digest`，核对 `/v1/admin/build` 是否 200 |
| 客户端 `PIN` | 服务器证书换签 | 重新取叶子 SHA-256 并用 `Tools/sd_auth_strings.py set 10 <new>` 更新 |
| 客户端 `ENDPOINT` | Origin/端口不匹配 | Origin 必须带 `:443`，PortText 必须 `443` |
| `blocked transport names remain: …` | 资源未在 `sanitize_transport_app.py` 改名 | 补 `RESOURCE_RENAMES` |
| `embedded application identifier does not match` | entitlements 未重签 | 检查 `Dopamine.entitlements` 的 `application-identifier` |

## 仓库体积

源码约 160 MB；`*.ipa`、`Build/`、`dist/` 已忽略；`bootstrap_*.tar.zst` 由
`prepare_dependencies.py` 从官方 IPA 抽出后进 app，不进仓库。