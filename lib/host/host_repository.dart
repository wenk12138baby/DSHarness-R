/// 主机配置仓库：元数据落 SharedPreferences，令牌落 [SecretStore]。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'host_profile.dart';
import 'secret_store.dart';

/// SharedPreferences 里的存储 key，值是 JSON 数组。
const String kHostsPrefsKey = 'dshr.hosts';

/// 一台（或一组）主机的 CRUD 门面。
///
/// 所有写操作都会立刻持久化；[hosts] 按 `lastUsedAt` 倒序返回，方便侧边栏
/// 「最近用过」的排序。
class HostRepository {
  // 公开参数名（prefs/secrets）是任务书约定的接口，不能换成
  // `this._prefs` 形式的初始化形参，故在构造体内赋值。
  HostRepository({required SharedPreferences prefs, required SecretStore secrets}) {
    _prefs = prefs;
    _secrets = secrets;
    _hosts = _load();
  }

  late final SharedPreferences _prefs;
  late final SecretStore _secrets;

  late List<HostProfile> _hosts;

  /// 按 `lastUsedAt` 倒序（最近用过的在前）。
  List<HostProfile> get hosts {
    final sorted = [..._hosts]
      ..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    return List.unmodifiable(sorted);
  }

  /// `isDefault` 的那台；没有则 null。
  HostProfile? get defaultHost {
    for (final host in _hosts) {
      if (host.isDefault) return host;
    }
    return null;
  }

  /// 按 id 取；不存在返回 null。
  HostProfile? byId(String hostId) {
    for (final host in _hosts) {
      if (host.id == hostId) return host;
    }
    return null;
  }

  /// 新建或更新一台主机。
  ///
  /// - [token] 非空 → 写入 secure storage 并把 `hasToken` 置 true；
  /// - [token] 为 null → 保持原有 `hasToken`（编辑时不重填令牌的语义）；
  /// - 若该主机被设为默认，其它主机的 `isDefault` 一并清除。
  Future<HostProfile> save(HostProfile profile, {String? token}) async {
    var next = profile;
    if (token != null && token.isNotEmpty) {
      await _secrets.write(hostTokenKey(next.id), token);
      next = next.copyWith(hasToken: true);
    }

    if (next.isDefault) {
      next = next.copyWith(isDefault: true);
      _hosts = [
        for (final host in _hosts)
          host.id == next.id ? next : host.copyWith(isDefault: false),
      ];
      if (!_hosts.any((host) => host.id == next.id)) _hosts.add(next);
    } else {
      final index = _hosts.indexWhere((host) => host.id == next.id);
      if (index >= 0) {
        _hosts[index] = next;
      } else {
        _hosts.add(next);
      }
    }

    await _persist();
    return next;
  }

  /// 删除主机，同时清掉 secure storage 里的令牌。
  Future<void> delete(String hostId) async {
    _hosts = _hosts.where((host) => host.id != hostId).toList();
    await _persist();
    await _secrets.delete(hostTokenKey(hostId));
  }

  /// 读令牌明文；不存在返回 null。
  Future<String?> tokenFor(String hostId) => _secrets.read(hostTokenKey(hostId));

  /// 更新 `lastUsedAt` 为当前时间并持久化。
  Future<HostProfile> markUsed(String hostId) async {
    final index = _hosts.indexWhere((host) => host.id == hostId);
    if (index < 0) {
      throw ArgumentError.value(hostId, 'hostId', 'no such host');
    }
    final updated = _hosts[index].copyWith(lastUsedAt: DateTime.now());
    _hosts[index] = updated;
    await _persist();
    return updated;
  }

  /// 设为默认主机（其余取消）。
  Future<HostProfile> setDefault(String hostId) async {
    final index = _hosts.indexWhere((host) => host.id == hostId);
    if (index < 0) {
      throw ArgumentError.value(hostId, 'hostId', 'no such host');
    }
    final target = _hosts[index].copyWith(isDefault: true);
    _hosts = [
      for (var i = 0; i < _hosts.length; i++)
        i == index ? target : _hosts[i].copyWith(isDefault: false),
    ];
    await _persist();
    return target;
  }

  /// 只改网关形态（`detectGateway` 识别成功/失败后写入，下次直走对应分支）。
  Future<HostProfile> setGatewayKind(String hostId, String kind) async {
    final index = _hosts.indexWhere((host) => host.id == hostId);
    if (index < 0) {
      throw ArgumentError.value(hostId, 'hostId', 'no such host');
    }
    if (_hosts[index].gatewayKind == kind) return _hosts[index]; // 没变就不落盘
    final updated = _hosts[index].copyWith(gatewayKind: kind);
    _hosts[index] = updated;
    await _persist();
    return updated;
  }

  /// 只改名字。
  Future<HostProfile> rename(String hostId, String name) async {
    final index = _hosts.indexWhere((host) => host.id == hostId);
    if (index < 0) {
      throw ArgumentError.value(hostId, 'hostId', 'no such host');
    }
    final updated = _hosts[index].copyWith(name: name);
    _hosts[index] = updated;
    await _persist();
    return updated;
  }

  List<HostProfile> _load() {
    final raw = _prefs.getString(kHostsPrefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final item in decoded)
          if (item is Map<String, Object?>) HostProfile.fromJson(item),
      ];
    } on FormatException catch (error) {
      debugPrint('HostRepository: 无法解析 $kHostsPrefsKey，按空列表处理：$error');
      return [];
    }
  }

  Future<void> _persist() async {
    final raw = jsonEncode([for (final host in _hosts) host.toJson()]);
    await _prefs.setString(kHostsPrefsKey, raw);
  }
}
