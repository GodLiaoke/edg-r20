# DS 常驻会话生命周期适配 v2

## 实现目标

将主界面的普通“停止悬浮 / 启动悬浮”操作改为 DS `System` 的窗口可见性模型：已成功建立的 DS 会话、KFD handle、页表/physrw 与 HUD 子进程在普通停止后保持常驻；下一次启动仅恢复 ImGui/drawing window，不会新建 PID 或再次走 KFD 初始化。

## 变更

### `Sources/LauncherViewController.mm`

- 新增 `RuntimeBackendReady()`：仅要求 PID、`ds-ready`、`auth-ready`，因此 HUD 被隐藏时仍能判断常驻 backend 可复用。
- 新增 `com.cz.esp.runtime.hide` 通知常量。
- `stopPressed`：由 `com.cb.esponly.runtime.stop` 改发 `com.cz.esp.runtime.hide`，不再清空 PID、不再等待子进程退出。
- `beginHUDLaunchWithGrant:`：若现有 PID 的 backend ready，则保留 PID、发 `com.cz.esp.runtime.show` 并等待首帧 ready；只有进程不存在或处于不完整状态时才创建/替换子进程。
- UI 状态增加“HUD 已暂停 · DS 会话常驻”。

### `Sources/main.mm`

- 明确 `com.cb.esponly.runtime.stop` 的语义为紧急/最终退出；常规 UI Stop 不再触发它。
- 该最终退出路径仍保留原来的 `HUDTouchBridgeStop`、`DSSession shutdown` 与 `_exit(0)`，用于无可复用 backend 的异常重建，不参与日常 HUD 开关。

## 和原版 DS 的对应关系

| 原版 `System` | 本工程 v2 |
|---|---|
| `toggleDrawingWindow:` 调用 `DrawingView toggleDrawing` | 主界面 Stop/Start 使用 `runtime.hide` / `runtime.show` |
| `handleVisibilityToggleNotification` 对两个窗口 `setHidden:` | `HUDMainApplicationDelegate hideHUDWindow/showHUDWindow` 对 hosted `HUDImguiWindow` 切换隐藏状态 |
| 单一常驻 `System` PID + `dispatch_once` selector-5 | 子进程 ready 后保持 PID，普通 Start 不再 `posix_spawn` |
| HUD 切换不释放 KFD handle | 正常 Stop 不再调用 `DSSession shutdown` / `KFDSession shutdown` |

## 验证

- `main.mm`、`LauncherViewController.mm` 已使用 iPhoneOS arm64 SDK 执行 `clang++ -fsyntax-only`，通过。
- 完整 IPA 需要 Xcode iOS 平台组件可用后执行本工程的 Release 构建并打包；构建日志写入工作区 `logs/`。

## 已构建产物

- Release arm64 IPA：`/Users/caibai/Downloads/sjz/BuildArtifacts/ESPOnlyPureTrollLive-DS-Lifecycle-v2.ipa`
- SHA-256：`bd1e421d2243e2474120b7ae0cb469040de2c64ccefd12efce932336d937681d`
- 校验文件：`/Users/caibai/Downloads/sjz/BuildArtifacts/ESPOnlyPureTrollLive-DS-Lifecycle-v2.ipa.sha256`
- 构建日志：`/Users/caibai/Downloads/sjz/logs/hud-lifecycle-v2-final-build.log`

构建结果：`** BUILD SUCCEEDED **`。压缩包 SHA-256 校验通过，Payload 含 arm64 主程序、五个运行时 dylib 和 HUD 资源。

