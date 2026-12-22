/// 告警控制器：按当前连接挂 HostAlertTracker，收告警 → 投递决策 → 系统通知；
/// 收撤回 → 取消通知；点击通知 → 切到对应主机 + 会话。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dsh_client/dsh_client.dart' show DshClient;

import '../host/host_providers.dart' show activeHostProvider, hostsProvider;
import '../host/host_profile.dart' show HostProfile;
import '../shell/app_connection.dart' show connectedClientProvider;
import '../shell/diag.dart' show diag, diagError;
import '../sidebar/sidebar_providers.dart' show activeSessionProvider;
import 'alert_model.dart' show ChatAlert;
import 'alert_source.dart' show AlertSource, DshAlertSource;
import 'alert_tracker.dart' show HostAlertTracker;
import 'notify_channel.dart' show NotifyChannel, NotifyTap, notifyGroup;
import 'notify_delivery.dart' show AlertDelivery, deliveryFor, notifyPrefsProvider, postFor;
import 'notify_lifecycle.dart' show appForegroundProvider;

/// 通知通道 provider（测试可 override）。
final notifyChannelProvider = Provider<NotifyChannel>((ref) => NotifyChannel());

/// 告警源工厂（测试可 override）。
final alertSourceFactoryProvider = Provider<AlertSource Function(DshClient client)>((ref) {
  return (DshClient client) => DshAlertSource(client);
});

/// 告警控制器：状态本身无意义，挂 `ref.watch(chatAlertsProvider)` 即可保持存活。
class ChatAlertsController extends Notifier<Object?> {
  HostAlertTracker? _tracker;
  StreamSubscription<NotifyTap>? _tapSub;

  @override
  Object? build() {
    // 连接变化：卸旧 tracker、挂新 tracker。
    ref.listen<AsyncValue<DshClient?>>(connectedClientProvider,
        (_, AsyncValue<DshClient?> next) {
      final DshClient? client = next.value;
      _detachTracker();
      if (client != null) _attachTracker(client);
    });
    // ref.listen 只在「未来变化」触发：controller 创建时若已经连着主机，
    // 上面那条不会触发，必须主动读一次当前连接挂 tracker（否则通知全程不工作）。
    final DshClient? current = ref.read(connectedClientProvider).value;
    if (current != null) _attachTracker(current);
    ref.listen(activeHostProvider, (_, _) => _detachTracker());
    ref.onDispose(() {
      _detachTracker();
      unawaited(_tapSub?.cancel());
    });
    return null;
  }

  void _attachTracker(DshClient client) {
    try {
      final String hostId = ref.read(activeHostProvider)?.id ?? '';
      if (hostId.isEmpty) return;
      final AlertSource source = ref.read(alertSourceFactoryProvider)(client);
      _tracker = HostAlertTracker(
        hostId: hostId,
        source: source,
        onAlert: _onAlert,
        onWithdraw: (String host, String session, String key) {
          unawaited(ref.read(notifyChannelProvider).cancel(notifyGroup(host, session), key));
        },
        onSessionGone: (String host, String session) {
          unawaited(ref.read(notifyChannelProvider).cancelGroup(notifyGroup(host, session)));
        },
      )..start();
      diag('notify', 'tracker attached', 'host=$hostId');
    } on Object catch (error) {
      diagError('notify', 'attach tracker failed', error);
    }
  }

  void _detachTracker() {
    final HostAlertTracker? tracker = _tracker;
    if (tracker == null) return;
    _tracker = null;
    unawaited(tracker.dispose());
    diag('notify', 'tracker detached');
  }

  void _onAlert(ChatAlert alert) {
    final AlertDelivery delivery = deliveryFor(
      alert,
      prefs: ref.read(notifyPrefsProvider),
      foreground: ref.read(appForegroundProvider),
      viewedHostId: ref.read(activeHostProvider)?.id,
      viewedSessionId: ref.read(activeSessionProvider),
    );
    if (delivery == AlertDelivery.none) return;
    final post = postFor(alert);
    diag('notify', 'post', 'kind=${alert.kind.name} session=${alert.sessionId}');
    unawaited(ref.read(notifyChannelProvider).show(
          group: post.group,
          key: post.key,
          attention: post.attention,
          title: post.title,
          text: post.text,
          publicText: post.publicText,
          sessionId: post.sessionId,
          host: post.host,
          kind: post.kind,
          eventId: post.eventId,
          canApprove: post.canApprove,
          fullText: post.fullText,
        ));
  }

  /// 点击通知：切到对应主机 + 会话。
  void open(String hostId, String sessionId) {
    final String? currentHostId = ref.read(activeHostProvider)?.id;
    if (currentHostId != hostId && hostId.isNotEmpty) {
      // 单连接 App：通知主机与当前不同时必须真切换，否则会打开错误会话。
      unawaited(() async {
        try {
          final List<HostProfile> hosts = await ref.read(hostsProvider.future);
          final HostProfile? target = hosts
              .where((HostProfile host) => host.id == hostId)
              .cast<HostProfile?>()
              .firstOrNull;
          if (target != null) {
            await ref.read(activeHostProvider.notifier).activate(target);
          } else {
            diag('notify', 'open host not found', 'id=$hostId');
          }
        } on Object catch (error) {
          diagError('notify', 'open host failed', error);
        }
      }());
    }
    ref.read(activeSessionProvider.notifier).state = sessionId;
  }
}

final chatAlertsProvider = NotifierProvider<ChatAlertsController, Object?>(
  ChatAlertsController.new,
  name: 'chatAlerts',
);

/// 只 watch 一个 getter 来保持 controller 存活（供 ChatAlertHost 用）。
void keepChatAlertsAlive(WidgetRef ref) {
  ref.watch(chatAlertsProvider.select((_) => null));
}
