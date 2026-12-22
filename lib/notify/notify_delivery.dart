/// 通知投递决策与偏好（照抄 dsh-go `state/notify_state.dart` 的 NotifyPrefs /
/// deliveryFor / postFor，删掉宠物横幅分支——R 侧栏已有圆点，只做系统通知）。
library;

import 'package:flutter_riverpod/legacy.dart'
    show StateNotifier, StateNotifierProvider, StateProvider;
import 'package:shared_preferences/shared_preferences.dart';

import 'alert_model.dart' show AlertKind, ChatAlert;
import 'notify_channel.dart' show notifyGroup;

/// 用户可配的通知开关（5 类，stopped 与 failed 共用一个开关）。
class NotifyPrefs {
  const NotifyPrefs({
    this.enabled = true,
    this.done = true,
    this.failed = true,
    this.approval = true,
    this.question = true,
    this.loaded = false,
  });

  final bool enabled;
  final bool done;
  final bool failed;
  final bool approval;
  final bool question;
  final bool loaded;

  bool allows(AlertKind kind) => enabled &&
      switch (kind) {
        AlertKind.done => done,
        AlertKind.failed || AlertKind.stopped => failed,
        AlertKind.approval => approval,
        AlertKind.question => question,
      };

  NotifyPrefs copyWith({
    bool? enabled,
    bool? done,
    bool? failed,
    bool? approval,
    bool? question,
    bool? loaded,
  }) =>
      NotifyPrefs(
        enabled: enabled ?? this.enabled,
        done: done ?? this.done,
        failed: failed ?? this.failed,
        approval: approval ?? this.approval,
        question: question ?? this.question,
        loaded: loaded ?? this.loaded,
      );
}

/// 通知偏好持久化（照 dsh-go NotifyPrefsController：加载完成后才写，防止晚到的
/// load 覆盖用户刚点的开关）。
class NotifyPrefsNotifier extends StateNotifier<NotifyPrefs> {
  NotifyPrefsNotifier() : super(const NotifyPrefs()) {
    _loaded = _load();
  }

  static const String _kEnabled = 'notify_enabled';
  static const String _kDone = 'notify_done';
  static const String _kFailed = 'notify_failed';
  static const String _kApproval = 'notify_approval';
  static const String _kQuestion = 'notify_question';

  late final Future<void> _loaded;

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      state = NotifyPrefs(
        enabled: prefs.getBool(_kEnabled) ?? true,
        done: prefs.getBool(_kDone) ?? true,
        failed: prefs.getBool(_kFailed) ?? true,
        approval: prefs.getBool(_kApproval) ?? true,
        question: prefs.getBool(_kQuestion) ?? true,
        loaded: true,
      );
    } on Object {
      state = state.copyWith(loaded: true);
    }
  }

  Future<void> _save(String key, bool value, NotifyPrefs Function(NotifyPrefs) apply) async {
    await _loaded;
    state = apply(state);
    try {
      await (await SharedPreferences.getInstance()).setBool(key, value);
    } on Object {
      // 只保留本次运行的值。
    }
  }

  Future<void> setEnabled(bool value) => _save(_kEnabled, value, (s) => s.copyWith(enabled: value));
  Future<void> setDone(bool value) => _save(_kDone, value, (s) => s.copyWith(done: value));
  Future<void> setFailed(bool value) => _save(_kFailed, value, (s) => s.copyWith(failed: value));
  Future<void> setApproval(bool value) =>
      _save(_kApproval, value, (s) => s.copyWith(approval: value));
  Future<void> setQuestion(bool value) =>
      _save(_kQuestion, value, (s) => s.copyWith(question: value));
}

final notifyPrefsProvider =
    StateNotifierProvider<NotifyPrefsNotifier, NotifyPrefs>((ref) => NotifyPrefsNotifier());

/// 当前正在看的会话（前台 + 聊天页在最上层 + 有选中会话）。R 侧由宿主喂入。
final chatOnScreenProvider = StateProvider<bool>((ref) => true, name: 'chatOnScreen');

/// 后台才弹系统通知；正在看的会话不打扰。
enum AlertDelivery { none, system }

AlertDelivery deliveryFor(
  ChatAlert alert, {
  required NotifyPrefs prefs,
  required bool foreground,
  required String? viewedHostId,
  required String? viewedSessionId,
}) {
  if (!prefs.allows(alert.kind)) return AlertDelivery.none;
  if (foreground &&
      viewedHostId == alert.hostId &&
      viewedSessionId == alert.sessionId) {
    return AlertDelivery.none;
  }
  if (!foreground) return AlertDelivery.system;
  // R 前台不弹系统通知：侧栏圆点已经是应用内提示。
  return AlertDelivery.none;
}

/// ChatAlert → 原生通知参数（照抄 dsh-go postFor）。
({String group, String key, bool attention, String title, String text, String publicText, String sessionId, String host, String kind, String? eventId, bool canApprove, String? fullText})
    postFor(ChatAlert alert) => (
      group: notifyGroup(alert.hostId, alert.sessionId),
      key: alert.key,
      attention: alert.kind.attention,
      title: alert.title,
      text: alert.text,
      publicText: alert.kind.publicText,
      sessionId: alert.sessionId,
      host: alert.hostId,
      kind: alert.kind.name,
      eventId: alert.eventId,
      canApprove: alert.canApprove,
      fullText: alert.fullText,
    );
