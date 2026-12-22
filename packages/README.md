# 内部包

- `dsh_client/`：DSH 协议层（纯 Dart）。从 `10-项目/dsh-remote/packages/dsh_client` 复制后清理：
  删除 dsh-go 专属文件（`dsh_go_api.dart` 等），修正 Dart SDK 约束到 ^3.14.0，`dart analyze` 必须零错误。

**所有者**：子智能体 dsh-client-port。
