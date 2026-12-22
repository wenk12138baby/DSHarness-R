/// sidebar 层测试的公共脚手架。
///
/// 四件事：
/// 1. 用 `test/api/support/fake_carrier.dart` 的 [FakeCarrier] 建一个真 `DshClient`，
///    这样 `sessionRepositoryProvider` 可以用**真** [SessionRepository]（只覆盖它依赖的
///    两个 RPC：`session/list` / `session/create`），新建会话的行为是真链路。
/// 2. 用 `ProviderScope` 覆盖 `workspacesProvider` / `sidebarPanelsProvider` /
///    `sessionStatusProvider` / `accountProvider` / `sidebarLowerEntriesProvider`，
///    让侧边栏各组件的渲染不受网络与时序影响。
/// 3. 提供 `pumpSidebar`：把 [DshSidebar] 包进一个 MaterialApp（带 DSH 主题与
///    Scaffold，SnackBar 需要 ScaffoldMessenger）。
library;

import 'package:dsh_client/dsh_client.dart' hide SessionSummary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/api/session_status.dart';
import 'package:deepseek_harness_r/api/sidebar_registry.dart';
import 'package:deepseek_harness_r/sidebar/dsh_sidebar.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

import '../api/support/fake_carrier.dart';

/// 测试用 mux 选项：短超时，避免 pending 卡 30s。
const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

/// `session/list` 的一行（字段与 `session_repository_test.dart` 一致）。
Map<String, Object?> sessionRow(
  String id, {
  String? title,
  int updatedAt = 1000,
  bool running = false,
  bool blank = false,
}) => {
  'sessionId': id,
  'updatedAt': updatedAt,
  'running': running,
  'blank': blank,
  'agentAvailable': true,
  'projections': {
    'kind': 'cached',
    if (title != null) 'values': {'title': title},
  },
};

/// 一个只应答 `session/list` 与 `session/create` 的假 Host。
class FakeSidebarHost {
  FakeSidebarHost({
    this.rows = const [],
    this.createdId = 'new-session',
    this.createDelay = Duration.zero,
  });

  /// `session/list` 返回的行。
  List<Map<String, Object?>> rows;

  /// `session/create` 返回的 id。
  String createdId;

  /// `session/create` 的响应延迟；用来测试「进行中不重复创建」。
  final Duration createDelay;

  /// 收到的 RPC（endpoint + args）。
  final List<Map<String, Object?>> calls = [];

  /// 收到多少次 `session/create`（断言「只建一次」）。
  int get createCount => calls.where((c) => c['endpoint'] == 'session/create').length;

  Future<Map<String, Object?>> call(String endpoint, Map<String, Object?> args) async {
    calls.add({'endpoint': endpoint, 'args': args});
    if (endpoint == 'session/create' && createDelay > Duration.zero) {
      await Future<void>.delayed(createDelay);
    }
    return switch (endpoint) {
      'session/list' => {
        'ok': true,
        'value': {'items': rows},
      },
      'session/create' => {
        'ok': true,
        'value': {'sessionId': createdId, 'agentPreset': null},
      },
      _ => {
        'ok': false,
        'error': {'code': 'gateway/not-found', 'message': 'no handler for $endpoint', 'details': <String, Object?>{}},
      },
    };
  }
}

/// 建一个真 `DshClient`（链路层走 [FakeCarrier]）。
Future<DshClient> fakeClient(FakeSidebarHost host) =>
    DshClient.connectCarrier(FakeCarrier(onCall: host.call), muxOptions: fastMux);

/// 一个可等待的 `AsyncValue` 包装：默认直接给出 data。
AsyncValue<List<WorkspaceSummary>> dataTree(List<WorkspaceSummary> tree) => AsyncValue.data(tree);

/// 覆盖集合。
///
/// 会话通知态 / 账号 / 下方入口默认都给「空」值，只有需要断言的用例才显式传入。
List<Override> sidebarOverrides({
  required DshClient client,
  required AsyncValue<List<WorkspaceSummary>> workspaces,
  /// 给流时用它替换 `workspacesProvider`（B4 要模拟 `api-session/removed`）。
  Stream<List<WorkspaceSummary>>? workspacesStream,
  AsyncValue<List<SidebarPanelEntry>>? panels,
  AsyncValue<Map<String, SessionNotice>>? notices,
  AsyncValue<AccountProfile?>? account,
  AsyncValue<List<SidebarLowerEntry>>? lowerEntries,
}) => [
  dshClientProvider.overrideWithValue(client),
  if (workspacesStream == null)
    workspacesProvider.overrideWithValue(workspaces)
  else
    workspacesProvider.overrideWith((ref) => workspacesStream),
  sidebarPanelsProvider.overrideWithValue(panels ?? const AsyncValue.data(knownPanels)),
  sessionStatusProvider.overrideWithValue(notices ?? const AsyncValue.data(<String, SessionNotice>{})),
  accountProvider.overrideWithValue(account ?? const AsyncValue.data(AccountProfile.signedOut)),
  sidebarLowerEntriesProvider.overrideWithValue(lowerEntries ?? const AsyncValue.data(<SidebarLowerEntry>[])),
];

/// 把 [DshSidebar] 挂到 MaterialApp 上。
///
/// [size] 默认给一个宽高都够的视口，避免 drawer 里溢出导致 golden 差异。
Future<void> pumpSidebar(
  WidgetTester tester, {
  required List<Override> overrides,
  double width = 280,
  double radius = 28,
  Widget? logo,
  VoidCallback? onSettingsTap,
  void Function(SidebarPanelEntry entry)? onPanelTap,
  VoidCallback? onCloseTap,
  Future<String?> Function()? onNewSession,
  Size size = const Size(420, 900),
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildDswTheme(brightness),
        home: Scaffold(
          body: Align(
            alignment: AlignmentDirectional.centerStart,
            child: DshSidebar(
              width: width,
              radius: radius,
              logo: logo,
              onSettingsTap: onSettingsTap,
              onPanelTap: onPanelTap,
              onCloseTap: onCloseTap,
              onNewSession: onNewSession,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

/// 造一个工作区。
WorkspaceSummary workspaceOf(String id, String title, List<SessionSummary> sessions) =>
    WorkspaceSummary(id: id, title: title, sessions: sessions);

/// 造一条会话。
SessionSummary sessionOf(
  String id, {
  String title = '会话',
  String workspaceId = 'ws-1',
  bool running = false,
  bool blank = false,
  bool archived = false,
  bool pinned = false,
  DateTime? updatedAt,
}) => SessionSummary(
  id: id,
  title: title,
  updatedAt: updatedAt ?? DateTime.fromMillisecondsSinceEpoch(1000),
  workspaceId: workspaceId,
  running: running,
  blank: blank,
  archived: archived,
  pinned: pinned,
);
