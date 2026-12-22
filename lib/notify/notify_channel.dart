/// 通知 MethodChannel / EventChannel 的纯 Dart 封装（照抄 dsh-go notify_channel.dart 的意图）。
library;

import 'dart:async';

import 'package:flutter/services.dart';

import '../shell/diag.dart' show diagError;

/// 通道名（与 MainActivity / NotifyPlugin.kt 一致）。
const String kNotifyChannel = 'com.wenkbaby.dshr2/notify';

/// 系统通知状态（分通道）。
class NotifySystemStatus {
  const NotifySystemStatus({
    required this.enabled,
    required this.done,
    required this.attention,
  });

  final bool enabled;
  final bool done;
  final bool attention;

  static NotifySystemStatus fromMap(Object? raw) {
    if (raw is! Map<Object?, Object?>) {
      return const NotifySystemStatus(enabled: false, done: false, attention: false);
    }
    return NotifySystemStatus(
      enabled: raw['enabled'] == true,
      done: raw['done'] == true,
      attention: raw['attention'] == true,
    );
  }
}

/// 一条通知点击（从原生 takeTap 回报）。
class NotifyTap {
  const NotifyTap({
    required this.sessionId,
    required this.host,
    required this.kind,
    this.eventId,
  });

  final String sessionId;
  final String host;
  final String kind;
  final String? eventId;

  static NotifyTap? fromMap(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final String session = (raw['sessionId'] as String?) ?? '';
    if (session.isEmpty) return null;
    return NotifyTap(
      sessionId: session,
      host: (raw['host'] as String?) ?? '',
      kind: (raw['kind'] as String?) ?? '',
      eventId: raw['eventId'] as String?,
    );
  }
}

/// 审批按钮点击（从原生 EventChannel actions 回报）。
class NotifyAction {
  const NotifyAction({
    required this.host,
    required this.group,
    required this.key,
    required this.decision,
    this.eventId,
  });

  final String host;
  final String group;
  final String key;
  final String decision;
  final String? eventId;

  static NotifyAction? fromMap(Object? raw) {
    if (raw is! Map<Object?, Object?>) return null;
    final String group = (raw['group'] as String?) ?? '';
    final String key = (raw['key'] as String?) ?? '';
    if (group.isEmpty || key.isEmpty) return null;
    return NotifyAction(
      host: (raw['host'] as String?) ?? '',
      group: group,
      key: key,
      decision: (raw['decision'] as String?) ?? '',
      eventId: raw['eventId'] as String?,
    );
  }
}

/// 通知通道（可注入 MethodChannel / EventChannel 供测试）。
class NotifyChannel {
  NotifyChannel({
    MethodChannel? methods,
    EventChannel? taps,
    EventChannel? actions,
  })  : _methods = methods ?? const MethodChannel(kNotifyChannel),
        _taps = taps ?? const EventChannel('$kNotifyChannel/taps'),
        _actions = actions ?? const EventChannel('$kNotifyChannel/actions');

  final MethodChannel _methods;
  final EventChannel _taps;
  final EventChannel _actions;

  Future<NotifySystemStatus> status() async {
    try {
      final Object? raw = await _methods.invokeMethod<Object?>('status');
      return NotifySystemStatus.fromMap(raw);
    } on Object catch (error) {
      diagError('notify', 'status failed', error);
      return const NotifySystemStatus(enabled: false, done: false, attention: false);
    }
  }

  Future<void> show({
    required String group,
    required String key,
    required bool attention,
    required String title,
    required String text,
    required String publicText,
    required String sessionId,
    required String host,
    required String kind,
    String? eventId,
    bool canApprove = false,
    String? fullText,
  }) async {
    try {
      await _methods.invokeMethod<void>('show', <String, Object?>{
        'group': group,
        'key': key,
        'attention': attention,
        'title': title,
        'text': text,
        'publicText': publicText,
        'sessionId': sessionId,
        'host': host,
        'kind': kind,
        'eventId': eventId,
        'canApprove': canApprove,
        'fullText': fullText,
      });
    } on Object catch (error) {
      diagError('notify', 'show failed', error);
    }
  }

  Future<void> cancel(String group, String key) async {
    try {
      await _methods.invokeMethod<void>('cancel', <String, Object?>{
        'group': group,
        'key': key,
      });
    } on Object catch (error) {
      diagError('notify', 'cancel failed', error);
    }
  }

  Future<void> cancelGroup(String group) async {
    try {
      await _methods.invokeMethod<void>('cancelGroup', <String, Object?>{'group': group});
    } on Object catch (error) {
      diagError('notify', 'cancelGroup failed', error);
    }
  }

  Future<void> cancelAll() async {
    try {
      await _methods.invokeMethod<void>('cancelAll');
    } on Object catch (error) {
      diagError('notify', 'cancelAll failed', error);
    }
  }

  Future<bool> openSettings({String? channel}) async {
    try {
      return await _methods.invokeMethod<bool>('openSettings', <String, Object?>{'channel': channel}) ??
          false;
    } on Object catch (error) {
      diagError('notify', 'openSettings failed', error);
      return false;
    }
  }

  Future<void> actionResult(String group, String key, String result) async {
    try {
      await _methods.invokeMethod<void>('actionResult', <String, Object?>{
        'group': group,
        'key': key,
        'result': result,
      });
    } on Object catch (error) {
      diagError('notify', 'actionResult failed', error);
    }
  }

  /// 点击流（原生保证 pendingTap 补发，订阅晚到不丢）。
  Stream<NotifyTap> get taps => _taps
      .receiveBroadcastStream()
      .map(NotifyTap.fromMap)
      .where((NotifyTap? tap) => tap != null)
      .cast<NotifyTap>();

  /// 审批按钮流。
  Stream<NotifyAction> get actions => _actions
      .receiveBroadcastStream()
      .map(NotifyAction.fromMap)
      .where((NotifyAction? action) => action != null)
      .cast<NotifyAction>();
}

/// 通知分组：一个会话一组（照 dsh-go notifyGroup 格式）。
String notifyGroup(String hostId, String sessionId) => '$hostId|$sessionId';
