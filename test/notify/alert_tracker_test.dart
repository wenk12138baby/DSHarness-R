/// HostAlertTracker 纯 Dart 测试（FakeAlertSource 驱动，不依赖 Flutter / 真机）。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart'
    show
        ApprovalRequest,
        ApprovalRequestedEvent,
        HostEvent,
        HostRequestCancelledEvent,
        SessionStatusEvent,
        SessionRemovedEvent,
        SessionSummary,
        SessionProjections,
        ToolCallPart,
        TurnEndReason,
        UserQuestion,
        UserQuestionRequest,
        UserQuestionRequestedEvent;
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/notify/alert_model.dart'
    show AlertKind, ChatAlert;
import 'package:deepseek_harness_r/notify/alert_source.dart'
    show AlertSource, TurnOutcome;
import 'package:deepseek_harness_r/notify/alert_tracker.dart' show HostAlertTracker;

/// 可控假源：不走网络，事件由测试 emit。
class FakeAlertSource implements AlertSource {
  final StreamController<HostEvent> _events = StreamController<HostEvent>.broadcast();
  final List<HostEvent> _pending = <HostEvent>[];
  final Map<String, SessionSummary> sessions = <String, SessionSummary>{};
  final Map<String, TurnOutcome> turns = <String, TurnOutcome>{};

  @override
  bool connected = true;

  @override
  Stream<HostEvent> get events => _events.stream;

  @override
  List<HostEvent> get pendingRequests => _pending;

  @override
  Future<List<SessionSummary>> listSessions() async => sessions.values.toList();

  @override
  Future<TurnOutcome?> lastTurn(String sessionId) async => turns[sessionId];

  @override
  Future<ToolCallPart?> approvalCall(ApprovalRequest request) async => null;

  void emit(HostEvent event) => _events.add(event);
}

SessionSummary _session(String id, {String title = '', String? parent, bool subagent = false}) =>
    SessionSummary(
      sessionId: id,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(1000),
      running: false,
      blank: false,
      agentAvailable: false,
      origin: subagent ? 'subagent' : null,
      parentSessionId: parent,
      projections: SessionProjections(0, <String, Object?>{'title': title}),
    );

ApprovalRequest _approval(String eventId, String sessionId, {String reason = ''}) =>
    ApprovalRequest.fromWaterfall(eventId, sessionId, <String, Object?>{
      'toolName': 'bash',
      'reason': reason,
      'displayReason': <String, Object?>{'zh-CN': reason},
    });

void main() {
  late FakeAlertSource source;
  late List<ChatAlert> alerts;
  late List<String> withdrawn;
  late HostAlertTracker tracker;

  HostAlertTracker start() {
    tracker = HostAlertTracker(
      hostId: 'h1',
      source: source,
      onAlert: alerts.add,
      onWithdraw: (_, String session, String key) => withdrawn.add('$session@$key'),
      onSessionGone: (String host, String session) {},
      announceDelay: Duration.zero,
      reconcileDelay: const Duration(milliseconds: 20),
    )..start();
    return tracker;
  }

  setUp(() {
    source = FakeAlertSource()
      ..sessions['s1'] = _session('s1', title: '修复登录按钮')
      ..sessions['s2'] = _session('s2', title: '设置页深色模式');
    alerts = <ChatAlert>[];
    withdrawn = <String>[];
  });

  tearDown(() => tracker.dispose());

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  group('请求类告警', () {
    test('审批 → 一条 approval，标题取会话标题、正文取动词+reason', () async {
      start();
      source.emit(ApprovalRequestedEvent(
        _approval('e1', 's1', reason: 'escalate to full access'),
      ));
      await settle();
      expect(alerts, hasLength(1));
      final ChatAlert alert = alerts.single;
      expect(alert.kind, AlertKind.approval);
      expect(alert.sessionId, 's1');
      expect(alert.key, 'e1');
      expect(alert.title, '修复登录按钮');
      expect(alert.text, '等你确认：运行命令 · escalate to full access');
      expect(alert.canApprove, isFalse); // 无精确 tool call → 不给按钮
    });

    test('同一 eventId 重投 → 不重复告警', () async {
      start();
      final ApprovalRequest request = _approval('e1', 's1');
      source.emit(ApprovalRequestedEvent(request));
      await settle();
      source.emit(ApprovalRequestedEvent(request));
      await settle();
      expect(alerts, hasLength(1));
    });

    test('提问 → 一条 question，多问带数量', () async {
      start();
      final UserQuestionRequest request = UserQuestionRequest(
        eventId: 'q1',
        sessionId: 's2',
        questions: <UserQuestion>[
          const UserQuestion(id: '1', question: '用 SQLite 还是 Postgres？'),
          const UserQuestion(id: '2', question: '要不要加索引？'),
        ],
      );
      source.emit(UserQuestionRequestedEvent(request));
      await settle();
      expect(alerts.single.kind, AlertKind.question);
      expect(alerts.single.text, '问你：用 SQLite 还是 Postgres？（共 2 个）');
    });

    test('cancel → withdraw，不再告警', () async {
      start();
      source.emit(ApprovalRequestedEvent(_approval('e1', 's1')));
      await settle();
      source.emit(const HostRequestCancelledEvent('e1'));
      await settle();
      expect(withdrawn, <String>['s1@e1']);
    });
  });

  group('轮次落沿告警', () {
    test('running→idle + lastTurn completed → done', () async {
      start();
      source.turns['s1'] = TurnOutcome(
        seq: 5,
        reason: const TurnEndReason('completed'),
        reply: '修复好了',
        title: '修复登录按钮',
      );
      source.emit(const SessionStatusEvent('s1', true));
      await settle();
      source.emit(const SessionStatusEvent('s1', false));
      await settle();
      expect(alerts, hasLength(1));
      expect(alerts.single.kind, AlertKind.done);
      expect(alerts.single.text, '已完成 · 修复好了');
      expect(alerts.single.key, 'turn');
    });

    test('同一 seq 不重复告警', () async {
      start();
      source.turns['s1'] = TurnOutcome(
        seq: 5,
        reason: const TurnEndReason('completed'),
        title: '修复登录按钮',
      );
      for (int i = 0; i < 2; i++) {
        source.emit(const SessionStatusEvent('s1', true));
        await settle();
        source.emit(const SessionStatusEvent('s1', false));
        await settle();
      }
      // 两轮里第一轮会告警一次；第二轮若 seq 相同会被 _turnsSeen 拦掉。
      expect(alerts.where((ChatAlert a) => a.kind == AlertKind.done).length, 1);
    });

    test('子代理的落沿不告警', () async {
      start();
      source.sessions['sub1'] = _session('sub1', title: '子任务', subagent: true);
      source.turns['sub1'] = TurnOutcome(
        seq: 1,
        reason: const TurnEndReason('completed'),
        title: '子任务',
      );
      source.emit(const SessionStatusEvent('sub1', true));
      await settle();
      source.emit(const SessionStatusEvent('sub1', false));
      await settle();
      expect(alerts, isEmpty);
    });
  });

  group('会话移除', () {
    test('SessionRemoved → 清理 pending 请求，不崩', () async {
      start();
      source.emit(ApprovalRequestedEvent(_approval('e1', 's1')));
      await settle();
      expect(alerts, hasLength(1));
      // dsh-go 语义：会话移除只清状态 + onSessionGone，不额外 withdraw。
      source.emit(SessionRemovedEvent('s1'));
      await settle();
      expect(tracker.requestScope('e1'), isNull, reason: '请求代次已作废');
    });
  });
}
