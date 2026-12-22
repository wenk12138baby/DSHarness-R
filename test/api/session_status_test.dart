import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/api/session_status.dart';

import 'support/fake_carrier.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Map<String, Object?> sessionRow(String id, {String? title, int updatedAt = 1000, bool running = false}) => {
  'sessionId': id,
  'updatedAt': updatedAt,
  'running': running,
  'blank': false,
  'agentAvailable': true,
  'projections': {
    'kind': 'cached',
    if (title != null) 'values': {'title': title},
  },
};

Future<(DshClient, FakeCarrier, SessionStatusRepository)> connect() async {
  final carrier = FakeCarrier(
    onCall: (endpoint, args) async => switch (endpoint) {
      'session/list' => {
        'ok': true,
        'value': {'items': <Object?>[]},
      },
      _ => {
        'ok': false,
        'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
      },
    },
  );
  final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
  final sessions = SessionRepository(client);
  final repository = SessionStatusRepository(client, sessions);
  return (client, carrier, repository);
}

/// 等 [states] 里出现满足 [predicate] 的一帧。
Future<void> waitFor(
  List<Map<String, SessionNotice>> states,
  bool Function(Map<String, SessionNotice> value) predicate, {
  String? reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    for (final state in states.reversed) {
      if (predicate(state)) return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('${reason ?? 'condition'} not met after ${states.length} frames');
}

/// 推一条审批 waterfall（`$events` 的 `waterfall` 帧）。
Map<String, Object?> approvalFrame(String eventId, String sessionId) => {
  'type': 'waterfall',
  'event': 'approval/request',
  'eventId': eventId,
  'agentId': sessionId,
  'request': {
    'toolName': 'bash',
    'callId': 'call-1',
  },
};

/// 推一条提问 waterfall。
Map<String, Object?> questionFrame(String eventId, String sessionId, {bool planReview = false}) => {
  'type': 'waterfall',
  'event': 'user-questions/request',
  'eventId': eventId,
  'agentId': sessionId,
  'request': {
    'questions': [
      {
        'id': 'q1',
        'question': '继续吗？',
        if (planReview) 'intent': {'kind': 'plan-review', 'approve': '继续'},
      },
    ],
  },
};

void main() {
  group('通知态', () {
    test('三种转换：none → pending（审批）→ pending（提问）→ done', () async {
      final (client, carrier, repository) = await connect();
      addTearDown(client.close);
      addTearDown(repository.dispose);

      final states = <Map<String, SessionNotice>>[];
      final sub = repository.watch().listen(states.add);
      addTearDown(sub.cancel);

      final link = carrier.link!;
      // 会话先出现（`api-session/added`），此时是 none。
      link.event({
        'type': 'emit',
        'event': 'api-session/added',
        'args': [sessionRow('s1', title: '一个会话')],
      });
      await waitFor(states, (s) => s['s1'] == SessionNotice.none, reason: '初态 none');

      // 审批请求 → pending。
      link.event(approvalFrame('evt-1', 's1'));
      await waitFor(states, (s) => s['s1'] == SessionNotice.pending, reason: '待审批');

      // 提问请求也归 pending（同一个会话可以叠加两条）。
      link.event(questionFrame('evt-2', 's1', planReview: true));
      await waitFor(states, (s) => s['s1'] == SessionNotice.pending, reason: '待提问仍是 pending');
      expect(repository.current['s1'], SessionNotice.pending);

      // 两条 pending 都撤销后回到 none（running 还停在 true）。
      link.event({
        'type': 'emit',
        'event': 'api-session/status',
        'args': ['s1', true],
      });
      link.event({'type': 'cancel', 'eventId': 'evt-1'});
      link.event({'type': 'cancel', 'eventId': 'evt-2'});
      await waitFor(states, (s) => s['s1'] == SessionNotice.none, reason: 'pending 全部撤销');

      // running true → false 才是 done。
      link.event({
        'type': 'emit',
        'event': 'api-session/status',
        'args': ['s1', false],
      });
      await waitFor(states, (s) => s['s1'] == SessionNotice.done, reason: '运行结束 done');
      expect(repository.current, {'s1': SessionNotice.done});
    });

    test('clear 把 pending / done 都清回 none', () async {
      final (client, carrier, repository) = await connect();
      addTearDown(client.close);
      addTearDown(repository.dispose);

      final states = <Map<String, SessionNotice>>[];
      final sub = repository.watch().listen(states.add);
      addTearDown(sub.cancel);

      final link = carrier.link!;
      link.event({
        'type': 'emit',
        'event': 'api-session/added',
        'args': [sessionRow('s1', title: 'A', running: true)],
      });
      link.event(approvalFrame('evt-1', 's1'));
      await waitFor(states, (s) => s['s1'] == SessionNotice.pending, reason: 'pending');

      repository.clear('s1');
      await waitFor(states, (s) => s['s1'] == SessionNotice.none, reason: 'clear 掉 pending');

      link.event({
        'type': 'emit',
        'event': 'api-session/status',
        'args': ['s1', true],
      });
      link.event({
        'type': 'emit',
        'event': 'api-session/status',
        'args': ['s1', false],
      });
      await waitFor(states, (s) => s['s1'] == SessionNotice.done, reason: 'done');

      repository.clear('s1');
      await waitFor(states, (s) => s['s1'] == SessionNotice.none, reason: 'clear 掉 done');
    });

    test('running 一直 false 不算 done（只有 true→false 才算）', () async {
      final (client, carrier, repository) = await connect();
      addTearDown(client.close);
      addTearDown(repository.dispose);

      final states = <Map<String, SessionNotice>>[];
      final sub = repository.watch().listen(states.add);
      addTearDown(sub.cancel);

      carrier.link!.event({
        'type': 'emit',
        'event': 'api-session/status',
        'args': ['s1', false],
      });
      await waitFor(states, (s) => s.containsKey('s1'), reason: '收到状态帧');
      expect(states.last['s1'], SessionNotice.none);
    });

    test('removed 丢掉该会话的所有通知', () async {
      final (client, carrier, repository) = await connect();
      addTearDown(client.close);
      addTearDown(repository.dispose);

      final states = <Map<String, SessionNotice>>[];
      final sub = repository.watch().listen(states.add);
      addTearDown(sub.cancel);

      final link = carrier.link!;
      link.event(approvalFrame('evt-1', 's1'));
      await waitFor(states, (s) => s['s1'] == SessionNotice.pending, reason: 'pending');

      link.event({
        'type': 'emit',
        'event': 'api-session/removed',
        'args': ['s1'],
      });
      await waitFor(states, (s) => !s.containsKey('s1'), reason: '移除后没有该会话');
    });

    test('watch 的每个订阅者都先拿到快照', () async {
      final (client, carrier, repository) = await connect();
      addTearDown(client.close);
      addTearDown(repository.dispose);

      final first = <Map<String, SessionNotice>>[];
      final sub1 = repository.watch().listen(first.add);
      addTearDown(sub1.cancel);

      carrier.link!.event(approvalFrame('evt-1', 's1'));
      await waitFor(first, (s) => s['s1'] == SessionNotice.pending, reason: '第一个订阅者');

      final second = <Map<String, SessionNotice>>[];
      final sub2 = repository.watch().listen(second.add);
      addTearDown(sub2.cancel);
      await waitFor(second, (s) => s['s1'] == SessionNotice.pending, reason: '新订阅者的快照');
    });
  });
}
