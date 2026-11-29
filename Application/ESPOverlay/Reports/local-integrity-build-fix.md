# BUILD 诊断修复记录

## 根因

`Scripts/macho_auth_hash.py` 的 `HASH_DOMAIN` 是
`SDAUTH-MACHO-TEXT-SECTIONS-V1\\0`。此前 `SDAuthClient.mm` 只把保护表解码出的
29 个非零字节送入 SHA-256，遗漏尾部 NUL，因此设备运行时摘要与打包脚本/服务登记
摘要始终不同。线上收到的 `622ccd…` 就是该差异产生的运行时摘要，而已登记 IPA
摘要为 `87e0e5…`。

## 修复

- `NormalizedMachOExecutableSHA256` 现在在域字节后显式追加一个 NUL，与 Python
  打包脚本完全一致。
- `LocalIntegrityFailureCode` 将本地预检细分为 `CORE/BUNDLE/BUILD/VERSION/`
  `EXECUTABLE/ENDPOINT/PIN/PUBLIC_KEY/HASH/IMAGE`。
- `activateLicenseCode` 对 `BUILD/VERSION/BUNDLE/EXECUTABLE` 仍发送一次
  `/v1/activate`，让后端记录实际四元组并返回签名诊断；只有核心协议、端点、Pin、
  公钥、摘要或镜像失败才在本地提前结束。
- 即使服务返回签名成功，本地 metadata 诊断仍保持未授权，不进入主页面。

## 验证

普通 Apple Clang Release 构建通过；混淆产物也已重新执行
`build_obfuscated_ipa.sh` 和 `verify_ipa.sh`，结果为 `VERIFY_IPA=PASS`：

- IPA：`dist/ESPOnlyPureTrollLive-DS-v322-auth-buildfix-obfuscated.ipa`
- IPA SHA-256：`1f150f6ca73637398479a0dbad42325161e49e4b05fc6159a00c2e768f6c3377`
- Mach-O 授权摘要：`8cd04920a23d6c2990fbae74bd93ea44e59bc6cbc33097c4d07e507b8e13e03c`

服务构建表须启用最后一项 Mach-O 授权摘要。
