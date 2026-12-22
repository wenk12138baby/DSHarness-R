/// App 前后台状态（照抄 dsh-go `ui/notify/chat_alert_host.dart` 的生命周期喂入）。
///
/// 系统通知的投递决策需要知道 App 是否在前台：前台走应用内提示、不弹系统通知；
/// 后台才弹系统通知。DS Harness R 之前完全没有 AppLifecycle 监听，本文件补上。
library;

import 'package:flutter_riverpod/legacy.dart' show StateProvider;

/// App 是否在前台（true=resumed/inactive 可见，false=paused/hidden/detached）。
///
/// 默认 true：测试环境与首帧都按「前台」处理，避免误弹系统通知。
final appForegroundProvider = StateProvider<bool>((ref) => true, name: 'appForeground');
