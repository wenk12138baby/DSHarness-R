/// 侧边栏会话「通知态」：待审批 / 待提问 / 运行结束。
///
/// ## 官方判定依据（0.2.2-rc.5）
///
/// * 官方侧边栏每行的状态点来自 `dsh-client-ui-workspace/src/client/rows/Rows.tsx:381-433`
///   的 `sessionStatuses()`：优先级是
///   1. `node.pendingInteraction`（`approval` / `plan-review` / `question`）→ 待审批 / 计划待确认 / 待回答；
///   2. `node.running` → 运行中；
///   3. `node.completed` → 绿点「已完成」；
///   4. 否则 idle。
/// * `pendingInteraction` 由 `dsh-client-ui-session/src/client/index.ts:498-512, 720-730`
///   的 status store 汇总：各「pending domain」把当前的 `SessionPendingInteraction`
///   投影到 `sessionId` 上；审批域来自 `approval/request`，提问域来自
///   `user-questions/request`（`dsh-client-ui-approval/src/client/index.ts:107-109`、
///   `dsh-client-ui-user-questions/src/client/index.ts:401-403`）。
/// * `completed` 是 `completionUnread`：`observeRunning()`（同文件 `:512-518`）
///   在 `running` 由 true 变 false、且该会话不是当前主视图时置位；`running` 再次
///   变 true 或打开会话时清除。
///
/// ## 本层的映射
///
/// `$events` 上拿得到的是 Host 转发的原始事件（`dsh_client` 的 `models.dart:1912-2036`）：
///
/// | `$events` 帧 | dsh_client 类型 | 本层判定 |
/// |---|---|---|
/// | `waterfall` / `approval/request` | `ApprovalRequestedEvent` | 该 `request.sessionId`（= `agentId`）→ **pending** |
/// | `waterfall` / `user-questions/request` | `UserQuestionRequestedEvent` | 同上 → **pending**（`intent.kind == 'plan-review'` 也归 pending） |
/// | `emit` / `api-session/status` | `SessionStatusEvent(sessionId, running)` | running true→false → **done**；变 true → 清 done |
/// | `cancel` | `HostRequestCancelledEvent(eventId)` | 撤销该次 pending（别处已答/撤回） |
/// | `emit` / `api-session/removed` | `SessionRemovedEvent` | 整条记录删除 |
///
/// `api-session/status` 只有 running，**没有**审批/提问字段，所以 pending 只能从
/// 上述两个 waterfall 事件（以及它们的 cancel）推出来。官方的
/// `pendingInteraction` 也就是这两条流汇总的结果，本层等价。
///
/// 通知态的「已读」由用户在 UI 上打开会话时调用 [SessionStatusRepository.clear]
/// 完成（官方是 `isMain()` / 打开会话时清 `completionUnread`）。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';

import 'api_exceptions.dart';
import 'session_repository.dart';

/// 一个会话在侧边栏上的通知态。
enum SessionNotice {
  /// 没有需要注意的事情（默认）。
  none,

  /// 有待处理事件：权限审批（`approval/request`）或 Agent 提问
  /// （`user-questions/request`，含 `plan-review` 意图）。
  pending,

  /// 会话运行结束（running true → false），用户还没点开看。
  done,
}

/// 把 `$events` 事件流聚合成「会话 id → 通知态」。
///
/// 只订阅一条 `$events`；[watch] 可被多个 UI 同时订阅（广播），每个订阅者先拿到
/// 当前快照，再拿到增量。
class SessionStatusRepository {
  SessionStatusRepository(this._client, this.sessions) {
    _out = StreamController<Map<String, SessionNotice>>.broadcast();
  }

  final DshClient _client;

  /// 侧边栏的会话仓库；保留引用供 UI 把通知态与会话行对齐
  /// （子会话是否可见等由它决定），本层不改它的状态。
  final SessionRepository sessions;

  /// 已知 running 状态（`api-session/status` 与 `api-session/added` 维护）。
  final Map<String, bool> _running = {};

  /// 会话 → 未处理完的 pending 事件 id 集合（一个会话可以同时有多条审批）。
  final Map<String, Set<String>> _pending = {};

  /// 事件 id → 会话 id（`cancel` 帧只带 eventId）。
  final Map<String, String> _pendingEventSession = {};

  /// 运行结束且未读的会话。
  final Set<String> _done = {};

  late final StreamController<Map<String, SessionNotice>> _out;
  StreamSubscription<HostEvent>? _eventSub;
  bool _started = false;
  bool _stopped = false;

  /// 当前所有会话的通知态快照（不可变副本）。
  Map<String, SessionNotice> get current => Map<String, SessionNotice>.unmodifiable(_snapshot());

  /// 变更流：首帧是当前快照，之后每次变化一帧。
  Stream<Map<String, SessionNotice>> watch() {
    _ensureStarted();
    final controller = _out;
    return () async* {
      yield Map<String, SessionNotice>.unmodifiable(_snapshot());
      if (!_stopped) yield* controller.stream;
    }();
  }

  /// 用户点开某会话后调用：清掉它的 pending 与 done。
  void clear(String sessionId) {
    final removed = _pending.remove(sessionId);
    if (removed != null) {
      for (final eventId in removed) {
        _pendingEventSession.remove(eventId);
      }
    }
    final hadDone = _done.remove(sessionId);
    if (removed != null || hadDone) _emit();
  }

  /// 释放 `$events` 订阅（不关闭 [DshClient]）。
  Future<void> dispose() async {
    _stopped = true;
    await _eventSub?.cancel();
    _eventSub = null;
    await _out.close();
  }

  void _ensureStarted() {
    if (_started || _stopped) return;
    _started = true;
    _eventSub = _client.hostEvents.listen(_apply, onError: (Object error, StackTrace stackTrace) {
      if (!_out.isClosed) _out.addError(mapApiError(error), stackTrace);
    });
  }

  void _apply(HostEvent event) {
    switch (event) {
      case SessionAddedEvent(:final summary):
        _running[summary.sessionId] = summary.running;
      case SessionStatusEvent(:final sessionId, :final running):
        final previous = _running[sessionId];
        _running[sessionId] = running;
        if (running) {
          _done.remove(sessionId);
        } else if (previous == true) {
          // running true → false：会话跑完了（官方 `completionUnread`）。
          _done.add(sessionId);
        }
      case ApprovalRequestedEvent(:final request):
        _addPending(request.eventId, request.sessionId);
      case UserQuestionRequestedEvent(:final request):
        _addPending(request.eventId, request.sessionId);
      case HostRequestCancelledEvent(:final eventId):
        _dropPendingEvent(eventId);
      case SessionRemovedEvent(:final sessionId):
        _pending.remove(sessionId);
        _pendingEventSession.removeWhere((_, session) => session == sessionId);
        _running.remove(sessionId);
        _done.remove(sessionId);
      case SessionActivityEvent():
      case SessionErrorEvent():
      case SettingsUpdatedEvent():
      case CredentialUpdatedEvent():
      case HostReadyEvent():
      case UnknownHostEvent():
        return;
    }
    _emit();
  }

  void _addPending(String eventId, String sessionId) {
    if (eventId.isEmpty || sessionId.isEmpty) return;
    _pendingEventSession[eventId] = sessionId;
    (_pending[sessionId] ??= <String>{}).add(eventId);
    _done.remove(sessionId);
  }

  void _dropPendingEvent(String eventId) {
    final sessionId = _pendingEventSession.remove(eventId);
    if (sessionId == null) return;
    final events = _pending[sessionId];
    if (events == null) return;
    events.remove(eventId);
    if (events.isEmpty) _pending.remove(sessionId);
    _emit();
  }

  /// 快照覆盖「本层知道的全部会话」（`api-session/added` / `api-session/status`
  /// 报过的 id），没有通知的显式给 [SessionNotice.none]，UI 不必区分「缺失」与
  /// 「默认」。还没收到任何事件的会话不出现在表里。
  Map<String, SessionNotice> _snapshot() {
    final ids = <String>{..._running.keys, ..._pending.keys, ..._done};
    return {
      for (final id in ids)
        id: switch ((_pending[id]?.isNotEmpty ?? false, _done.contains(id))) {
          (true, _) => SessionNotice.pending,
          (false, true) => SessionNotice.done,
          _ => SessionNotice.none,
        },
    };
  }

  void _emit() {
    final out = _out;
    if (_stopped || out.isClosed) return;
    out.add(Map<String, SessionNotice>.unmodifiable(_snapshot()));
  }
}
