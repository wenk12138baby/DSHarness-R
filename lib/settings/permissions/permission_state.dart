/// 系统权限状态：原生 MethodChannel 封装 + Riverpod provider。
///
/// 对应 0.2.0 §4.15：权限页 4 项（系统通知 / 文件授权 / 后台保持连接 /
/// 防后台被杀），三态显示由原生 check 返回：
/// - `granted`  绿点：已允许
/// - `denied`   橙点：未请求 / 可再请求
/// - `never_ask` 红点：已限制（永久拒绝）
/// 另两项（后台服务 / 省电白名单）不走权限三态，用 bool。
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shell/diag.dart' show diagError;

/// 与原生的通道名（MainActivity.kt 同名）。
const String kPermissionChannel = 'com.wenkbaby.dshr2/permission';

/// 三态。
enum PermissionTriState { granted, denied, neverAsk, unknown }

PermissionTriState parseTriState(String raw) => switch (raw) {
      'granted' => PermissionTriState.granted,
      'denied' => PermissionTriState.denied,
      'never_ask' => PermissionTriState.neverAsk,
      _ => PermissionTriState.unknown,
    };

/// App 侧权限项 → 原生 permission 名。
const String kPermNotification = 'notification';
const String kPermStorage = 'storage';

/// 权限 / 后台通道封装（纯 Dart，可注入 MethodChannel 供测试）。
class PermissionBridge {
  PermissionBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(kPermissionChannel);

  final MethodChannel _channel;

  Future<PermissionTriState> check(String permission) async {
    try {
      final String raw =
          await _channel.invokeMethod<String>('check', {'permission': permission}) ?? '';
      return parseTriState(raw);
    } on Object {
      return PermissionTriState.unknown;
    }
  }

  /// 请求权限；返回请求后的状态。
  Future<PermissionTriState> request(String permission) async {
    try {
      final String raw =
          await _channel.invokeMethod<String>('request', {'permission': permission}) ?? '';
      return parseTriState(raw);
    } on Object {
      return PermissionTriState.unknown;
    }
  }

  Future<bool> isBatteryIgnored() async {
    try {
      return await _channel.invokeMethod<bool>('isBatteryOptimizationIgnored') ?? false;
    } on Object {
      return false;
    }
  }

  Future<void> openBatterySettings() async {
    try {
      await _channel.invokeMethod<bool>('openBatterySettings');
    } on Object {
      // 跳转失败不阻塞 UI。
    }
  }

  Future<void> openAppSettings() async {
    try {
      await _channel.invokeMethod<bool>('openAppSettings');
    } on Object {
      // 跳转失败不阻塞 UI。
    }
  }

  Future<bool> isKeepAliveRunning() async {
    try {
      return await _channel.invokeMethod<bool>('isKeepAliveRunning') ?? false;
    } on Object {
      return false;
    }
  }

  Future<bool> startKeepAlive() async {
    try {
      return await _channel.invokeMethod<bool>('startKeepAlive') ?? false;
    } on Object {
      return false;
    }
  }

  Future<bool> stopKeepAlive() async {
    try {
      return await _channel.invokeMethod<bool>('stopKeepAlive') ?? false;
    } on Object {
      return false;
    }
  }

  /// 文件选择器：调系统默认 ACTION_OPEN_DOCUMENT，返回 App 私有 cache 的 file 路径。
  Future<List<String>> pickFiles({String mime = '*/*', bool multiple = true}) async {
    try {
      final List<Object?>? raw = await _channel
          .invokeListMethod<Object?>('pickFiles', {'mime': mime, 'multiple': multiple});
      if (raw == null) return const <String>[];
      return raw.whereType<String>().toList();
    } on Object catch (error) {
      // 真机 0.2.0：「没有应用可执行此操作」时原生返回 NO_APP，之前被吞掉无从排查。
      diagError('picker', 'pickFiles failed', error);
      return const <String>[];
    }
  }
}

/// 全局 bridge（测试用 override 注入假实现）。
final permissionBridgeProvider = Provider<PermissionBridge>((ref) => PermissionBridge());

/// 权限页快照：通知 / 文件三态 + 后台服务 / 省电白名单 bool。
class PermissionSnapshot {
  const PermissionSnapshot({
    this.notification = PermissionTriState.unknown,
    this.storage = PermissionTriState.unknown,
    this.batteryIgnored = false,
    this.keepAliveRunning = false,
  });

  final PermissionTriState notification;
  final PermissionTriState storage;
  final bool batteryIgnored;
  final bool keepAliveRunning;

  PermissionSnapshot copyWith({
    PermissionTriState? notification,
    PermissionTriState? storage,
    bool? batteryIgnored,
    bool? keepAliveRunning,
  }) =>
      PermissionSnapshot(
        notification: notification ?? this.notification,
        storage: storage ?? this.storage,
        batteryIgnored: batteryIgnored ?? this.batteryIgnored,
        keepAliveRunning: keepAliveRunning ?? this.keepAliveRunning,
      );
}

/// 一次性读取全部权限状态（页面 initState / resumed 时刷新）。
final permissionSnapshotProvider = FutureProvider<PermissionSnapshot>((ref) async {
  final bridge = ref.read(permissionBridgeProvider);
  final List<Object> results = await Future.wait<Object>(<Future<Object>>[
    bridge.check(kPermNotification),
    bridge.check(kPermStorage),
    bridge.isBatteryIgnored(),
    bridge.isKeepAliveRunning(),
  ]);
  return PermissionSnapshot(
    notification: results[0] as PermissionTriState,
    storage: results[1] as PermissionTriState,
    batteryIgnored: results[2] as bool,
    keepAliveRunning: results[3] as bool,
  );
});
