/// HostRepository 单测：内存 SecretStore + SharedPreferences mock。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/host/host_repository.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';

HostProfile _host(
  String id, {
  String? name,
  Uri? baseUri,
  bool isDefault = false,
  bool hasToken = false,
  String gatewayKind = 'unknown',
  DateTime? lastUsedAt,
}) {
  final stamp = lastUsedAt ?? DateTime(2026, 1, 1);
  return HostProfile(
    id: id,
    name: name ?? '主机 $id',
    baseUri: baseUri ?? Uri.parse('http://192.0.2.5:13900'),
    hasToken: hasToken,
    isDefault: isDefault,
    gatewayKind: gatewayKind,
    createdAt: stamp,
    lastUsedAt: stamp,
  );
}

Future<HostRepository> _repo({Map<String, String>? secrets}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return HostRepository(prefs: prefs, secrets: InMemorySecretStore(secrets));
}

Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HostProfile', () {
    test('toJson / fromJson 往返一致', () {
      final profile = HostProfile(
        id: 'a1',
        name: '家里的 NAS',
        baseUri: Uri.parse('https://dsh.example.com:8443/dsh'),
        hasToken: true,
        allowSelfSigned: true,
        isDefault: true,
        createdAt: DateTime(2026, 5, 1, 12, 30),
        lastUsedAt: DateTime(2026, 5, 2, 8, 15),
      );
      final restored = HostProfile.fromJson(profile.toJson());
      expect(restored, profile);
      expect(restored.hashCode, profile.hashCode);
      expect(restored.baseUri.path, '/dsh');
    });

    test('copyWith 只改指定字段', () {
      final profile = _host('x');
      final renamed = profile.copyWith(name: '新的名字');
      expect(renamed.name, '新的名字');
      expect(renamed.id, profile.id);
      expect(renamed.baseUri, profile.baseUri);
      expect(renamed.lastUsedAt, profile.lastUsedAt);
    });

    test('newHostId 生成 UUID v4 形状且不重复', () {
      final ids = {for (var i = 0; i < 200; i++) newHostId()};
      expect(ids.length, 200);
      for (final id in ids) {
        expect(id, matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'));
      }
    });
  });

  group('gatewayKind', () {
    test('toJson / fromJson 往返保留 gatewayKind', () {
      final profile = _host('a', gatewayKind: 'fnos-gateway');
      final restored = HostProfile.fromJson(profile.toJson());
      expect(restored.gatewayKind, 'fnos-gateway');
      expect(restored, profile);
    });

    test('缺 gatewayKind 的老数据退化为 unknown', () {
      final json = _host('a').toJson()..remove('gatewayKind');
      expect(HostProfile.fromJson(json).gatewayKind, 'unknown');
    });

    test('create 默认 unknown', () {
      final created = HostProfile.create(name: 'n', baseUri: Uri.parse('http://a.com'));
      expect(created.gatewayKind, 'unknown');
    });

    test('create 可显式指定 gatewayKind', () {
      final created = HostProfile.create(
        name: 'n',
        baseUri: Uri.parse('http://a.com'),
        gatewayKind: 'native-dsh',
      );
      expect(created.gatewayKind, 'native-dsh');
    });

    test('setGatewayKind 只改形态并持久化', () async {
      final repo = await _repo();
      final saved = await repo.save(_host('a', name: '家里的 NAS'));
      expect(saved.gatewayKind, 'unknown');

      final updated = await repo.setGatewayKind('a', 'fnos-gateway');
      expect(updated.gatewayKind, 'fnos-gateway');
      expect(updated.name, '家里的 NAS', reason: '其它字段不能被动');
      expect(repo.byId('a')!.gatewayKind, 'fnos-gateway');

      // 冷启动后仍在。
      final reopened = HostRepository(prefs: await _prefs(), secrets: InMemorySecretStore());
      expect(reopened.byId('a')!.gatewayKind, 'fnos-gateway');
    });

    test('setGatewayKind 值没变时不改 lastUsedAt', () async {
      final repo = await _repo();
      await repo.save(_host('a', gatewayKind: 'no-auth', lastUsedAt: DateTime(2026, 1, 1)));
      final again = await repo.setGatewayKind('a', 'no-auth');
      expect(again.lastUsedAt, DateTime(2026, 1, 1));
    });

    test('setGatewayKind 可写回 unknown（识别失败时重探）', () async {
      final repo = await _repo();
      await repo.save(_host('a', gatewayKind: 'fnos-gateway'));
      final updated = await repo.setGatewayKind('a', 'unknown');
      expect(updated.gatewayKind, 'unknown');
      expect(repo.byId('a')!.gatewayKind, 'unknown');
    });

    test('setGatewayKind 对不存在的 id 抛 ArgumentError', () async {
      final repo = await _repo();
      expect(() => repo.setGatewayKind('nope', 'no-auth'), throwsArgumentError);
    });
  });

  group('HostRepository 基本读写', () {
    test('空仓库：hosts 为空、defaultHost 为 null', () async {
      final repo = await _repo();
      expect(repo.hosts, isEmpty);
      expect(repo.defaultHost, isNull);
    });

    test('save 新主机后能读回，并持久化到 SharedPreferences', () async {
      final repo = await _repo();
      final saved = await repo.save(_host('a'));
      expect(repo.hosts, hasLength(1));
      expect(repo.hosts.single, saved);

      final raw = (await _prefs()).getString(kHostsPrefsKey);
      expect(raw, isNotNull);
      final decoded = jsonDecode(raw!) as List<dynamic>;
      expect(decoded, hasLength(1));
      expect((decoded.single as Map)['id'], 'a');

      // 重新构造仓库（模拟冷启动）后仍在。
      final reopened = HostRepository(
        prefs: await _prefs(),
        secrets: InMemorySecretStore(),
      );
      expect(reopened.hosts.single.id, 'a');
    });

    test('save 更新已有主机（同 id 覆盖，不新增）', () async {
      final repo = await _repo();
      await repo.save(_host('a', name: '旧名'));
      await repo.save(_host('a', name: '新名'));
      expect(repo.hosts, hasLength(1));
      expect(repo.hosts.single.name, '新名');
    });

    test('hosts 按 lastUsedAt 倒序', () async {
      final repo = await _repo();
      await repo.save(_host('old', lastUsedAt: DateTime(2026, 1, 1)));
      await repo.save(_host('new', lastUsedAt: DateTime(2026, 3, 1)));
      await repo.save(_host('mid', lastUsedAt: DateTime(2026, 2, 1)));
      expect(repo.hosts.map((h) => h.id), ['new', 'mid', 'old']);
    });

    test('byId 命中 / 未命中', () async {
      final repo = await _repo();
      await repo.save(_host('a'));
      expect(repo.byId('a')?.id, 'a');
      expect(repo.byId('missing'), isNull);
    });

    test('损坏的 JSON 不抛异常，按空列表处理', () async {
      SharedPreferences.setMockInitialValues({kHostsPrefsKey: 'not json'});
      final prefs = await SharedPreferences.getInstance();
      final repo = HostRepository(prefs: prefs, secrets: InMemorySecretStore());
      expect(repo.hosts, isEmpty);
    });
  });

  group('令牌（secure storage）', () {
    test('save 带 token：写入 secure storage 并置 hasToken', () async {
      final secrets = InMemorySecretStore();
      SharedPreferences.setMockInitialValues({});
      final repo = HostRepository(prefs: await SharedPreferences.getInstance(), secrets: secrets);

      final saved = await repo.save(_host('a'), token: 'tok-123');
      expect(saved.hasToken, isTrue);
      expect(secrets.values[hostTokenKey('a')], 'tok-123');
      expect(await repo.tokenFor('a'), 'tok-123');
      // 明文绝不进 SharedPreferences。
      final raw = (await _prefs()).getString(kHostsPrefsKey)!;
      expect(raw.contains('tok-123'), isFalse);
    });

    test('save 不带 token：保留原有 hasToken 与令牌', () async {
      final secrets = InMemorySecretStore();
      SharedPreferences.setMockInitialValues({});
      final repo = HostRepository(prefs: await SharedPreferences.getInstance(), secrets: secrets);
      await repo.save(_host('a'), token: 'keep-me');

      final again = await repo.save(_host('a', name: '改名', hasToken: true));
      expect(again.hasToken, isTrue);
      expect(await repo.tokenFor('a'), 'keep-me');
    });

    test('token 为空字符串视为不写', () async {
      final secrets = InMemorySecretStore();
      SharedPreferences.setMockInitialValues({});
      final repo = HostRepository(prefs: await SharedPreferences.getInstance(), secrets: secrets);
      final saved = await repo.save(_host('a'), token: '');
      expect(saved.hasToken, isFalse);
      expect(secrets.values, isEmpty);
    });

    test('delete 同时删除令牌', () async {
      final secrets = InMemorySecretStore();
      SharedPreferences.setMockInitialValues({});
      final repo = HostRepository(prefs: await SharedPreferences.getInstance(), secrets: secrets);
      await repo.save(_host('a'), token: 'tok');
      await repo.delete('a');
      expect(repo.hosts, isEmpty);
      expect(secrets.values.containsKey(hostTokenKey('a')), isFalse);
      expect(await repo.tokenFor('a'), isNull);
    });

    test('令牌 key 约定为 host.<id>.token', () async {
      expect(hostTokenKey('abc'), 'host.abc.token');
    });
  });

  group('默认主机', () {
    test('setDefault 取消其他主机的 isDefault', () async {
      final repo = await _repo();
      await repo.save(_host('a', isDefault: true));
      await repo.save(_host('b'));

      final target = await repo.setDefault('b');
      expect(target.isDefault, isTrue);
      expect(repo.defaultHost?.id, 'b');
      expect(repo.byId('a')!.isDefault, isFalse);
    });

    test('save 带 isDefault 也互斥', () async {
      final repo = await _repo();
      await repo.save(_host('a', isDefault: true));
      await repo.save(_host('b', isDefault: true));
      expect(repo.defaultHost?.id, 'b');
      expect(repo.byId('a')!.isDefault, isFalse);
      expect(repo.hosts.where((h) => h.isDefault), hasLength(1));
    });

    test('setDefault 对不存在的 id 抛 ArgumentError', () async {
      final repo = await _repo();
      expect(() => repo.setDefault('nope'), throwsArgumentError);
    });
  });

  group('markUsed / rename', () {
    test('markUsed 把 lastUsedAt 推到最前', () async {
      final repo = await _repo();
      await repo.save(_host('a', lastUsedAt: DateTime(2026, 1, 1)));
      await repo.save(_host('b', lastUsedAt: DateTime(2026, 2, 1)));
      expect(repo.hosts.first.id, 'b');

      await repo.markUsed('a');
      expect(repo.hosts.first.id, 'a');
      expect(repo.byId('a')!.lastUsedAt.isAfter(DateTime(2025, 12, 31)), isTrue);
      // 持久化生效。
      final reopened = HostRepository(prefs: await _prefs(), secrets: InMemorySecretStore());
      expect(reopened.hosts.first.id, 'a');
    });

    test('markUsed 对不存在的 id 抛 ArgumentError', () async {
      final repo = await _repo();
      expect(() => repo.markUsed('nope'), throwsArgumentError);
    });

    test('rename 只改名字并持久化', () async {
      final repo = await _repo();
      await repo.save(_host('a', name: '旧名'));
      final renamed = await repo.rename('a', '家里的 NAS');
      expect(renamed.name, '家里的 NAS');
      expect(repo.byId('a')!.name, '家里的 NAS');
      final reopened = HostRepository(prefs: await _prefs(), secrets: InMemorySecretStore());
      expect(reopened.byId('a')!.name, '家里的 NAS');
    });

    test('rename 对不存在的 id 抛 ArgumentError', () async {
      final repo = await _repo();
      expect(() => repo.rename('nope', 'x'), throwsArgumentError);
    });
  });

  test('hosts 返回不可变列表', () async {
    final repo = await _repo();
    await repo.save(_host('a'));
    expect(() => repo.hosts.add(_host('b')), throwsUnsupportedError);
  });
}
