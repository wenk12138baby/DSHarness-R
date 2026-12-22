# dsh_client

纯 Dart 的 DeepSeek Harness `dsh web` API 客户端。本目录是本仓库（DSH R 安卓客户端）内嵌的
path 依赖包，公开 API 入口是 `package:dsh_client/dsh_client.dart`。

## 移植说明

代码来自旧工程 `dsh-remote/packages/dsh_client`（原包是对 DSH 0.2.0-rc.2 / 0.2.1-rc.2 验证过的
纯 Dart 协议包），只做最小清理、不改协议逻辑：SDK 约束提升到 `^3.14.0`（`lints ^6.0.0`）；删除
dsh-go 专属文件 `lib/src/dsh_go_api.dart` 及其 5 个测试，并从汇总入口去掉该 export；
`lib/src/plugin_config_api.dart` 中唯一依赖 dsh-go 的 `canReachDshGo` 判断内联为等价的
`carrier is! DshHttpCarrier`（plugin-config 路由本身保留）；`lib/src/dsbot_api.dart` 不依赖
dsh_go_api、且被汇总入口导出并有独立测试，因此保留；补充了 `tool/benchmark_turn_prefix.dart`
（`test/transcript_turn_prefix_test.dart` 依赖它）和 `bin/probe.dart`。

## Layers

| Layer | Role |
|---|---|
| `DshCarrier` | 可插拔传输层：一元调用 + 多路复用逻辑流的链接 |
| `DshHttpCarrier`（默认） | `DshConnection`（launch-token 登录、cookie、`Host` 覆盖、不带 `Origin`）、`POST /api/<endpoint>`、`/api/remote.mux` WebSocket |
| `DshRpc` | `call(endpoint, args)` → `{ok, value \| error}` |
| `DshMux` | `$events` ready 握手、generation、重连退避、流重开/重同步、待审批 |
| `DshClient` | 应用 API：`connect`、`listSessions`、`createSession`、`watch`、`prompt`、`cancel`、`history`、`respondApproval`、`answerQuestion`、`listModels`、`setModel`、`setProviderKey`、`archiveSession`、`watchWorkspaces`、`hostEvents`、`renameSession`、`setPermissionPreset`、`executeCommand`、`close`、… |
| `ChatTranscript` | 可选的 events → chat items reducer |

## Carriers

```dart
// 本机引擎（不变）：
final local = await DshClient.connect(launchUrl: 'dsh web: http://127.0.0.1:3080/?token=…');

// 其他 carrier，例如加密远程隧道：
final client = await DshClient.connectCarrier(myCarrier);   // 或 DshClient.withCarrier(myCarrier)
```

carrier 需要实现：

- `call(endpoint, args)`：Host 业务结果返回 `RpcOk` / `RpcError`，传输失败抛异常。
- `openLink(options)`：返回 `DshMuxLink`，为 `open(streamId, endpoint, {args})` 打开的流投递
  `{type: item|end|error, streamId, ...}` 帧，实现 `cancel(streamId)`，并通过 `onLost` 报告一次自身失效。

`DshMux` 处理单个 link 之上的所有事情，因此新 carrier 自动获得重连、generation 和 `watch()` 重同步。

carrier 还可以收窄能力：

- `supportsUplink`：为 false 时 `MuxStream.send` 抛 `UnsupportedError`。
- `allowsEndpoint`：被拒绝的 endpoint 解析为 `METHOD_NOT_ALLOWED`，由 `DshClient.supportsEndpoint` 暴露。
- `DshCarrierRefusedException(code)`：`openLink` 中只在需要用户操作时抛出。mux 会停在
  `DshConnectionState.unauthorized`（同 HTTP 401/403），直到 `mux.reconnect()`。

`DshClient.connection` 只在 HTTP carrier 上可用，其他情况抛 `StateError`。

## Tests

```bash
dart test -x live                                   # fixtures、transcript、假 HTTP Host、内存 carrier
DSH_LIVE_URL='<dsh web launch URL>' dart test test/live_test.dart   # 真实 dsh web，无提示
dart run bin/probe.dart --url '<launch url>' --list-only
```
