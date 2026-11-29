# 授权/混淆流程图

```mermaid
flowchart LR
  A[激活码输入] --> B[规范化卡密]
  B --> C[保护核心运行时解码与自检]
  C --> D[签名 HTTPS 授权请求]
  D --> E[服务端卡密/设备/版本/摘要校验]
  E --> F[ECDSA 签名响应]
  F --> G[客户端 nonce/device/scope/time 校验]
  G --> H[Launcher 授权状态]
  H --> I[HUD grant]
  I --> J[HUD 子进程二次授权]
  J --> K[心跳续期]
  C -.-> L[DeClang/OLLVM 第一阶段]
  L -.-> M[Hikari 第二阶段]
  M -.-> N[Apple ABI 降级]
  N -.-> O[授权核心与 HUD/DS 热路径隔离]
```
