/// 通知的应用内一半：保持 controller 存活、喂前后台状态、路由通知点击、
/// 通知开启时自动启前台服务（用户 2026-12-06 决策）。宿主本身不画 UI——R
/// 侧栏已有通知圆点，不做应用内横幅（避免双重提示）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/permissions/permission_state.dart'
    show PermissionBridge, PermissionTriState;
import '../shell/diag.dart' show diag, diagError;
import 'alert_controller.dart' show chatAlertsProvider, notifyChannelProvider;
import 'notify_channel.dart' show NotifyTap;
import 'notify_delivery.dart' show chatOnScreenProvider, notifyPrefsProvider;
import 'notify_lifecycle.dart' show appForegroundProvider;

/// 放进主页 shell 一次即可。保持 alert controller 存活、接点击、联动保活。
class ChatAlertHost extends ConsumerStatefulWidget {
  const ChatAlertHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ChatAlertHost> createState() => _ChatAlertHostState();
}

class _ChatAlertHostState extends ConsumerState<ChatAlertHost> {
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<NotifyTap>? _taps;
  bool _lastEnabled = false;

  static bool _onScreen(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        ref.read(appForegroundProvider.notifier).state = _onScreen(state);
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(appForegroundProvider.notifier).state =
          _onScreen(WidgetsBinding.instance.lifecycleState);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 路由变化（推设置页 / 弹面板）时刷新「聊天页是否在最上层」。
    final bool current = ModalRoute.of(context)?.isCurrent ?? true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(chatOnScreenProvider.notifier).state = current;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_taps?.cancel());
    super.dispose();
  }

  /// 原生通道确认可用后才订阅点击（避免 Dart 先 listen 报错）。
  void _activate() {
    if (_taps != null) return;
    _taps = ref.read(notifyChannelProvider).taps.listen(_onTap);
  }

  Future<void> _onTap(NotifyTap tap) async {
    if (!mounted) return;
    diag('notify', 'tap', 'session=${tap.sessionId} host=${tap.host}');
    // 先收起一切浮层：抽屉 / 面板 / 设置页，回到主页。
    Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
    ref.read(chatAlertsProvider.notifier).open(tap.host, tap.sessionId);
  }

  /// 通知总开关变化 → 自动启动 / 停止前台服务（保活）。
  Future<void> _syncKeepAlive(bool enabled) async {
    try {
      final PermissionBridge bridge = PermissionBridge();
      if (enabled) {
        // 权限未授予时不能启前台服务：否则用户一进 App 就看到常驻通知栏，
        // 却收不到任何通知（Android 13+ 未授权时 notify 静默丢弃）。
        final PermissionTriState state = await bridge.check('notification');
        if (state != PermissionTriState.granted) {
          diag('notify', 'keepalive skipped', 'notification not granted');
          return;
        }
        await bridge.startKeepAlive();
      } else {
        await bridge.stopKeepAlive();
      }
      diag('notify', 'keepalive synced', 'enabled=$enabled');
    } on Object catch (error) {
      diagError('notify', 'keepalive sync failed', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 保持 controller 存活（tracker 挂在它上面）。
    ref.watch(chatAlertsProvider.select((_) => null));
    _activate();

    // 通知总开关 → 保活联动（只在开关真实变化时触发）。
    final bool enabled = ref.watch(notifyPrefsProvider.select((prefs) => prefs.enabled));
    if (enabled != _lastEnabled) {
      _lastEnabled = enabled; // 同步置位：build 可重入，避免重复启停。
      unawaited(_syncKeepAlive(enabled));
    }

    return widget.child;
  }
}
