/// 令牌（launch token）的安全存储抽象。
///
/// 明文令牌**绝不**进 SharedPreferences：只有这里写入系统密钥库
/// （Android Keystore 支撑的加密存储）。测试用 [InMemorySecretStore]。
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 令牌存储的 key 约定：`host.<hostId>.token`。
String hostTokenKey(String hostId) => 'host.$hostId.token';

/// 极简 KV 存储接口，便于测试替换。
abstract class SecretStore {
  Future<void> write(String key, String value);

  Future<String?> read(String key);

  Future<void> delete(String key);
}

/// `flutter_secure_storage` 实现。
///
/// 说明：v10 起该插件移除了 `AndroidOptions.encryptedSharedPreferences`
/// （Jetpack Security 弃用），默认实现改为 Keystore 包裹的自定义 AES-GCM
/// 加密，强度不低于原来的 EncryptedSharedPreferences，因此这里用默认的
/// `AndroidOptions()`。
class SecureSecretStore implements SecretStore {
  SecureSecretStore({FlutterSecureStorage? storage})
    : _storage =
          storage ?? const FlutterSecureStorage(aOptions: AndroidOptions());

  final FlutterSecureStorage _storage;

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// 内存实现，仅测试用（也用于没有安全存储能力的场景降级）。
class InMemorySecretStore implements SecretStore {
  InMemorySecretStore([Map<String, String>? initial])
    : _values = {...?initial};

  final Map<String, String> _values;

  /// 当前内容快照（测试断言用）。
  Map<String, String> get values => Map.unmodifiable(_values);

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
