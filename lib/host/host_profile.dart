/// 一台「远程主机」（DSH `dsh web` 实例）的配置画像。
///
/// 这里**只放可以明文落盘的元数据**：令牌本身不进 SharedPreferences，
/// 只以 `hasToken` 标记「有没有存」，明文由
/// [SecretStore]（`host.<id>.token`）放在系统安全存储里。
library;

import 'dart:math';

/// 生成一个 RFC 4122 v4 UUID（不引入 `uuid` 包：它是 dsh_client 的
/// 传递依赖，直接 import 会触发 `depend_on_referenced_packages`）。
String newHostId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
  bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx
  String hex(int start, int length) =>
      bytes.skip(start).take(length).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex(0, 4)}-${hex(4, 2)}-${hex(6, 2)}-${hex(8, 2)}-${hex(10, 6)}';
}

/// 一台远程主机的配置。
///
/// [baseUri] 形如 `http://192.0.2.5:13900`（或 https，可带挂载路径），
/// 不带末尾 `/`、不带 query/fragment —— 见 `tryParseBaseUri`。
class HostProfile {
  const HostProfile({
    required this.id,
    required this.name,
    required this.baseUri,
    this.hasToken = false,
    this.allowSelfSigned = false,
    this.isDefault = false,
    this.gatewayKind = 'unknown',
    required this.createdAt,
    required this.lastUsedAt,
  });

  /// 新建一台主机的便捷构造（自动生成 id 与时间戳）。
  factory HostProfile.create({
    required String name,
    required Uri baseUri,
    bool hasToken = false,
    bool allowSelfSigned = false,
    bool isDefault = false,
    String gatewayKind = 'unknown',
    DateTime? now,
  }) {
    final stamp = now ?? DateTime.now();
    return HostProfile(
      id: newHostId(),
      name: name,
      baseUri: baseUri,
      hasToken: hasToken,
      allowSelfSigned: allowSelfSigned,
      isDefault: isDefault,
      gatewayKind: gatewayKind,
      createdAt: stamp,
      lastUsedAt: stamp,
    );
  }

  factory HostProfile.fromJson(Map<String, Object?> json) {
    final base = Uri.tryParse(_asString(json['baseUri']) ?? '');
    return HostProfile(
      id: _asString(json['id']) ?? newHostId(),
      name: _asString(json['name']) ?? '',
      // 落盘数据损坏时退化为一个不可用的占位地址，由上层过滤掉。
      baseUri: base ?? Uri.parse('http://127.0.0.1:0'),
      hasToken: json['hasToken'] == true,
      allowSelfSigned: json['allowSelfSigned'] == true,
      isDefault: json['isDefault'] == true,
      gatewayKind: _asString(json['gatewayKind']) ?? 'unknown',
      createdAt: _asDate(json['createdAt']),
      lastUsedAt: _asDate(json['lastUsedAt']),
    );
  }

  /// UUID；令牌存储 key 依赖它（`host.<id>.token`）。
  final String id;

  /// 用户起的名字，如「家里的 NAS」。
  final String name;

  /// `http://192.0.2.5:13900` 或 `https://dsh.example.com`。
  final Uri baseUri;

  /// 令牌是否存在（不存明文，明文在 secure storage）。
  final bool hasToken;

  /// HTTPS 时是否跳过证书校验（自签名场景）。
  ///
  /// 首版**已生效**：`ConnectionFactory` 会给 `HttpClient` 装
  /// `badCertificateCallback`（`DshConnection` 支持注入自定义 client）。
  final bool allowSelfSigned;

  /// 是否默认主机（启动即连）。
  final bool isDefault;

  /// 已识别的网关形态（`GatewayKind.wire`：`fnos-gateway` / `native-dsh` / `no-auth` / `unknown`）。
  ///
  /// 由 `detectGateway` 首次连接时写入并持久化；之后 `ConnectionFactory` 可据此直走对应分支，
  /// 失败时再重新识别。用字符串而非枚举是为了避免 `host_profile ↔ gateway_detector` 循环引用。
  final String gatewayKind;

  final DateTime createdAt;

  final DateTime lastUsedAt;

  HostProfile copyWith({
    String? id,
    String? name,
    Uri? baseUri,
    bool? hasToken,
    bool? allowSelfSigned,
    bool? isDefault,
    String? gatewayKind,
    DateTime? createdAt,
    DateTime? lastUsedAt,
  }) => HostProfile(
    id: id ?? this.id,
    name: name ?? this.name,
    baseUri: baseUri ?? this.baseUri,
    hasToken: hasToken ?? this.hasToken,
    allowSelfSigned: allowSelfSigned ?? this.allowSelfSigned,
    isDefault: isDefault ?? this.isDefault,
    gatewayKind: gatewayKind ?? this.gatewayKind,
    createdAt: createdAt ?? this.createdAt,
    lastUsedAt: lastUsedAt ?? this.lastUsedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'baseUri': baseUri.toString(),
    'hasToken': hasToken,
    'allowSelfSigned': allowSelfSigned,
    'isDefault': isDefault,
    'gatewayKind': gatewayKind,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'lastUsedAt': lastUsedAt.millisecondsSinceEpoch,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HostProfile &&
          other.id == id &&
          other.name == name &&
          other.baseUri == baseUri &&
          other.hasToken == hasToken &&
          other.allowSelfSigned == allowSelfSigned &&
          other.isDefault == isDefault &&
          other.gatewayKind == gatewayKind &&
          other.createdAt == createdAt &&
          other.lastUsedAt == lastUsedAt;

  @override
  int get hashCode =>
      Object.hash(id, name, baseUri, hasToken, allowSelfSigned, isDefault, gatewayKind, createdAt, lastUsedAt);

  @override
  String toString() =>
      'HostProfile($name, $baseUri, default=$isDefault, token=$hasToken, selfSigned=$allowSelfSigned, kind=$gatewayKind)';
}

String? _asString(Object? value) => value is String ? value : null;

DateTime _asDate(Object? value) {
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
  return DateTime.fromMillisecondsSinceEpoch(0);
}
