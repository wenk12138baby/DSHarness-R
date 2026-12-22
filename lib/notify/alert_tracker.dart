/// 把一台主机的 `$events` 变成 ChatAlert（照抄 dsh-go `HostAlertTracker`，
/// 删掉宠物气泡 / 手机操控分支；保留 5 类映射、三层去重、子会话归根、落沿回读）。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart'
    show
        ApprovalRequest,
        ApprovalRequestedEvent,
        HostEvent,
        HostReadyEvent,
        HostRequestCancelledEvent,
        SessionAddedEvent,
        SessionRemovedEvent,
        SessionStatusEvent,
        SessionSummary,
        UserQuestionRequest,
        UserQuestionRequestedEvent;

import 'alert_model.dart' show AlertKind, ChatAlert, turnKey;
import 'alert_source.dart' show AlertSource, TurnOutcome;
import 'alert_text.dart' show alertTitle, approvalPreview, approvalText, snippet;

/// 一台主机的告警追踪器。
class HostAlertTracker {
  HostAlertTracker({
    required this.hostId,
    required this.source,
    required this.onAlert,
    required this.onWithdraw,
    required this.onSessionGone,
    this.announceDelay = const Duration(milliseconds: 800),
    this.reconcileDelay = const Duration(seconds: 3),
  });

  final String hostId;
  final AlertSource source;
  final void Function(ChatAlert alert) onAlert;

  /// 请求类告警失效（被别处答掉 / 撤销 / 重连后未重投）。
  final void Function(String hostId, String sessionId, String key) onWithdraw;
  final void Function(String hostId, String sessionId) onSessionGone;

  final Duration announceDelay;
  final Duration reconcileDelay;

  StreamSubscription<HostEvent>? _sub;
  Timer? _reconcile;
  bool _disposed = false;

  final Map<String, SessionSummary> _sessions = {};
  final Map<String, bool> _running = {};
  final Map<String, int> _statusRevision = {};
  final Set<String> _pendingIdle = {};
  int _revision = 0;
  int _generation = 0;

  /// 已知 pending 请求：eventId → 它告警的（根）会话。
  final Map<String, String> _requests = {};

  /// 已带按钮告警的审批：eventId → request。
  final Map<String, ApprovalRequest> _approvals = {};

  /// 已告警的请求：eventId → alert（供 reannounce / withdraw）。
  final Map<String, ChatAlert> _requestAlerts = {};

  /// 请求代次：重连后旧 scope 全部作废。
  final Map<String, Object> _requestScopes = {};

  /// pending 提问：eventId → request。
  final Map<String, UserQuestionRequest> _questions = {};

  /// turn end 已告警：sessionId@seq。
  final Set<String> _turnsSeen = {};

  Set<String> _stale = const {};
  Future<void>? _listing;

  void start() {
    _sub = source.events.listen(_onEvent, onError: (Object _) {});
    for (final pending in source.pendingRequests) {
      _onEvent(pending);
    }
    if (source.connected) unawaited(_resync(seedOnly: true));
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconcile?.cancel();
    await _sub?.cancel();
  }

  /// 当前仍有效的请求 scope（重连 / stale 后为 null）。
  Object? requestScope(String eventId) =>
      _disposed || !source.connected || _stale.contains(eventId)
          ? null
          : _requestScopes[eventId];

  void _onEvent(HostEvent event) {
    if (_disposed) return;
    switch (event) {
      case HostReadyEvent():
        _generation++;
        _requestScopes.clear();
        _approvals.clear();
        _questions.clear();
        _requestAlerts.clear();
        // 仍 pending 的请求会随 ready 重投；3s 内没重投的视为已解决。
        _stale = {..._requests.keys};
        _reconcile?.cancel();
        _reconcile = Timer(reconcileDelay, _dropStale);
        unawaited(_resync());
      case ApprovalRequestedEvent(:final request):
        _onRequest(request.eventId, request.sessionId, AlertKind.approval,
            approvalText(request), approval: request);
      case UserQuestionRequestedEvent(:final request):
        _onRequest(request.eventId, request.sessionId, AlertKind.question,
            questionTextOf(request), question: request);
      case HostRequestCancelledEvent(:final eventId):
        _approvals.remove(eventId);
        _requestScopes.remove(eventId);
        _questions.remove(eventId);
        _requestAlerts.remove(eventId);
        final String? session = _requests.remove(eventId);
        if (session != null) onWithdraw(hostId, session, eventId);
      case SessionStatusEvent(:final sessionId, :final running):
        final bool? was = _running[sessionId];
        _running[sessionId] = running;
        if (running || was != false) _statusRevision[sessionId] = ++_revision;
        if (running) {
          _pendingIdle.remove(sessionId);
        } else if (was != false) {
          _pendingIdle.add(sessionId);
          unawaited(_onIdle(sessionId));
        }
      case SessionAddedEvent(:final summary):
        _sessions[summary.sessionId] = summary;
      case SessionRemovedEvent(:final sessionId):
        _sessions.remove(sessionId);
        _running.remove(sessionId);
        _statusRevision[sessionId] = ++_revision;
        _pendingIdle.remove(sessionId);
        _requests.removeWhere((_, String s) => s == sessionId);
        _approvals.removeWhere((String id, _) => !_requests.containsKey(id));
        _requestScopes.removeWhere((String id, _) => !_requests.containsKey(id));
        _questions.removeWhere((String id, _) => !_requests.containsKey(id));
        _requestAlerts.removeWhere((String id, _) => !_requests.containsKey(id));
        onSessionGone(hostId, sessionId);
      default:
        break;
    }
  }

  void _dropStale() {
    for (final String id in _stale) {
      _approvals.remove(id);
      _requestScopes.remove(id);
      _questions.remove(id);
      _requestAlerts.remove(id);
      final String? session = _requests.remove(id);
      if (session != null) onWithdraw(hostId, session, id);
    }
    _stale = const {};
  }

  void _onRequest(
    String eventId,
    String agentId,
    AlertKind kind,
    String text, {
    ApprovalRequest? approval,
    UserQuestionRequest? question,
  }) {
    _stale = _stale.difference(<String>{eventId});
    if (_requestScopes.containsKey(eventId)) return;
    // 重连重投的 pending 也会走这里，onAlert 由原生 tag/id 覆盖，不会重复弹。
    final Object scope = _requestScopes[eventId] = Object();
    bool current() => !_disposed && identical(_requestScopes[eventId], scope);
    _requests[eventId] = agentId;
    unawaited(() async {
      if (announceDelay > Duration.zero) {
        await Future<void>.delayed(announceDelay);
      }
      final String root = await _rootOf(agentId);
      if (!current()) return;
      _requests[eventId] = root;

      // 按钮只在能精确说出批准什么时给（3s 超时读不到就不给）。
      ({String text, String fullText})? preview;
      if (approval != null) {
        try {
          final call = await source.approvalCall(approval).timeout(const Duration(seconds: 3));
          if (!current()) return;
          preview = approvalPreview(approval, call);
        } on Object {
          // 读不到：通知仍能打开会话。
        }
        if (!current()) return;
        if (preview != null) _approvals[eventId] = approval;
      }
      if (question != null) _questions[eventId] = question;

      final ChatAlert alert = ChatAlert(
        hostId: hostId,
        sessionId: root,
        kind: kind,
        key: eventId,
        title: alertTitle(_sessions[root]?.title),
        text: preview?.text ?? text,
        fullText: preview?.fullText,
        canApprove: preview != null,
        eventId: eventId,
      );
      _requestAlerts[eventId] = alert;
      onAlert(alert);
      // reannounce 与首次告警都是同一条：去重由原生 tag/id 覆盖处理。
    }());
  }

  Future<void> _onIdle(String sessionId) async {
    final int? revision = _statusRevision[sessionId];
    final int generation = _generation;
    bool current() =>
        !_disposed &&
        source.connected &&
        _generation == generation &&
        _running[sessionId] == false &&
        _statusRevision[sessionId] == revision;
    final SessionSummary? info = await _info(sessionId);
    if (!current()) return;
    if (info?.isSubagent ?? false) {
      _pendingIdle.remove(sessionId);
      return;
    }
    TurnOutcome? outcome;
    try {
      outcome = await source.lastTurn(sessionId);
    } on Object {
      // Host 中途断了：没有可靠信息可说。
    }
    if (!current()) return;
    _pendingIdle.remove(sessionId);
    if (outcome == null) return;
    if (!_turnsSeen.add('$sessionId@${outcome.seq}')) return;
    onAlert(ChatAlert(
      hostId: hostId,
      sessionId: sessionId,
      kind: outcome.kind,
      key: turnKey,
      title: alertTitle(outcome.title ?? info?.title),
      text: outcome.text,
      turnEndKind: outcome.reason.kind,
      reply: outcome.kind == AlertKind.done ? snippet(outcome.reply, max: 200) : null,
    ));
  }

  /// 重连补报：断线期间结束的会话（之前 running、现在 idle）按落沿处理。
  Future<void> _resync({bool seedOnly = false}) async {
    final int revision = _revision;
    final int generation = _generation;
    final List<SessionSummary> list;
    try {
      list = await source.listSessions();
    } on Object {
      return;
    }
    if (_disposed || generation != _generation) return;
    final List<String> missed = <String>[];
    for (final SessionSummary s in list) {
      if ((_statusRevision[s.sessionId] ?? 0) > revision) continue;
      _sessions[s.sessionId] = s;
      if (!seedOnly && !s.running &&
          (_running[s.sessionId] == true || _pendingIdle.contains(s.sessionId))) {
        missed.add(s.sessionId);
      }
      _running[s.sessionId] = s.running;
      _statusRevision[s.sessionId] = ++_revision;
      if (s.running) _pendingIdle.remove(s.sessionId);
    }
    for (final String id in missed) {
      _pendingIdle.add(id);
      unawaited(_onIdle(id));
    }
  }

  Future<SessionSummary?> _info(String sessionId) async {
    final SessionSummary? known = _sessions[sessionId];
    if (known != null) return known;
    _listing ??= () async {
      try {
        for (final SessionSummary s in await source.listSessions()) {
          _sessions[s.sessionId] = s;
          _running.putIfAbsent(s.sessionId, () => s.running);
        }
      } on Object {
        // 未知仍未知：当作顶层会话。
      }
    }();
    await _listing;
    _listing = null;
    return _sessions[sessionId];
  }

  /// 子代理的请求归到根会话。
  Future<String> _rootOf(String sessionId) async {
    String id = sessionId;
    for (int depth = 0; depth < 8; depth++) {
      final SessionSummary? info = await _info(id);
      final String? parent = info?.parentSessionId;
      if (info == null || !info.isSubagent || parent == null || parent.isEmpty) return id;
      id = parent;
    }
    return id;
  }
}

/// questionText 的 R 侧包装：UserQuestionRequest.questions 是 `List<UserQuestion>`。
String questionTextOf(UserQuestionRequest request) {
  if (request.questions.isEmpty) return '问你一个问题';
  final String first = snippet(request.questions.first.question, max: 90) ?? '问你一个问题';
  return request.questions.length > 1
      ? '问你：$first（共 ${request.questions.length} 个）'
      : '问你：$first';
}
