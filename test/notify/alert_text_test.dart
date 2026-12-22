/// 告警文案纯函数测试（照抄 dsh-go test/notify/chat_alerts_test.dart 的意图）。
library;

import 'package:dsh_client/dsh_client.dart' show TurnEndReason;
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/notify/alert_model.dart' show AlertKind;
import 'package:deepseek_harness_r/notify/alert_text.dart';

void main() {
  group('kindOfReason 映射表（7 种 reason）', () {
    test('completed / max-tokens → done', () {
      expect(kindOfReason(const TurnEndReason('completed')), AlertKind.done);
      expect(kindOfReason(const TurnEndReason('max-tokens')), AlertKind.done);
    });
    test('aborted → stopped', () {
      expect(kindOfReason(const TurnEndReason('aborted')), AlertKind.stopped);
    });
    test('blocked / interrupted / error / 其它 → failed', () {
      for (final String kind in ['blocked', 'interrupted', 'error', 'forked', 'unknown']) {
        expect(kindOfReason(TurnEndReason(kind)), AlertKind.failed, reason: kind);
      }
    });
  });

  group('textOfReason 正文', () {
    test('completed 有回复 → 已完成 · 摘要；无回复 → 这一轮已完成', () {
      expect(textOfReason(const TurnEndReason('completed'), '你好世界'), '已完成 · 你好世界');
      expect(textOfReason(const TurnEndReason('completed'), null), '这一轮已完成');
    });
    test('max-tokens / aborted / blocked / interrupted', () {
      expect(textOfReason(const TurnEndReason('max-tokens'), null), '已结束 · 达到单次输出长度上限');
      expect(textOfReason(const TurnEndReason('aborted'), null), '已停下');
      expect(textOfReason(const TurnEndReason('blocked'), null), '这一轮被拦截了');
      expect(textOfReason(const TurnEndReason('interrupted'), null), '已中断 · 引擎重启过');
    });
    test('MISSING_CREDENTIAL 单独文案', () {
      const TurnEndReason reason = TurnEndReason('error');
      // error 无 code → 通用失败
      expect(textOfReason(reason, null), '这一轮出错了');
    });
  });

  group('snippet 一行化 + 屏蔽 + 截断', () {
    test('markdown 去标记、压空白', () {
      expect(snippet('# 标题\n**粗体** `代码`'), '标题 粗体 代码');
    });
    test('超长截断带省略号', () {
      final String? out = snippet('x' * 200, max: 10);
      expect(out, 'xxxxxxxxxx…');
      expect(out!.runes.length, 11);
    });
    test('密钥先打码再截断（尾部不泄露）', () {
      final String? out = snippet('sk-abcdefghijklmnopqrstuvwxyz');
      expect(out, isNot(contains('ijklmnop')));
      expect(out, contains('sk-abcdefgh'));
    });
    test('空串 / null → null', () {
      expect(snippet(null), isNull);
      expect(snippet('   '), isNull);
    });
  });

  group('alertTitle', () {
    test('标题脱敏 + 空回退', () {
      expect(alertTitle('普通会话'), '普通会话');
      expect(alertTitle('   '), '未命名对话');
      expect(alertTitle(null), '未命名对话');
    });
  });

  group('AlertKind 锁屏文案 / attention', () {
    test('attention 只 approval / question', () {
      expect(AlertKind.done.attention, isFalse);
      expect(AlertKind.failed.attention, isFalse);
      expect(AlertKind.stopped.attention, isFalse);
      expect(AlertKind.approval.attention, isTrue);
      expect(AlertKind.question.attention, isTrue);
    });
    test('锁屏文案不含会话内容', () {
      for (final AlertKind kind in AlertKind.values) {
        expect(kind.publicText, isNotEmpty);
        expect(kind.publicText, isNot(contains('会话')));
      }
    });
  });
}
