import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/api_exceptions.dart';
import 'package:deepseek_harness_r/api/settings_repository.dart';

import 'support/fake_carrier.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Map<String, Object?> namespaceView(String ns, int revision, Map<String, Object?> value) => {
  'ns': ns,
  'revision': revision,
  'value': value,
  'autoGenerate': true,
  'schema': {
    'uid': 1,
    'refs': {
      '1': {
        'type': 'object',
        'meta': <String, Object?>{},
        'dict': {'preference': 2},
      },
      '2': {'type': 'string', 'meta': <String, Object?>{}},
    },
  },
};

Map<String, Object?> describeValue(List<Map<String, Object?>> namespaces, {bool writable = true}) => {
  'writable': writable,
  'hasDocument': true,
  'namespaces': namespaces,
};

/// 一个按「revision 校验」应答 `settings/update` 的假 Host。
class FakeSettingsHost {
  FakeSettingsHost({required this.revision, required this.value});

  int revision;
  Map<String, Object?> value;
  final List<Map<String, Object?>> updates = [];
  final List<Map<String, Object?>> describes = [];

  /// 每次 update 之前先把这个 revision 换成 [revision]（模拟并发写者）。
  void Function()? beforeUpdate;

  Future<Map<String, Object?>> call(String endpoint, Map<String, Object?> args) async {
    switch (endpoint) {
      case 'settings/describe':
        describes.add(args);
        return {
          'ok': true,
          'value': describeValue([namespaceView('ui-theme', revision, value)]),
        };
      case 'settings/update':
        updates.add(args);
        beforeUpdate?.call();
        final expected = args['expectedRevision'];
        if (expected is int && expected != revision) {
          return {
            'ok': false,
            'error': {
              'code': 'settings/conflict',
              'message': 'revision moved',
              'details': {'ns': args['ns'], 'expected': expected, 'actual': revision},
            },
          };
        }
        final patch = (args['patch'] as Map).cast<String, Object?>();
        value = {...value, ...patch};
        revision += 1;
        return {
          'ok': true,
          'value': namespaceView('ui-theme', revision, value),
        };
      default:
        return {
          'ok': false,
          'error': {'code': 'gateway/not-found', 'message': 'no route $endpoint', 'details': <String, Object?>{}},
        };
    }
  }
}

Future<(DshClient, FakeCarrier)> connectFake(
  FutureOr<Map<String, Object?>> Function(String endpoint, Map<String, Object?> args) onCall,
) async {
  final carrier = FakeCarrier(onCall: onCall);
  final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
  return (client, carrier);
}

void main() {
  group('describe', () {
    test('透传 describeSettings 并按 ns 索引', () async {
      final host = FakeSettingsHost(revision: 3, value: {'preference': 'dark'});
      final (client, _) = await connectFake(host.call);
      addTearDown(client.close);
      final repository = SettingsRepository(client);

      final description = await repository.describe();
      expect(description.writable, isTrue);
      expect(description.hasDocument, isTrue);
      expect(description.keys, ['ui-theme']);
      expect(description.revisionOf('ui-theme'), 3);
      expect(description['ui-theme']!.schema.type, 'object');
      expect(host.describes, hasLength(1));
    });

    test('readNamespace 命中缓存，不重复打 RPC', () async {
      final host = FakeSettingsHost(revision: 1, value: {'preference': 'system'});
      final (client, _) = await connectFake(host.call);
      addTearDown(client.close);
      final repository = SettingsRepository(client);

      await repository.describe();
      final value = await repository.readNamespace('ui-theme');
      expect(value, {'preference': 'system'});
      expect(host.describes, hasLength(1), reason: '第二次读应该走缓存');
    });

    test('readNamespace 对未知 namespace 抛 ApiRemoteException', () async {
      final host = FakeSettingsHost(revision: 1, value: const {});
      final (client, _) = await connectFake(host.call);
      addTearDown(client.close);
      final repository = SettingsRepository(client);

      await expectLater(
        repository.readNamespace('nope'),
        throwsA(
          isA<ApiRemoteException>().having((e) => e.code, 'code', SettingsErrors.unknownNamespace),
        ),
      );
    });
  });

  group('updateNamespace 的 conflict 重放', () {
    test('首次冲突后重读 revision 并重放，最终成功', () async {
      final host = FakeSettingsHost(revision: 3, value: {'preference': 'light'});
      final (client, _) = await connectFake(host.call);
      addTearDown(client.close);
      final repository = SettingsRepository(client);
      await repository.describe();

      // 有人抢先写了一次：revision 3 → 4，第一次提交必冲突。
      host.beforeUpdate = () {
        host.revision += 1;
        host.beforeUpdate = null;
      };

      await repository.updateNamespace(
        'ui-theme',
        {'preference': 'dark'},
        expectedRevision: '3',
      );

      expect(host.updates, hasLength(2), reason: '一次失败 + 一次重放');
      expect(host.updates.first['expectedRevision'], 3);
      expect(host.updates.last['expectedRevision'], 4, reason: '重放用的是重读后的 revision');
      expect(host.updates.last['patch'], {'preference': 'dark'}, reason: 'patch 原样重放');
      expect(host.describes, hasLength(2), reason: '冲突后重新 describe 拿新 revision');
      expect(host.value, {'preference': 'dark'});
    });

    test('第二次仍冲突时抛 SettingsConflictException', () async {
      final host = FakeSettingsHost(revision: 3, value: {'preference': 'light'});
      final (client, _) = await connectFake(host.call);
      addTearDown(client.close);
      final repository = SettingsRepository(client);
      await repository.describe();

      // 每次提交前都有人改一次：说明并发写持续存在。
      host.beforeUpdate = () => host.revision += 1;

      await expectLater(
        repository.updateNamespace('ui-theme', {'preference': 'dark'}, expectedRevision: '3'),
        throwsA(
          isA<SettingsConflictException>()
              .having((e) => e.namespace, 'namespace', 'ui-theme')
              .having((e) => e.code, 'code', 'settings/conflict'),
        ),
      );
      expect(host.updates, hasLength(2), reason: '只重放一次，不无限重试');
      expect(host.value, {'preference': 'light'}, reason: '两次都没写进去');
    });

    test('非 conflict 的 Host 错误直接抛出，不做重放', () async {
      final calls = <Map<String, Object?>>[];
      Future<Map<String, Object?>> onCall(String endpoint, Map<String, Object?> args) async {
        calls.add({'endpoint': endpoint, 'args': args});
        if (endpoint == 'settings/describe') {
          return {
            'ok': true,
            'value': describeValue([namespaceView('ui-theme', 1, {'preference': 'system'})]),
          };
        }
        return {
          'ok': false,
          'error': {
            'code': 'settings/rejected',
            'message': 'schema validation failed',
            'details': {'ns': 'ui-theme'},
          },
        };
      }

      final (client, _) = await connectFake(onCall);
      addTearDown(client.close);
      final repository = SettingsRepository(client);

      await expectLater(
        repository.updateNamespace('ui-theme', {'preference': 'bogus'}, expectedRevision: '1'),
        throwsA(
          isA<ApiRemoteException>()
              .having((e) => e.code, 'code', 'settings/rejected')
              .having((e) => e, 'not conflict', isNot(isA<ApiConflictException>())),
        ),
      );
      final updates = calls.where((c) => c['endpoint'] == 'settings/update');
      expect(updates, hasLength(1));
    });

    test('expectedRevision 不是整数时抛 ArgumentError', () async {
      final host = FakeSettingsHost(revision: 1, value: const {});
      final (client, _) = await connectFake(host.call);
      addTearDown(client.close);
      final repository = SettingsRepository(client);
      await expectLater(
        repository.updateNamespace('ui-theme', const {}, expectedRevision: 'abc'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('网络失败映射成 ApiNetworkException', () async {
      Future<Map<String, Object?>> onCall(String endpoint, Map<String, Object?> args) async {
        if (endpoint == 'settings/describe') {
          return {
            'ok': true,
            'value': describeValue([namespaceView('ui-theme', 1, {'preference': 'system'})]),
          };
        }
        throw const DshTransportException('socket closed');
      }

      final (client, _) = await connectFake(onCall);
      addTearDown(client.close);
      final repository = SettingsRepository(client);
      await expectLater(
        repository.updateNamespace('ui-theme', {'preference': 'dark'}, expectedRevision: '1'),
        throwsA(isA<ApiNetworkException>()),
      );
    });

    test('update endpoint 与参数名对齐官方 descriptor', () async {
      final host = FakeSettingsHost(revision: 7, value: const {});
      final (client, _) = await connectFake(host.call);
      addTearDown(client.close);
      final repository = SettingsRepository(client);
      await repository.updateNamespace('ui-theme', {'preference': 'dark'}, expectedRevision: '7');

      final args = host.updates.single;
      expect(args.keys, containsAll(['ns', 'patch', 'expectedRevision']));
      expect(args['ns'], 'ui-theme');
      expect(args['expectedRevision'], 7);
    });
  });

  group('mutateNamespace 的 conflict 重放', () {
    test('mutate 冲突后也用新 revision 重放一次', () async {
      final calls = <Map<String, Object?>>[];
      var revision = 2;
      var bumped = false;
      Future<Map<String, Object?>> onCall(String endpoint, Map<String, Object?> args) async {
        calls.add({'endpoint': endpoint, 'args': args});
        if (endpoint == 'settings/describe') {
          return {
            'ok': true,
            'value': describeValue([namespaceView('ui-theme', revision, {'preference': 'light'})]),
          };
        }
        if (!bumped) {
          bumped = true;
          revision += 1; // 有人抢先写
          return {
            'ok': false,
            'error': {
              'code': 'settings/conflict',
              'message': 'moved',
              'details': {'ns': 'ui-theme', 'expected': 2, 'actual': revision},
            },
          };
        }
        return {
          'ok': true,
          'value': namespaceView('ui-theme', revision + 1, {'preference': 'dark'}),
        };
      }

      final (client, _) = await connectFake(onCall);
      addTearDown(client.close);
      final repository = SettingsRepository(client);
      final view = await repository.mutateNamespace(
        'ui-theme',
        [const SettingsOp.set(['preference'], 'dark')],
        expectedRevision: 2,
      );
      expect(view.value, {'preference': 'dark'});
      final mutates = calls.where((c) => c['endpoint'] == 'settings/mutate').toList();
      expect(mutates, hasLength(2));
      expect((mutates.last['args']! as Map)['expectedRevision'], 3, reason: '重放用重读后的 revision');
      expect((mutates.last['args']! as Map)['ops'], [
        {'op': 'set', 'path': ['preference'], 'value': 'dark'},
      ]);
    });

    test('mutate 两次冲突抛 SettingsConflictException', () async {
      Future<Map<String, Object?>> onCall(String endpoint, Map<String, Object?> args) async {
        if (endpoint == 'settings/describe') {
          return {
            'ok': true,
            'value': describeValue([namespaceView('ui-theme', 2, {'preference': 'light'})]),
          };
        }
        return {
          'ok': false,
          'error': {
            'code': 'settings/conflict',
            'message': 'moved',
            'details': {'ns': 'ui-theme', 'expected': 2, 'actual': 9},
          },
        };
      }

      final (client, _) = await connectFake(onCall);
      addTearDown(client.close);
      final repository = SettingsRepository(client);
      await expectLater(
        repository.mutateNamespace(
          'ui-theme',
          [const SettingsOp.set(['preference'], 'dark')],
          expectedRevision: 2,
        ),
        throwsA(isA<SettingsConflictException>().having((e) => e.namespace, 'namespace', 'ui-theme')),
      );
    });
  });

  group('pluginInventory', () {
    test('透传 pluginInventory/list', () async {
      final (client, carrier) = await connectFake((endpoint, args) async {
        expect(endpoint, 'pluginInventory/list');
        return {
          'ok': true,
          'value': {
            'managementAvailable': true,
            'entries': [
              {'entryId': 'include:subagent', 'moduleName': '@deepseek-ai/dsh-subagent', 'enabled': true},
            ],
            'agentPresets': <Object?>[],
          },
        };
      });
      addTearDown(client.close);
      final inventory = await SettingsRepository(client).pluginInventory();
      expect(inventory.managementAvailable, isTrue);
      expect(inventory.entries.single.rowId, 'subagent');
      expect(carrier.calls.single['endpoint'], 'pluginInventory/list');
    });
  });
}
