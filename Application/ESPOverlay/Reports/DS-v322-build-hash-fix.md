# DS v322 BUILD 诊断与修复

- 日期：2026-08-19
- 现象：输入有效卡密后显示“客户端完整性校验失败 / 诊断：BUILD”。

## 证据

线上 `audit_logs` 显示 `/v1/activate` 已收到请求，旧安装发送的稳定 Mach-O 摘要为：

```text
622ccd80c275df4c6ddb03b049bb373f3c1dab15d178d2e7026e776a87fd47d6
```

这说明诊断来自已验签的服务器 `BUILD_REJECTED` 响应，而不是本地网络未发送。

## 根因

Python 构建摘要脚本把 `SDAUTH-MACHO-TEXT-SECTIONS-V1` 的结尾 `00` 纳入哈希，旧的 Objective-C++ 运行时哈希只使用了解码后的字符串字节，少了这个尾零，导致同一 IPA 的客户端摘要与登记摘要不同。

## 修复

1. `SDAuthClient.mm` 在哈希域后显式追加一个 `00`，与 `macho_auth_hash.py` 对齐。
2. 本地完整性预检拆成 `CORE/BUNDLE/BUILD/VERSION/EXECUTABLE/ENDPOINT/PIN/PUBLIC_KEY/HASH/IMAGE` 诊断码。
3. `BUILD/VERSION/BUNDLE/EXECUTABLE` 元数据类失败仍发送一次 `/v1/activate`，让后端记录实际四元组；服务器签名成功也不会绕过本地 gate。
4. 后端构建登记改为同一 `app_id/version/build` 原子轮换，旧摘要停用，仅当前摘要 active；重新选择旧摘要时可正确恢复 active。

```mermaid
flowchart LR
    A[输入卡密] --> B[本地完整性分类]
    B -->|协议核心正常| C[计算稳定 Mach-O 摘要]
    C --> D[POST /v1/activate]
    D --> E{四元组匹配 active build}
    E -->|是| F[签名 ACTIVATED]
    E -->|否| G[签名 BUILD_REJECTED + 请求 ID]
    F --> H{本地元数据也通过}
    H -->|是| I[开放 Launcher gate]
    H -->|否| J[保留诊断并关闭 gate]
```

## 验证

- OLLVM/Hikari IPA：`dist/ESPOnlyPureTrollLive-DS-v322-auth-obfuscated-final4-build-hash-fix.ipa`
- IPA SHA-256：`a574f4cda94bba96c266450884e6ebcd6c4f96e305076484f1af6cce45d87221`
- 稳定 Mach-O 摘要：`dc294c516bf3fd0960f2129a7320c62aa0f1880756bfe2512dbc9f358b62b82a`
- 线上 active build 已登记为上述摘要，旧摘要均 inactive。
- 用临时测试卡密进行端到端请求：返回 `ACTIVATED`，携带 `binary_sha256=dc294c…`；测试卡密已删除。
- LicenseServer 测试：`4 passed`。
- IPA 验证：`VERIFY_IPA=PASS`。
