/// Riverpod providers：主机仓库 / 主机列表 / 当前激活主机。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateNotifier, StateNotifierProvider;
import 'package:shared_preferences/shared_preferences.dart';

import 'connect_last_host_prefs.dart';
import 'host_profile.dart';
import 'host_repository.dart';
import 'secret_store.dart';

/// 安全存储实现。测试里用 `overrideWithValue(InMemorySecretStore())` 顶掉。
final secretStoreProvider = Provider<SecretStore>((ref) => SecureSecretStore());

/// 异步构造仓库（SharedPreferences 必须 await）。
final hostRepositoryProvider = FutureProvider<HostRepository>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  return HostRepository(prefs: prefs, secrets: ref.watch(secretStoreProvider));
});

/// 主机列表（按 `lastUsedAt` 倒序）。
final hostsProvider = FutureProvider<List<HostProfile>>((ref) async {
  final repository = await ref.watch(hostRepositoryProvider.future);
  return repository.hosts;
});

/// 当前激活主机；null 表示还没选（启动页 / 空态）。
///
/// 用 `StateNotifier` 是为了保持任务书里的构造签名
/// `ActiveHostNotifier(ref) : super(null)`；在 Riverpod 3.5 里
/// `StateNotifierProvider` 挪到了 `package:flutter_riverpod/legacy.dart`，
/// 从那里 import 即可，API 未变。
final activeHostProvider = StateNotifierProvider<ActiveHostNotifier, HostProfile?>(
  (ref) => ActiveHostNotifier(ref),
);

class ActiveHostNotifier extends StateNotifier<HostProfile?> {
  ActiveHostNotifier(this._ref) : super(null);

  final Ref _ref;

  /// 记住「上次激活」，供冷启动恢复（与 `isDefault` 互不影响）。
  static const String _lastActiveKey = 'dshr.lastActiveHostId';

  /// 激活一台主机：先 `markUsed`，成功后更新 state。
  Future<void> activate(HostProfile host) async {
    final repository = await _ref.read(hostRepositoryProvider.future);
    final used = await repository.markUsed(host.id);
    state = used;
    // 列表页依赖的 hostsProvider 需要刷新（lastUsedAt 变了）。
    _ref.invalidate(hostsProvider);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastActiveKey, used.id);
    } on Object {
      // 记录上次激活只是便利功能，失败不影响主流程。
    }
  }

  /// 清空当前主机（断开 / 回到主机选择页）。
  Future<void> clear() async {
    state = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_lastActiveKey);
    } on Object {
      // 同上。
    }
  }

  /// 冷启动恢复：读 `dshr.lastActiveHostId`，找不到就退回 `isDefault`。
  ///
  /// 先看「连接上次使用的主机」这个**全局**开关（`dshr.connectLastHost`，
  /// 默认 true = 现有行为）：关掉就直接返回 null，冷启动停在主机选择页。
  Future<HostProfile?> restore() async {
    final repository = await _ref.read(hostRepositoryProvider.future);
    // 全局开关：关掉 = 不自动连任何主机（用户每次自己选）。
    // 用 SharedPreferences 直读而不是 watch provider，是为了让这个 class
    // 不依赖 `lib/settings/`（host 层不该反向依赖 UI 层）。
    if (!await _shouldRestore()) {
      state = null;
      return null;
    }
    String? savedId;
    try {
      final prefs = await SharedPreferences.getInstance();
      savedId = prefs.getString(_lastActiveKey);
    } on Object {
      savedId = null;
    }
    final restored = (savedId == null ? null : repository.byId(savedId)) ?? repository.defaultHost;
    state = restored;
    return restored;
  }

  /// 「连接上次使用的主机」开关（`dshr.connectLastHost`，默认 true）。
  Future<bool> _shouldRestore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(kConnectLastHostPrefsKey) ?? kConnectLastHostDefault;
    } on Object {
      return kConnectLastHostDefault;
    }
  }
}
