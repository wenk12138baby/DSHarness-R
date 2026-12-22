/// 原生侧边栏 / 设置页的 Riverpod providers（flutter_riverpod 3.x）。
///
/// **集成约定**：`dshClientProvider` 的默认实现直接抛
/// [UnimplementedError]；host 层在 `ProviderScope(overrides: [...])` 里用真实
/// 的 `DshClient` 覆盖它。本文件不 import `lib/host/`，也不自己建立连接。
///
/// flutter_riverpod 3.5.0 里 [Provider] / [StreamProvider] / [FutureProvider]
/// 仍是函数式构造（`Provider((ref) => ...)`），见
/// `riverpod-3.5.0/lib/src/providers/{provider,future_provider,stream_provider}.dart`；
/// 它们带 `LegacyProviderMixin` 但**没有** `@Deprecated`，analyze 不会报弃用。
library;

import 'package:dsh_client/dsh_client.dart' as dsh;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'account_repository.dart';
import 'session_repository.dart';
import 'session_search.dart';
import 'session_status.dart';
import 'settings_repository.dart';
import 'sidebar_registry.dart';

/// 由 host 层覆盖：当前 Host 的已连接客户端。
///
/// ```dart
/// ProviderScope(
///   overrides: [dshClientProvider.overrideWithValue(client)],
///   child: const App(),
/// )
/// ```
final dshClientProvider = Provider<dsh.DshClient>(
  (ref) => throw UnimplementedError('dshClientProvider 必须由 host 层（main/连接管理）覆盖'),
  name: 'dshClient',
);

/// 侧边栏会话/工作区仓库。
final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => SessionRepository(ref.watch(dshClientProvider)),
  name: 'sessionRepository',
);

/// 设置页仓库。
final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(dshClientProvider)),
  name: 'settingsRepository',
);

/// 侧边栏面板注册表。
final sidebarRegistryProvider = Provider<SidebarRegistry>(
  (ref) => SidebarRegistry(ref.watch(dshClientProvider)),
  name: 'sidebarRegistry',
);

/// 工作区树（含各自的会话列表），首帧是完整快照。
final workspacesProvider = StreamProvider<List<WorkspaceSummary>>(
  (ref) => ref.watch(sessionRepositoryProvider).watchWorkspaces(),
  name: 'workspaces',
);

/// `settings/describe` 的完整描述。
final settingsDescriptionProvider = FutureProvider<SettingsDescription>(
  (ref) => ref.watch(settingsRepositoryProvider).describe(),
  name: 'settingsDescription',
);

/// 单个 settings namespace 的完整视图（含 schema 与 revision）。
///
/// 用 family 是因为设置页每个分区只关心自己的 namespace；family 参数就是
/// namespace key（`ui-theme`、`subagent`、`locale` ……）。
final settingsNamespaceProvider = FutureProvider.family<dsh.SettingsNamespaceView, String>(
  (ref, ns) => ref.watch(settingsRepositoryProvider).readNamespaceView(ns),
  name: 'settingsNamespace',
);

/// 内置插件清单（只读）。
final pluginInventoryProvider = FutureProvider<dsh.PluginInventory>(
  (ref) => ref.watch(settingsRepositoryProvider).pluginInventory(),
  name: 'pluginInventory',
);

/// 侧边栏面板入口。协议层读不到时返回静态兜底表（见 [SidebarRegistry]）。
final sidebarPanelsProvider = FutureProvider<List<SidebarPanelEntry>>(
  (ref) => ref.watch(sidebarRegistryProvider).listPanels(),
  name: 'sidebarPanels',
);

// ── 侧边栏改版（C 组）：通知态 / 账号 / 搜索 / 下方插件区 ────────────────────

/// 会话通知态仓库（`api-session/status` + 审批 / 提问 waterfall）。
final sessionStatusRepositoryProvider = Provider<SessionStatusRepository>(
  (ref) => SessionStatusRepository(
    ref.watch(dshClientProvider),
    ref.watch(sessionRepositoryProvider),
  ),
  name: 'sessionStatusRepository',
);

/// 当前所有会话的通知态（`pending` / `done` / `none`）。
///
/// 首帧是完整快照；用户点开会话后调
/// `ref.read(sessionStatusRepositoryProvider).clear(sessionId)`。
final sessionStatusProvider = StreamProvider<Map<String, SessionNotice>>(
  (ref) => ref.watch(sessionStatusRepositoryProvider).watch(),
  name: 'sessionStatus',
);

/// DeepSeek 账号仓库。
final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => AccountRepository(ref.watch(dshClientProvider)),
  name: 'accountRepository',
);

/// 账号资料：`null`/`loggedIn == false` 表示未登录或当前 Host 不支持
/// （见 [AccountRepository] 的降级说明）。
final accountProvider = FutureProvider<AccountProfile?>(
  (ref) => ref.watch(accountRepositoryProvider).fetch(),
  name: 'account',
);

/// 设置页一级页账号卡**副行**的余额读数（余额优先 / 账号回退）。
///
/// `null` 表示未登录或拿不到账号资料；`balanceText` 是 `余额 ¥91.53`，
/// 拿不到余额时只有 `fallbackText`（掩码 contact）。任何失败都静默降级成
/// 账号文本，不抛错、不阻塞首帧（见 [AccountRepository.fetchBalanceView]）。
final accountBalanceProvider = FutureProvider<AccountBalanceView?>(
  (ref) => ref.watch(accountRepositoryProvider).fetchBalanceView(),
  name: 'accountBalance',
);

/// 二级页「账号与余额」的一次完整读数（`getState` + 资料 + 双余额）。
///
/// 与一级页的 [accountBalanceProvider] 分开：一级页只要一行余额文案，
/// 二级页要资料 / 双余额 / 平台外链三块。**永不抛错**（每块单独降级），
/// 失败时页面显示 `--` 而不是错误页（见 [AccountRepository.fetchOverview]）。
final accountOverviewProvider = FutureProvider<AccountOverview>(
  (ref) => ref.watch(accountRepositoryProvider).fetchOverview(),
  name: 'accountOverview',
);

/// 会话搜索：本地标题过滤（[searchSessions]）与 Host 全文搜索
/// （`session/search`，stock Host 默认关闭）。
final sessionSearchRepositoryProvider = Provider<SessionSearchRepository>(
  (ref) => SessionSearchRepository(ref.watch(dshClientProvider)),
  name: 'sessionSearchRepository',
);

/// 侧边栏下方（`sidebar.footer.action`）的插件入口，如本机「注意事项」。
final sidebarLowerEntriesProvider = FutureProvider<List<SidebarLowerEntry>>(
  (ref) => ref.watch(sidebarRegistryProvider).listLowerEntries(),
  name: 'sidebarLowerEntries',
);
