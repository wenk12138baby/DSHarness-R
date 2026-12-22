/// 投递决策与 postFor 纯函数测试（照抄 dsh-go notify_state 测试意图）。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/notify/alert_model.dart' show AlertKind, ChatAlert;
import 'package:deepseek_harness_r/notify/notify_delivery.dart';

ChatAlert _alert(AlertKind kind, {String hostId = 'h1', String sessionId = 's1'}) => ChatAlert(
      hostId: hostId,
      sessionId: sessionId,
      kind: kind,
      key: 'turn',
      title: '标题',
      text: '正文',
    );

void main() {
  group('NotifyPrefs.allows', () {
    test('总开关关闭 → 所有类型都不允许', () {
      const NotifyPrefs prefs = NotifyPrefs(enabled: false);
      for (final AlertKind kind in AlertKind.values) {
        expect(prefs.allows(kind), isFalse, reason: kind.name);
      }
    });
    test('failed 与 stopped 共用一个开关', () {
      const NotifyPrefs prefs = NotifyPrefs(failed: false);
      expect(prefs.allows(AlertKind.failed), isFalse);
      expect(prefs.allows(AlertKind.stopped), isFalse);
      expect(prefs.allows(AlertKind.done), isTrue);
    });
    test('approval / question 独立开关', () {
      const NotifyPrefs prefs = NotifyPrefs(approval: false);
      expect(prefs.allows(AlertKind.approval), isFalse);
      expect(prefs.allows(AlertKind.question), isTrue);
    });
  });

  group('deliveryFor', () {
    const NotifyPrefs prefs = NotifyPrefs();

    test('后台 → system', () {
      expect(
        deliveryFor(_alert(AlertKind.done),
            prefs: prefs, foreground: false, viewedHostId: null, viewedSessionId: null),
        AlertDelivery.system,
      );
    });

    test('前台且正在看的会话 → none', () {
      expect(
        deliveryFor(_alert(AlertKind.done),
            prefs: prefs,
            foreground: true,
            viewedHostId: 'h1',
            viewedSessionId: 's1'),
        AlertDelivery.none,
      );
    });

    test('前台但不是当前会话 → none（R 前台不弹系统通知，靠侧栏圆点）', () {
      expect(
        deliveryFor(_alert(AlertKind.done),
            prefs: prefs,
            foreground: true,
            viewedHostId: 'h1',
            viewedSessionId: 's2'),
        AlertDelivery.none,
      );
    });

    test('开关关闭 → 后台也不弹', () {
      expect(
        deliveryFor(_alert(AlertKind.approval),
            prefs: const NotifyPrefs(approval: false),
            foreground: false,
            viewedHostId: null,
            viewedSessionId: null),
        AlertDelivery.none,
      );
    });
  });

  group('postFor', () {
    test('字段映射：attention / publicText / group', () {
      final ChatAlert alert = ChatAlert(
        hostId: 'h1',
        sessionId: 's1',
        kind: AlertKind.approval,
        key: 'e1',
        title: '标题',
        text: '等你确认：运行命令',
        eventId: 'e1',
        canApprove: true,
      );
      final post = postFor(alert);
      expect(post.group, 'h1|s1');
      expect(post.key, 'e1');
      expect(post.attention, isTrue);
      expect(post.publicText, '有一步等你确认');
      expect(post.canApprove, isTrue);
      expect(post.kind, 'approval');
    });
  });
}
