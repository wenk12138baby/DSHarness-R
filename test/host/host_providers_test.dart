/// providers 冒烟测试：验证 Riverpod 3.5 下容器能真的建起来，
/// 以及 ActiveHostNotifier 的 activate / clear / restore 行为。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/host_repository.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';

HostProfile _host(String id, {bool isDefault = false, String gatewayKind = 'unknown'}) => HostProfile(
  id: id,
  name: '主机 $id',
  baseUri: Uri.parse('http://192.0.2.5:13900'),
  isDefault: isDefault,
  gatewayKind: gatewayKind,
  createdAt: DateTime(2026, 1, 1),
  lastUsedAt: DateTime(2026, 1, 1),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySecretStore secrets;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    secrets = InMemorySecretStore();
    container = ProviderContainer(
      overrides: [secretStoreProvider.overrideWithValue(secrets)],
    );
    addTearDown(container.dispose);
  });

  test('secretStoreProvider 默认是 SecureSecretStore', () {
    final plain = ProviderContainer();
    addTearDown(plain.dispose);
    expect(plain.read(secretStoreProvider), isA<SecureSecretStore>());
  });

  test('hostRepositoryProvider 能构造出仓库', () async {
    final repo = await container.read(hostRepositoryProvider.future);
    expect(repo, isA<HostRepository>());
    expect(repo.hosts, isEmpty);
  });

  test('hostsProvider 反映仓库当前内容', () async {
    expect(await container.read(hostsProvider.future), isEmpty);

    final repo = await container.read(hostRepositoryProvider.future);
    await repo.save(_host('a'));
    // hostsProvider 是 FutureProvider，读到空列表后不会自己重算，
    // 写操作之后需要显式 invalidate（ActiveHostNotifier.activate 内已这么做）。
    container.invalidate(hostsProvider);

    final hosts = await container.read(hostsProvider.future);
    expect(hosts.map((h) => h.id), ['a']);
  });

  test('activeHostProvider 初值为 null', () {
    expect(container.read(activeHostProvider), isNull);
  });

  test('activate 设置 state 并更新 lastUsedAt', () async {
    final repo = await container.read(hostRepositoryProvider.future);
    final saved = await repo.save(_host('a'));

    await container.read(activeHostProvider.notifier).activate(saved);

    final active = container.read(activeHostProvider);
    expect(active, isNotNull);
    expect(active!.id, 'a');
    expect(active.lastUsedAt.isAfter(saved.lastUsedAt), isTrue);
  });

  test('clear 把 state 置回 null', () async {
    final repo = await container.read(hostRepositoryProvider.future);
    final saved = await repo.save(_host('a'));
    final notifier = container.read(activeHostProvider.notifier);

    await notifier.activate(saved);
    expect(container.read(activeHostProvider), isNotNull);

    await notifier.clear();
    expect(container.read(activeHostProvider), isNull);
  });

  test('restore 优先用上次激活，否则退回 defaultHost', () async {
    final repo = await container.read(hostRepositoryProvider.future);
    final def = await repo.save(_host('def', isDefault: true));
    final other = await repo.save(_host('other'));
    final notifier = container.read(activeHostProvider.notifier);

    // 没有「上次激活」时退回默认主机。
    expect((await notifier.restore())?.id, def.id);

    // 激活过 other 之后再 restore 应拿到 other。
    await notifier.activate(other);
    final fresh = ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(secrets)]);
    addTearDown(fresh.dispose);
    // 同一个 mock prefs 后端，新的容器也能读到 lastActive。
    expect((await fresh.read(activeHostProvider.notifier).restore())?.id, other.id);
  });

  test('activate 一个不在仓库里的 id 会抛错（markUsed 校验）', () async {
    final ghost = _host('ghost');
    await expectLater(
      container.read(activeHostProvider.notifier).activate(ghost),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('hostsProvider 带上 gatewayKind（列表页/连接页要读它）', () async {
    final repo = await container.read(hostRepositoryProvider.future);
    await repo.save(_host('a'));
    container.invalidate(hostsProvider);

    var hosts = await container.read(hostsProvider.future);
    expect(hosts.single.gatewayKind, 'unknown');

    await repo.setGatewayKind('a', 'fnos-gateway');
    container.invalidate(hostsProvider);
    hosts = await container.read(hostsProvider.future);
    expect(hosts.single.gatewayKind, 'fnos-gateway');
  });

  test('activate 之后 state 里看到的是仓库最新 profile（含 gatewayKind）', () async {
    final repo = await container.read(hostRepositoryProvider.future);
    final saved = await repo.save(_host('a'));
    await repo.setGatewayKind(saved.id, 'native-dsh');

    await container.read(activeHostProvider.notifier).activate(saved);
    // activate 自己会 markUsed 并重新读仓库，state 里的 kind 必须是新的。
    expect(container.read(activeHostProvider)!.gatewayKind, 'native-dsh');
  });
}
