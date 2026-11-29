# ESP Only 授权与 HUD 会话服务

独立监听 `https://107.151.233.149:19089`，不复用现有 80、8766、1883 等业务端口。数据采用 SQLite WAL，响应采用 ECDSA P-256 / SHA-256 签名，TLS 证书和响应签名密钥相互独立。

## 协议链

1. `POST /v1/activate`：校验卡密、设备、客户端版本与可执行摘要，返回 `launcher_ticket`。
2. `POST /v1/hud/grant`：使用 launcher ticket 获取 30 秒、单次使用的 `hud_grant`。
3. 父进程仅把 `hud_grant` 放入 HUD 子进程环境。设备 ID 由子进程独立计算。
4. `POST /v1/hud/authorize`：原子消费 grant，绑定父/子 PID，返回短期 `hud_ticket`。
5. `POST /v1/hud/heartbeat`：每 20 秒调用；旧 ticket 原子失效并返回新 ticket。并发复用、过期、停卡、解绑均关闭 HUD gate。

所有 API JSON 使用相同外层：

```json
{
  "alg": "ES256",
  "kid": "16-hex-key-id",
  "payload": {
    "ok": true,
    "code": "HUD_AUTHORIZED",
    "message": "悬浮授权成功",
    "data": {},
    "server_time": 0,
    "request_id": "...",
    "integrity_failure": false
  },
  "signature": "base64url(DER-ECDSA-signature)"
}
```

签名输入是 `payload` 的 UTF-8 JSON：键名排序、无空白、`ensure_ascii=false`。iOS 使用 `NSJSONWritingSortedKeys` 重建 payload 字节，`SecKeyVerifySignature` 的算法使用 `kSecKeyAlgorithmECDSASignatureMessageX962SHA256`。

## API 字段

### `POST /v1/activate`

`license_code, device_id, nonce, client_time, app_id, app_version, build, binary_hash, device_label`

成功 data：`launcher_ticket, launcher_expires_at, license_expires_at, license_mask`。

### `POST /v1/hud/grant`

`launcher_ticket, device_id, nonce, client_time, parent_pid`

成功 data：`hud_grant, expires_at, single_use=true`。

### `POST /v1/hud/authorize`

`grant, device_id, nonce, client_time, parent_pid, child_pid`

成功 data：`hud_ticket, expires_at, heartbeat_after`。

### `POST /v1/hud/heartbeat`

`hud_ticket, device_id, nonce, client_time, sequence`

成功 data：`hud_ticket`（轮换后的新值）、`expires_at, heartbeat_after, sequence`。

每个请求的 `nonce` 需为至少 16 字符的密码学随机值；`client_time` 为 Unix 秒，默认容差 180 秒。

## 客户端构建依赖

客户端工程使用 Apple 提供的 `xpc/xpc.h`，该文件不属于源码包，而是
随 Xcode 的 iPhoneOS SDK 提供。工程不会伪造或替代 XPC API。
构建前请安装包含 iPhoneOS SDK 的 Xcode，并确认：

```bash
xcode-select -p
xcrun --sdk iphoneos --show-sdk-path
```

然后使用包内脚本构建：

## 部署

在服务器解压后以 root 执行：

```bash
chmod +x deploy/install.sh
./deploy/install.sh "$PWD"
```

脚本优先使用 `/opt/python311/bin/python` 或系统 Python `>=3.10`；Ubuntu 16.04 默认会自动下载兼容 glibc 的 CPython standalone runtime 到 `/opt/python311`。也可以显式指定：

```bash
AUTH_PYTHON_BIN=/opt/python311/bin/python ./deploy/install.sh "$PWD"
```

部署脚本会在首次运行时创建 `/root/esp-auth-initial-credentials.txt`；该文件包含控制台初始密码，读取后请立即在密码管理器中保存并从服务器删除。

脚本只新增：

- `/opt/esp-auth`
- `/etc/esp-auth/esp-auth.env`
- `/var/lib/esp-auth`
- `/etc/systemd/system/esp-auth.service`
- TCP `19089` 的独立进程

初始控制台密码写入 root-only 文件 `/root/esp-auth-initial-credentials.txt`。控制台地址：`https://107.151.233.149:19089/admin`。浏览器首次访问自签名证书会显示确认页；客户端使用证书摘要固定。

```bash
systemctl status esp-auth
journalctl -u esp-auth -f
```

## 客户端固定值

部署后导出 X9.63 响应签名公钥与 TLS certificate/SPKI pin：

```bash
/opt/esp-auth/.venv/bin/python /opt/esp-auth/tools/export_client_pins.py \
  --env /etc/esp-auth/esp-auth.env \
  --output /root/esp-auth-client-pins.json
```

服务端私钥、token pepper、SQLite 数据库和管理密码摘要均仅保存在服务器，不放入 IPA。

## 上线一个客户端构建

先构建 IPA，对约定的稳定 Mach-O 范围计算 SHA-256，再从控制台“登记客户端构建”填写 `version / build / binary_hash`。服务默认 `AUTH_REQUIRE_BUILD_HASH=1`，未登记摘要的客户端直接得到签名的 `BUILD_REJECTED`。
