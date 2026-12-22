/// 原生设置页的数据源：`settings.describe` / `settings.update` /
/// `settings/mutate` 与只读插件清单。
///
/// 出处（官方源码 `@deepseek-ai/*` 0.2.2-rc.5，只读目录
/// `DeepSeekHarness/dsh/node_modules/@deepseek-ai/`）：
///
/// * `settings/describe` → `dsh-api-settings-controller/src/index.ts:98-106`
///   （`@Remote describe(): SettingsDescribeValue`）；
/// * `settings/update` → 同文件 `:115-122`，wire 参数 `ns` / `patch` /
///   `expectedRevision`（`lib/typert.host.js:431-500` 的 descriptor 与之逐字一致），
///   `expectedRevision` 为 `undefined` 时无条件写入；
/// * `settings/mutate` → 同文件 `:151-158`；`settings/replace` → `:131-139`；
/// * `settings/conflict` / `settings/rejected` → 同文件 `:257-268` 的 `rejected()`：
///   conflict 带 `details {ns, expected, actual}`；
/// * `pluginInventory/list` → `dsh-host-plugin-inventory`，客户端封装见
///   `dsh_client/lib/src/engine_settings_api.dart:670-675`。
///
/// dsh_client 已有的封装：
/// * `describeSettings()` → `settings/describe`（`engine_settings_api.dart:644-651`）；
/// * `mutateSettingsView()` → `settings/mutate`（`:656-668`）；
/// * `mutateSettings()` / `setSetting()` → `settings/mutate`（`features_api.dart:639-657`）；
/// * `pluginInventory()` → `pluginInventory/list`（`engine_settings_api.dart:670-675`）。
///
/// **dsh_client 没有 `settings/update` 的封装**（只有 `features_api.dart:620-627`
/// 里 `setDefaultAgentPreset` 直接用手写 `rpc.call('settings/update', …)`）。
/// 本层用 [DshClient.rpc]（公开字段，`session_api.dart:319` 的 `final DshRpc rpc`）
/// 直接发 `settings/update`，endpoint 与参数名以上述官方 descriptor 为准。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart' hide SettingsDescription;
import 'package:dsh_client/dsh_client.dart' as dsh show SettingsDescription;

import 'api_exceptions.dart';

/// 一次 `settings/describe` 的可写状态与命名空间视图（结构透传 dsh_client）。
class SettingsDescription {
  const SettingsDescription({required this.namespaces, this.writable = true, this.hasDocument = false});

  factory SettingsDescription.fromView(dsh.SettingsDescription view) => SettingsDescription(
    namespaces: view.namespaces,
    writable: view.writable,
    hasDocument: view.hasDocument,
  );

  /// 只读 profile 下为 false：所有写入都会被拒。
  final bool writable;

  /// Host 持有本地 settings 文档。
  final bool hasDocument;

  /// 按命名空间索引（`subagent`、`ui-chat`、`ui-theme` ……）。
  final Map<String, SettingsNamespaceView> namespaces;

  /// 某个命名空间的 revision；命名空间不存在时为 null。
  int? revisionOf(String ns) => namespaces[ns]?.revision;

  SettingsNamespaceView? operator [](String ns) => namespaces[ns];

  Iterable<String> get keys => namespaces.keys;
}

/// 设置仓库。所有写入都会做 `expectedRevision` 的「重读 → 重放」。
class SettingsRepository {
  SettingsRepository(this._client);

  final DshClient _client;

  /// 本地缓存的最近一次 describe（用于 [readNamespace] 不必额外打 RPC）。
  SettingsDescription? _cached;

  /// `settings/describe`：每个可配置条目的 schema 与分层值（secret 已脱敏）。
  Future<SettingsDescription> describe() => guardApi(() async {
    final view = await _client.describeSettings();
    final description = SettingsDescription.fromView(view);
    _cached = description;
    return description;
  });

  /// 读某个 namespace 的当前值（resolved，secret 字段不会出现）。
  ///
  /// 先查缓存；缓存里没有（或 [fresh] 为 true）时重新 describe。
  Future<Map<String, Object?>> readNamespace(String ns, {bool fresh = false}) => guardApi(() async {
    final description = (!fresh && _cached != null) ? _cached! : await describe();
    final view = description[ns];
    if (view == null) {
      throw ApiRemoteException('设置命名空间 "$ns" 在当前 Host 上不可用', SettingsErrors.unknownNamespace, details: {'ns': ns});
    }
    return Map<String, Object?>.unmodifiable(view.value);
  });

  /// 读某个 namespace 的完整视图（含 schema / revision），供表单渲染。
  Future<SettingsNamespaceView> readNamespaceView(String ns) => guardApi(() async {
    final description = await describe();
    final view = description[ns];
    if (view == null) {
      throw ApiRemoteException('设置命名空间 "$ns" 在当前 Host 上不可用', SettingsErrors.unknownNamespace, details: {'ns': ns});
    }
    return view;
  });

  /// `settings/update`：把 [patch] 合并进 [ns] 的用户层。
  ///
  /// 冲突处理（对应规格 §8.3 第 7 条）：收到 `settings/conflict` 时
  /// **重新 describe 拿新 revision，再提交一次**；第二次仍冲突才抛
  /// [SettingsConflictException]。这正是官方 `ConfigForm` 的语义：
  /// 不把冲突直接丢给用户，但也不无限重试。
  Future<void> updateNamespace(
    String ns,
    Map<String, Object?> patch, {
    required String expectedRevision,
  }) {
    final revision = int.tryParse(expectedRevision);
    if (revision == null) {
      // 编程错误（不是 Host 错误），在进入 guardApi 之前同步抛出。
      return Future.error(
        ArgumentError.value(expectedRevision, 'expectedRevision', '必须是整数字符串（revision 是 number）'),
      );
    }
    return _updateNamespace(ns, patch, revision);
  }

  Future<void> _updateNamespace(String ns, Map<String, Object?> patch, int revision) => guardApi(() async {
    try {
      await _update(ns, patch, revision);
      return;
    } on DshRemoteException catch (error) {
      if (error.code != SettingsErrors.conflict) rethrow;
    }
    // 第一次冲突：重读 revision，再重放同一份 patch。
    final fresh = await _client.describeSettings();
    _cached = SettingsDescription.fromView(fresh);
    final view = fresh.namespaces[ns];
    if (view == null) {
      throw ApiRemoteException('设置命名空间 "$ns" 在当前 Host 上不可用', SettingsErrors.unknownNamespace, details: {'ns': ns});
    }
    try {
      await _update(ns, patch, view.revision);
    } on DshRemoteException catch (error) {
      if (error.code == SettingsErrors.conflict) {
        final conflict = mapApiError(error);
        throw SettingsConflictException(
          '设置已被其他客户端修改，重读后仍然冲突：$ns',
          namespace: ns,
          expectedRevision: view.revision,
          actualRevision: conflict is ApiConflictException ? conflict.actualRevision : null,
          details: error.details,
          cause: error,
        );
      }
      rethrow;
    }
  });

  /// 发 `settings/update` 并返回新的 namespace 视图。
  Future<SettingsNamespaceView> _update(String ns, Map<String, Object?> patch, int expectedRevision) async {
    final result = await _client.rpc.call('settings/update', {
      'ns': ns,
      'patch': patch,
      'expectedRevision': expectedRevision,
    });
    return SettingsNamespaceView.fromJson(result);
  }

  /// `settings/mutate`：路径寻址编辑（`set` / `unset`），原子生效。
  ///
  /// 与 [updateNamespace] 共用同一套冲突重放逻辑。
  Future<SettingsNamespaceView> mutateNamespace(
    String ns,
    List<SettingsOp> ops, {
    required int expectedRevision,
  }) => guardApi(() async {
    try {
      return await _client.mutateSettingsView(ns, ops, expectedRevision: expectedRevision);
    } catch (error) {
      if (mapApiError(error) is! ApiConflictException) rethrow;
    }
    final fresh = await _client.describeSettings();
    _cached = SettingsDescription.fromView(fresh);
    final view = fresh.namespaces[ns];
    if (view == null) {
      throw ApiRemoteException('设置命名空间 "$ns" 在当前 Host 上不可用', SettingsErrors.unknownNamespace, details: {'ns': ns});
    }
    try {
      return await _client.mutateSettingsView(ns, ops, expectedRevision: view.revision);
    } on DshRemoteException catch (error) {
      if (error.code != SettingsErrors.conflict) rethrow;
      throw SettingsConflictException(
        '设置已被其他客户端修改，重读后仍然冲突：$ns',
        namespace: ns,
        expectedRevision: view.revision,
        details: error.details,
        cause: error,
      );
    }
  });

  /// `pluginInventory/list`：内置插件清单（只读）。
  ///
  /// 覆盖「设置 → 内置插件 → 插件列表」与侧边栏「插件」面板的数据需求。
  Future<PluginInventory> pluginInventory() => guardApi(() => _client.pluginInventory());

  /// `pluginManager/setPluginEnabled`：启用 / 停用一个内置插件。
  ///
  /// 设置页「内置插件」行的开关用。端点出处：`plugins_api.dart:659`（`PluginsApi.setPluginEnabled`）。
  /// 成功后调用方应 `invalidate()` 并刷新 `pluginInventory`。
  Future<PluginOperationResult> setPluginEnabled(String entryId, bool enabled) =>
      guardApi(() => _client.setPluginEnabled(entryId, enabled));

  /// 丢弃缓存（收到 `settings/document-updated` 时调用）。
  void invalidate() => _cached = null;
}
