import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/api/settings_repository.dart';
import 'package:deepseek_harness_r/api/sidebar_registry.dart';

import 'support/fake_carrier.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Map<String, Object?> describeValue() => {
  'writable': true,
  'hasDocument': true,
  'namespaces': [
    {
      'ns': 'ui-theme',
      'revision': 2,
      'value': {'preference': 'dark'},
      'autoGenerate': true,
      'schema': {
        'uid': 1,
        'refs': {
          '1': {
            'type': 'object',
            'meta': <String, Object?>{},
            'dict': {'preference': 3},
          },
          '3': {'type': 'string', 'meta': <String, Object?>{}},
        },
      },
    },
  ],
};

Future<DshClient> fakeClient() async {
  final carrier = FakeCarrier(
    onCall: (endpoint, args) async => switch (endpoint) {
      'session/list' => {
        'ok': true,
        'value': {'items': <Object?>[]},
      },
      'settings/describe' => {'ok': true, 'value': describeValue()},
      'pluginInventory/list' => {
        'ok': true,
        'value': {'managementAvailable': false, 'entries': <Object?>[], 'agentPresets': <Object?>[]},
      },
      _ => {
        'ok': false,
        'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
      },
    },
  );
  return DshClient.connectCarrier(carrier, muxOptions: fastMux);
}

ProviderContainer containerWith(DshClient client) {
  final container = ProviderContainer(overrides: [dshClientProvider.overrideWithValue(client)]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('dshClientProvider', () {
    test('未覆盖时读它会抛 UnimplementedError（集成期由 host 层覆盖）', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      // riverpod 3 会把 provider 内部抛出的错误包成 ProviderException
      // （`riverpod/misc.dart` 的 `final class ProviderException`，flutter_riverpod
      // 未 re-export），所以这里只断言底层原因仍是 UnimplementedError。
      Object? caught;
      try {
        container.read(dshClientProvider);
      } on Object catch (error) {
        caught = error;
      }
      expect(caught, isNotNull);
      expect('$caught', contains('UnimplementedError'));
    });
  });

  group('仓库 providers', () {
    test('三个仓库 provider 都基于 dshClientProvider 构造', () async {
      final client = await fakeClient();
      addTearDown(client.close);
      final container = containerWith(client);

      expect(container.read(sessionRepositoryProvider), isA<SessionRepository>());
      expect(container.read(settingsRepositoryProvider), isA<SettingsRepository>());
      expect(container.read(sidebarRegistryProvider), isA<SidebarRegistry>());
      // 同一实例（Provider 默认缓存）。
      expect(
        identical(container.read(sessionRepositoryProvider), container.read(sessionRepositoryProvider)),
        isTrue,
      );
    });
  });

  group('异步 providers', () {
    test('workspacesProvider 给出工作区树', () async {
      final client = await fakeClient();
      addTearDown(client.close);
      final container = containerWith(client);

      final sub = container.listen(workspacesProvider, (_, _) {});
      addTearDown(sub.close);
      final value = await container.read(workspacesProvider.future).timeout(const Duration(seconds: 8));
      expect(value, isA<List<WorkspaceSummary>>());
      expect(value, isEmpty, reason: '没有会话也没有工作区');
    });

    test('settingsDescriptionProvider 给出 describe 结果', () async {
      final client = await fakeClient();
      addTearDown(client.close);
      final container = containerWith(client);

      final sub = container.listen(settingsDescriptionProvider, (_, _) {});
      addTearDown(sub.close);
      final description = await container
          .read(settingsDescriptionProvider.future)
          .timeout(const Duration(seconds: 8));
      expect(description.writable, isTrue);
      expect(description.keys, ['ui-theme']);
      expect(description.revisionOf('ui-theme'), 2);
    });

    test('settingsNamespaceProvider 是 family：按 ns 取视图', () async {
      final client = await fakeClient();
      addTearDown(client.close);
      final container = containerWith(client);

      final provider = settingsNamespaceProvider('ui-theme');
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);
      final view = await container.read(provider.future).timeout(const Duration(seconds: 8));
      expect(view.ns, 'ui-theme');
      expect(view.revision, 2);
      expect(view.value, {'preference': 'dark'});
      expect(view.schema.fields!.keys, ['preference']);
    });

    test('pluginInventoryProvider 透传清单', () async {
      final client = await fakeClient();
      addTearDown(client.close);
      final container = containerWith(client);

      final sub = container.listen(pluginInventoryProvider, (_, _) {});
      addTearDown(sub.close);
      final inventory = await container.read(pluginInventoryProvider.future).timeout(const Duration(seconds: 8));
      expect(inventory.managementAvailable, isFalse);
      expect(inventory.entries, isEmpty);
    });

    test('sidebarPanelsProvider 在无页面可读时退回静态表', () async {
      final client = await fakeClient();
      addTearDown(client.close);
      final container = containerWith(client);

      final sub = container.listen(sidebarPanelsProvider, (_, _) {});
      addTearDown(sub.close);
      final panels = await container.read(sidebarPanelsProvider.future).timeout(const Duration(seconds: 8));
      expect(panels.map((p) => p.id), ['plugins', 'schedules']);
    });
  });
}
