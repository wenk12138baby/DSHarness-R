/// 原生侧边栏的会话 / 工作区数据源。
///
/// 只接收一个已构造好的 [DshClient]（连接生命周期由 host 层管理），不 import
/// `lib/host/`。用到的协议方法全部来自 `package:dsh_client`：
///
/// | 本层方法 | dsh_client 方法 | Remote endpoint | 出处 |
/// |---|---|---|---|
/// | `watchWorkspaces` / `refresh` 的流 | `watchWorkspaces()` | `workspace/follow`（stream） | `session_api.dart:893-895` |
/// | `refresh` | `listSessions()` | `session/list` | `session_api.dart:321-328` |
/// | `createSession` | `createSession(workspaceId:)` | `session/create` | `session_api.dart:330-348` |
/// | `renameSession` | `renameSession()` | `session/rename` | `session_api.dart:369-377` |
/// | `deleteSession` | `deleteSessionPermanently()` | `POST /dsh-go/v1/sessions/delete`（桥接路由） | `session_deletion_api.dart:12,37` |
/// | `activateSession` | `activateSessionForInteraction()` | `session/follow`（`activate: true` 的短跟随） | `session_activation.dart:35-89` |
/// | 归档 / 置顶 | `archiveSession` / `pinSession` / `unpinSession` | `workspace/archiveSession` 等 | `session_api.dart:349-366`、`workspaces_api.dart:161-180` |
///
/// 设计取舍：`workspace/follow` 只推工作区登记表与存档/置顶集合，**不含会话标题**
/// （标题在 `session/list` 的行里或 `session/control` 的投影里）。因此本仓库把
/// 两条流合起来：
///  * `workspace/follow` 给工作区树、归属（`Workspace.sessionIds`）、存档与置顶集合；
///  * `session/list` 给会话行（标题、更新时间、running、blank）；
///  * `$events` 的 `api-session/added|removed|status|activity` 做增量修正，
///    避免每次重建都重新拉 `session/list`。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart' hide SessionSummary;
import 'package:dsh_client/dsh_client.dart' as dsh show SessionSummary;

import 'api_exceptions.dart';

/// 侧边栏里一个工作区节点（含其下会话）。
class WorkspaceSummary {
  const WorkspaceSummary({
    required this.id,
    required this.title,
    required this.sessions,
    this.path = '',
    this.updatedAt,
  });

  /// `Workspace.workspaceId`；未分组会话用 [ungroupedWorkspaceId]。
  final String id;
  final String title;

  /// 工作区目录的绝对路径（Host 侧）。
  final String path;

  /// 该工作区下的会话，按 [ordering] 排好序。
  final List<SessionSummary> sessions;
  final DateTime? updatedAt;

  /// 「未分组」伪工作区的 id（不属于任何 `Workspace` 的会话放这里）。
  static const String ungroupedWorkspaceId = '__ungrouped__';

  bool get isUngrouped => id == ungroupedWorkspaceId;

  WorkspaceSummary copyWith({String? title, List<SessionSummary>? sessions, DateTime? updatedAt}) => WorkspaceSummary(
    id: id,
    title: title ?? this.title,
    sessions: sessions ?? this.sessions,
    path: path,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// 侧边栏里一条会话。
class SessionSummary {
  const SessionSummary({
    required this.id,
    required this.title,
    required this.updatedAt,
    required this.workspaceId,
    this.running = false,
    this.blank = false,
    this.archived = false,
    this.pinned = false,
    this.isSubagent = false,
    this.cwd,
  });

  final String id;

  /// 用户可见标题；`session/list` 无标题时回退到 [id] 前 8 位。
  final String title;
  final DateTime updatedAt;

  /// 归属工作区 id，或 [WorkspaceSummary.ungroupedWorkspaceId]。
  final String workspaceId;

  /// 当前有 turn 在跑（`api-session/status`）。
  final bool running;

  /// 还没有任何 turn（"新会话"）。
  final bool blank;

  /// 在 `archivedSessionIds` 里。
  final bool archived;

  /// 在 `pinnedSessionIds` 里。
  final bool pinned;

  /// `origin == 'subagent'` 的子会话（顶层列表默认隐藏）。
  final bool isSubagent;
  final String? cwd;

  SessionSummary copyWith({
    String? title,
    DateTime? updatedAt,
    String? workspaceId,
    bool? running,
    bool? blank,
    bool? archived,
    bool? pinned,
  }) => SessionSummary(
    id: id,
    title: title ?? this.title,
    updatedAt: updatedAt ?? this.updatedAt,
    workspaceId: workspaceId ?? this.workspaceId,
    running: running ?? this.running,
    blank: blank ?? this.blank,
    archived: archived ?? this.archived,
    pinned: pinned ?? this.pinned,
    isSubagent: isSubagent,
    cwd: cwd,
  );
}

/// 会话排序：官方侧边栏的 `orderBy.updated`（默认）与 `orderBy.manual`
/// （工作区自己的 `sessionIds` 顺序）。
enum SessionOrder { updated, manual }

/// `SessionRepository` 的仓库层选项。
class SessionRepositoryOptions {
  const SessionRepositoryOptions({
    this.includeArchived = false,
    this.includeSubagents = false,
    this.order = SessionOrder.updated,
  });

  /// 归档会话是否仍出现在 [WorkspaceSummary.sessions] 里。
  /// 官方侧边栏默认 `viewOptions.hideArchived`。
  final bool includeArchived;

  /// 子智能体会话是否出现（`session/list` 会返回它们）。
  final bool includeSubagents;
  final SessionOrder order;
}

class SessionRepository {
  SessionRepository(this._client, {this.options = const SessionRepositoryOptions()});

  final DshClient _client;
  final SessionRepositoryOptions options;

  /// 来自 `session/list` 的原始行（`$events` 之后就地修正）。
  ///
  /// 存原始 [dsh.SessionSummary] 而不是本层的 [SessionSummary]，因为「归档 /
  /// 置顶 / 工作区归属」这三件事来自 `workspace/follow`，可能比 `session/list`
  /// 晚到：映射推迟到每次 [emit] 时按当前状态算。
  final Map<String, dsh.SessionSummary> _raw = {};

  /// `session/rename` 的本地回声（`session/list` 刷新前先显示新标题）。
  final Map<String, String> _titleOverrides = {};

  Map<String, Workspace> _workspaces = const {};
  Set<String> _archived = const {};
  /// 置顶会话 id，**有序**：官方 `pinnedSessionIds` 是「最近置顶排最前」的数组
  /// （dsh-api-workspace-controller/src/client/model.ts:304），用 Set 会丢顺序，
  /// 导致图钉显示但列表不重排。改为 List 保留 Host 顺序。
  List<String> _pinned = <String>[];

  /// [watchWorkspaces] 的输出口：广播，允许多个 UI 同时订阅同一份状态。
  StreamController<List<WorkspaceSummary>>? _out;
  StreamSubscription<WorkspaceUpdate>? _workspaceSub;
  StreamSubscription<HostEvent>? _eventSub;
  Future<void>? _starting;
  bool _loaded = false;
  bool _stopped = false;

  /// 启动内部流（幂等）：`workspace/follow` + `$events` + 首次 `session/list`。
  Future<void> _ensureStarted() => _starting ??= _start();

  /// 首次进入时拉一次 `session/list`；失败则留待下一次 watch/refresh 重试。
  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      await _loadSessions();
      _emit();
    } on Object {
      _loaded = false;
      rethrow;
    }
  }

  Future<void> _start() async {
    if (_stopped) return;
    _out = StreamController<List<WorkspaceSummary>>.broadcast();
    _workspaceSub = _client.watchWorkspaces().listen(
      _applyWorkspaceUpdate,
      onError: (Object error, StackTrace stackTrace) {
        final out = _out;
        if (out != null && !out.isClosed) out.addError(mapApiError(error), stackTrace);
      },
    );
    _eventSub = _client.hostEvents.listen(_applyHostEvent);
  }

  /// 把一次 `workspace/follow` 帧合并进内存态。
  void _applyWorkspaceUpdate(WorkspaceUpdate update) {
    switch (update) {
      case WorkspaceBaseline(:final workspaces, :final archivedSessionIds, :final pinnedSessionIds):
        _workspaces = {for (final w in workspaces) w.workspaceId: w};
        _archived = archivedSessionIds.toSet();
        _pinned = List<String>.of(pinnedSessionIds);
      case WorkspaceUpsert(:final workspace):
        _workspaces = {..._workspaces, workspace.workspaceId: workspace};
      case WorkspaceRemoved(:final workspaceId):
        _workspaces = {..._workspaces}..remove(workspaceId);
      case WorkspaceOrder(:final workspaceIds):
        final reordered = <String, Workspace>{};
        for (final id in workspaceIds) {
          final w = _workspaces[id];
          if (w != null) reordered[id] = w;
        }
        for (final entry in _workspaces.entries) {
          reordered.putIfAbsent(entry.key, () => entry.value);
        }
        _workspaces = reordered;
      case WorkspaceArchivedUpdate(:final archivedSessionIds):
        _archived = archivedSessionIds.toSet();
      case WorkspacePinnedUpdate(:final pinnedSessionIds):
        _pinned = List<String>.of(pinnedSessionIds);
      case UnknownWorkspaceUpdate():
        // `replace` 帧（非 owner 的 peer 在权限变更时会收到）含完整状态。
        final baseline = workspaceReplaceFrame(update);
        if (baseline == null) return;
        _workspaces = {for (final w in baseline.workspaces) w.workspaceId: w};
        _archived = baseline.archivedSessionIds.toSet();
        _pinned = List<String>.of(baseline.pinnedSessionIds);
    }
    _emit();
  }

  /// `$events` 增量：创建/删除/运行状态/活跃时间。
  void _applyHostEvent(HostEvent event) {
    switch (event) {
      case SessionAddedEvent(:final summary):
        if (summary.sessionId.isEmpty) return;
        _raw[summary.sessionId] = summary;
      case SessionRemovedEvent(:final sessionId):
        _raw.remove(sessionId);
        var changed = false;
        final next = <String, Workspace>{};
        for (final entry in _workspaces.entries) {
          final workspace = entry.value;
          if (!workspace.sessionIds.contains(sessionId)) {
            next[entry.key] = workspace;
            continue;
          }
          changed = true;
          next[entry.key] = Workspace(
            workspaceId: workspace.workspaceId,
            path: workspace.path,
            title: workspace.title,
            sessionIds: [
              for (final id in workspace.sessionIds)
                if (id != sessionId) id,
            ],
            createdAt: workspace.createdAt,
            updatedAt: workspace.updatedAt,
          );
        }
        if (changed) _workspaces = next;
      case SessionStatusEvent(:final sessionId, :final running):
        final row = _raw[sessionId];
        if (row == null) return;
        _raw[sessionId] = row.copyWith(running: running);
      case SessionActivityEvent(:final sessionId, :final updatedAt):
        final row = _raw[sessionId];
        if (row == null) return;
        _raw[sessionId] = row.copyWith(updatedAt: updatedAt);
      case SettingsUpdatedEvent():
      case HostReadyEvent():
      case SessionErrorEvent():
      case CredentialUpdatedEvent():
      case ApprovalRequestedEvent():
      case UserQuestionRequestedEvent():
      case HostRequestCancelledEvent():
      case UnknownHostEvent():
        return;
    }
    _emit();
  }

  /// 用内存态拼一棵工作区树并广播。
  void _emit() {
    final out = _out;
    if (out == null || out.isClosed) return;
    if (_raw.isEmpty && _workspaces.isEmpty) return;
    final tree = _buildTree();
    if (!out.isClosed) out.add(tree);
  }

  /// 把 `_raw` + `_workspaces` + 归档/置顶集合拼成 UI 直接可渲染的树。
  List<WorkspaceSummary> _buildTree() {
    final byId = {for (final entry in _raw.entries) entry.key: _toSummary(entry.value)};
    final claimed = <String>{};
    final result = <WorkspaceSummary>[];
    for (final workspace in _workspaces.values) {
      final children = <SessionSummary>[];
      for (final id in workspace.sessionIds) {
        final session = byId[id];
        if (session == null || !_visible(session)) continue;
        claimed.add(id);
        children.add(session);
      }
      _sort(children, workspace.sessionIds);
      result.add(
        WorkspaceSummary(
          id: workspace.workspaceId,
          title: workspace.title,
          path: workspace.path,
          updatedAt: workspace.updatedAt,
          sessions: children,
        ),
      );
    }
    final ungrouped = <SessionSummary>[];
    for (final session in byId.values) {
      if (claimed.contains(session.id) || !_visible(session)) continue;
      ungrouped.add(session.copyWith(workspaceId: WorkspaceSummary.ungroupedWorkspaceId));
    }
    if (ungrouped.isNotEmpty) {
      _sort(ungrouped, const []);
      result.add(
        WorkspaceSummary(id: WorkspaceSummary.ungroupedWorkspaceId, title: '未分组', sessions: ungrouped),
      );
    }
    return result;
  }

  bool _visible(SessionSummary session) {
    if (!options.includeSubagents && session.isSubagent) return false;
    if (!options.includeArchived && session.archived) return false;
    return true;
  }

  void _sort(List<SessionSummary> children, List<String> manualOrder) {
    // 置顶会话永远排在最前，内部顺序按官方 `pinnedSessionIds`（最近置顶排最前）。
    // 官方 host 只下发「哪个会话置顶」的标记与有序数组，排序由客户端自己做
    // （dsh-api-workspace-controller/src/client/model.ts:304）；之前用 Set 丢序、
    // _sort 又完全没读 pinned，所以图钉显示但不重排。
    final Map<String, int> pinRank = {
      for (var i = 0; i < _pinned.length; i++) _pinned[i]: i,
    };
    final bool useManual = options.order == SessionOrder.manual && manualOrder.isNotEmpty;
    final Map<String, int> manualRank = useManual
        ? {for (var i = 0; i < manualOrder.length; i++) manualOrder[i]: i}
        : const <String, int>{};

    children.sort((a, b) {
      // ① 置顶优先（置顶 vs 非置顶）。
      final int? pa = pinRank[a.id], pb = pinRank[b.id];
      if (pa != null && pb != null) return pa.compareTo(pb);
      if (pa != null) return -1;
      if (pb != null) return 1;
      // ② 都非置顶：按手动顺序（若启用）或更新时间。
      if (useManual) {
        final int? ma = manualRank[a.id], mb = manualRank[b.id];
        if (ma == null && mb == null) return b.updatedAt.compareTo(a.updatedAt);
        if (ma == null) return 1;
        if (mb == null) return -1;
        return ma.compareTo(mb);
      }
      return b.updatedAt.compareTo(a.updatedAt);
    });
  }

  SessionSummary _toSummary(dsh.SessionSummary raw) {
    final workspaceId = _workspaceOf(raw.sessionId);
    return SessionSummary(
      id: raw.sessionId,
      title: _titleOverrides[raw.sessionId] ?? _titleOf(raw),
      updatedAt: raw.updatedAt,
      workspaceId: workspaceId,
      running: raw.running,
      blank: raw.blank,
      archived: _archived.contains(raw.sessionId),
      pinned: _pinned.contains(raw.sessionId),
      isSubagent: raw.isSubagent,
      cwd: raw.cwd,
    );
  }

  String _workspaceOf(String sessionId) {
    for (final workspace in _workspaces.values) {
      if (workspace.sessionIds.contains(sessionId)) return workspace.workspaceId;
    }
    return WorkspaceSummary.ungroupedWorkspaceId;
  }

  static String _titleOf(dsh.SessionSummary raw) {
    final title = raw.title?.trim();
    if (title != null && title.isNotEmpty) return title;
    return raw.blank ? '新会话' : raw.sessionId.substring(0, raw.sessionId.length.clamp(0, 8));
  }

  /// 拉一次 `session/list` 并回填内存态（`session/list` 包含归档与子会话）。
  Future<void> _loadSessions() async {
    final rows = await _client.listSessions();
    _raw
      ..clear()
      ..addEntries([
        for (final row in rows)
          if (row.sessionId.isNotEmpty) MapEntry(row.sessionId, row),
      ]);
    // Host 已经带上新标题后，本地回声就该退场，免得覆盖别处的改名。
    _titleOverrides.removeWhere((id, title) {
      final row = _raw[id];
      return row == null || (row.projections.title ?? '').trim() == title;
    });
  }

  /// 工作区树流：首帧是完整快照，之后由 `workspace/follow` 与 `$events` 驱动。
  ///
  /// 断线重连由 `dsh_client` 的 [DshClient.watchWorkspaces] 内部处理（每次新一代
  /// 都以 `baseline` 重放完整状态），本层不需要自己重连。
  Stream<List<WorkspaceSummary>> watchWorkspaces() async* {
    if (_stopped) return;
    await _ensureStarted();
    try {
      await _ensureLoaded();
    } on Object catch (error, stackTrace) {
      yield* Stream<List<WorkspaceSummary>>.error(mapApiError(error), stackTrace);
      // 首屏读失败不该让侧边栏永久空白：workspace/follow 的 baseline 仍会推进。
    }
    // 首帧总是给（可以是空树）：订阅者要能区分「加载完但没会话」与「还在加载」。
    yield _buildTree();
    final out = _out;
    if (out != null) yield* out.stream;
  }

  /// 主动刷新一次（侧边栏下拉刷新）。
  Future<List<WorkspaceSummary>> refresh() => guardApi(() async {
    await _ensureStarted();
    await _loadSessions();
    _loaded = true;
    final tree = _buildTree();
    _emit();
    return tree;
  });

  /// `session/create`；[workspaceId] 会给新会话绑定工作区（cwd 取自工作区目录）。
  Future<String> createSession({String? workspaceId, String? title}) => guardApi(() async {
    final created = await _client.createSession(workspaceId: workspaceId);
    if (title != null && title.trim().isNotEmpty) {
      try {
        await _client.renameSession(created.sessionId, title.trim());
        _titleOverrides[created.sessionId] = title.trim();
      } on Object {
        // 重命名失败不该让「已创建」变成失败：会话已经在，标题稍后还能改。
      }
    }
    await _reloadIntoMemory();
    return created.sessionId;
  });

  /// `session/rename`（协议有此方法，无需退化到 `workspace/rename`）。
  Future<void> renameSession(String sessionId, String title) => guardApi(() async {
    final applied = await _client.renameSession(sessionId, title);
    _titleOverrides[sessionId] = applied;
    _emit();
  });

  /// 永久删除（`deleteSessionPermanently`，`/dsh-go/v1/sessions/delete`）。
  ///
  /// 该路由由 dsh-go 桥接提供，stock Host 上没有；调用前应先
  /// [supportsDeletion] 探测，否则会抛 `ApiRemoteException(code: 'unavailable')`。
  Future<void> deleteSession(String sessionId) => guardApi(() async {
    await _client.deleteSessionPermanently(sessionId);
    _raw.remove(sessionId);
    _emit();
  });

  /// 当前 Host 是否支持永久删除。
  Future<bool> supportsDeletion() async {
    try {
      return await _client.supportsSessionDeletion();
    } on Object {
      return false;
    }
  }

  /// 归档 / 取消归档（`workspace/archiveSession` 等）。
  Future<void> archiveSession(String sessionId, {bool archived = true, bool? stopActivity}) =>
      guardApi(() async {
        final ids = archived
            ? await _client.archiveSession(sessionId, stopActivity: stopActivity)
            : await _client.unarchiveSession(sessionId);
        _archived = ids.toSet();
        _emit();
      });

  /// 从 WebView DOM 抓到的标题回填（0.2.3）。
  ///
  /// 官方标题由 LLM 异步生成、客户端本地 projections.apply，Host 不重推
  /// api-session/added，原生侧栏只能从 DOM 抓。只接受非空且与当前不同的值，
  /// 避免 2 秒轮询反复 _emit 造成列表抖动。
  void applyTitlesFromDom(Map<String, String> titles) {
    bool changed = false;
    titles.forEach((String id, String title) {
      final String trimmed = title.trim();
      if (trimmed.isEmpty || trimmed == '新会话' || trimmed == 'New session') return;
      if (_titleOverrides[id] == trimmed) return;
      _titleOverrides[id] = trimmed;
      changed = true;
    });
    if (changed) _emit();
  }

  /// 把会话标记为「已投入使用」（本地清 blank），不等 Host 帧。
  ///
  /// 官方 `dsh-api-session-controller/src/client/sessions/manager.ts:85` 有
  /// 「Local first-send flip: the sender clears blank without waiting for a host
  /// frame」——发第一条消息时本地立刻把 blank 清掉，这样切走后会话仍留在侧栏。
  /// 我们的消息是 WebView 里的官方页面发的、拿不到那个即时信号，只能在用户
  /// 「从某个会话切走」时补做这一步：用户已经从它切走，说明它不是空会话。
  /// 修的是「新会话发消息→回复期间切走→该会话从侧栏消失」的竞态。
  void markEngaged(String sessionId) {
    final dsh.SessionSummary? raw = _raw[sessionId];
    if (raw == null || !raw.blank) return;
    _raw[sessionId] = raw.copyWith(blank: false); // 照官方 engaged：本地先清 blank。
    _emit();
  }

  /// 置顶 / 取消置顶（`workspace/pinSession` / `workspace/unpinSession`）。
  Future<void> pinSession(String sessionId, {bool pinned = true}) => guardApi(() async {
    final ids = pinned ? await _client.pinSession(sessionId) : await _client.unpinSession(sessionId);
    _pinned = List<String>.of(ids); // Host 返回「最近置顶排最前」的有序数组。
    _emit();
  });

  /// 交互激活：打开会话时请求 Host 提升其后台优先级。
  ///
  /// `activateSessionForInteraction` 需要一个当前 follow 的 [SessionFollowEpoch]
  /// 以及与 mux 同一代的连接；本层不持有 follow，所以在拿不到 epoch 时只做
  /// 一次 `session/follow` 的主动激活请求（与官方 `activate: true` 等价）。
  /// 返回 true 表示 Host 接受了这次激活。
  Future<bool> activateSession(String sessionId) => guardApi(() async {
    final epoch = SessionFollowEpoch(generation: _client.mux.generation);
    final activated = await _client.activateSessionForInteraction(
      sessionId,
      epoch: epoch,
      allowed: () => _client.mux.state == DshConnectionState.connected,
    );
    if (!activated) {
      // 该 Host 版本不在白名单（见 session_activation.dart 的 release 检查）：
      // 不是错误，只是不需要激活。
      return false;
    }
    return true;
  });

  Future<void> _reloadIntoMemory() async {
    try {
      await _loadSessions();
      _emit();
    } on Object {
      // 刷新失败由下一次 watch/refresh 兜底。
    }
  }

  /// 释放内部流（不关闭 [DshClient]，那是 host 层的职责）。
  Future<void> dispose() async {
    _stopped = true;
    await _workspaceSub?.cancel();
    await _eventSub?.cancel();
    await _out?.close();
    _out = null;
  }
}
