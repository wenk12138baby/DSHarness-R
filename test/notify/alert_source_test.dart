/// turn/end 回读纯函数测试（照抄 dsh-go outcomeFromEvents 的测试意图）。
library;

import 'package:dsh_client/dsh_client.dart'
    show
        AssistantMessageEvent,
        Message,
        SessionLogEvent,
        TurnEndedEvent,
        TurnEndReason,
        TurnStartedEvent;
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/notify/alert_model.dart' show AlertKind;
import 'package:deepseek_harness_r/notify/alert_source.dart'
    show TurnOutcome, outcomeFromEvents;

final DateTime _t = DateTime.fromMillisecondsSinceEpoch(1000);

AssistantMessageEvent _assistant(int seq, String text) => AssistantMessageEvent(
      seq,
      _t,
      const <String, Object?>{},
      turn: 1,
      step: 1,
      message: Message.fromJson(<String, Object?>{
        'role': 'assistant',
        'content': <Map<String, Object?>>[
          <String, Object?>{'type': 'text', 'text': text},
        ],
      }),
    );

void main() {
  group('outcomeFromEvents', () {
    test('completed：最后一条 assistant 文本作为 reply', () {
      final List<SessionLogEvent> events = <SessionLogEvent>[
        _assistant(1, '你好世界'),
        TurnEndedEvent(2, _t, const <String, Object?>{}, turn: 1,
            reason: const TurnEndReason('completed')),
      ];
      final TurnOutcome? out = outcomeFromEvents(events, title: '标题');
      expect(out, isNotNull);
      expect(out!.seq, 2);
      expect(out.reason.kind, 'completed');
      expect(out.reply, '你好世界');
      expect(out.title, '标题');
      expect(out.kind, AlertKind.done);
      expect(out.text, '已完成 · 你好世界');
    });

    test('新一轮 TurnStartedEvent 清空上一轮的 end', () {
      final List<SessionLogEvent> events = <SessionLogEvent>[
        TurnEndedEvent(1, _t, const <String, Object?>{}, turn: 1,
            reason: const TurnEndReason('completed')),
        TurnStartedEvent(2, _t, const <String, Object?>{}, turn: 2),
      ];
      expect(outcomeFromEvents(events), isNull);
    });

    test('无 turn/end → null', () {
      expect(outcomeFromEvents(<SessionLogEvent>[_assistant(1, 'hi')]), isNull);
    });

    test('aborted → stopped', () {
      final TurnOutcome out = outcomeFromEvents(<SessionLogEvent>[
        TurnEndedEvent(3, _t, const <String, Object?>{}, turn: 1,
            reason: const TurnEndReason('aborted')),
      ])!;
      expect(out.kind, AlertKind.stopped);
      expect(out.text, '已停下');
    });
  });
}
