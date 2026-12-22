import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_exceptions.dart';

import 'support/fake_carrier.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Future<(DshClient, FakeCarrier)> clientWith(
  FutureOr<Map<String, Object?>> Function(String endpoint, Map<String, Object?> args) handler,
) async {
  final carrier = FakeCarrier(onCall: handler);
  final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
  return (client, carrier);
}

void main() {
  group('AccountRepository.fetch', () {
    test('已登录：拿到 name / avatarUrl', () async {
      final (client, carrier) = await clientWith((endpoint, args) async {
        if (endpoint != 'account/getProfile') {
          return {
            'ok': false,
            'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
          };
        }
        return {
          'ok': true,
          'value': {
            'status': 'ready',
            'value': {
              'id': 'u-1',
              'name': '测试用户',
              'contact': 'a***@x.com',
              'avatarUrl': 'https://example.test/avatar.png',
            },
          },
        };
      });
      addTearDown(client.close);

      final profile = await AccountRepository(client).fetch();
      expect(profile.loggedIn, isTrue);
      expect(profile.displayName, '测试用户');
      expect(profile.avatarUrl, 'https://example.test/avatar.png');

      // 请求体带 AccountClientMetadata 三字段。
      final call = carrier.calls.firstWhere((c) => c['endpoint'] == 'account/getProfile');
      final payload = (call['args'] as Map)['client'] as Map;
      expect(payload.keys, containsAll(<String>['version', 'locale', 'timezoneOffsetSeconds']));
      expect(payload['timezoneOffsetSeconds'], isA<int>());
    });

    test('未登录：getProfile 返回 null → loggedIn=false', () async {
      final (client, _) = await clientWith((endpoint, args) async => {'ok': true, 'value': null});
      addTearDown(client.close);

      final profile = await AccountRepository(client).fetch();
      expect(profile.loggedIn, isFalse);
      expect(profile.displayName, isNull);
      expect(profile.avatarUrl, isNull);
    });

    test('ready 但字段为 null：loggedIn=true，展示字段为 null', () async {
      final (client, _) = await clientWith(
        (endpoint, args) async => {
          'ok': true,
          'value': {
            'status': 'ready',
            'value': {'id': null, 'name': null, 'contact': null},
          },
        },
      );
      addTearDown(client.close);

      final profile = await AccountRepository(client).fetch();
      expect(profile.loggedIn, isTrue);
      expect(profile.displayName, isNull);
      expect(profile.avatarUrl, isNull);
    });

    test('status=failed：当未登录处理，不抛错', () async {
      final (client, _) = await clientWith(
        (endpoint, args) async => {
          'ok': true,
          'value': {'status': 'failed'},
        },
      );
      addTearDown(client.close);
      expect((await AccountRepository(client).fetch()).loggedIn, isFalse);
    });

    test('Host 没有 account 命名空间（gateway/not-found）：降级为未登录', () async {
      final (client, _) = await clientWith(
        (endpoint, args) async => {
          'ok': false,
          'error': {'code': 'gateway/not-found', 'message': 'no such endpoint', 'details': <String, Object?>{}},
        },
      );
      addTearDown(client.close);
      expect((await AccountRepository(client).fetch()).loggedIn, isFalse);
    });

    test('链路失败仍然抛 ApiException（不吞掉真实错误）', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        throw const DshTransportException('down');
      });
      addTearDown(client.close);
      await expectLater(
        AccountRepository(client).fetch(),
        throwsA(allOf(isA<ApiNetworkException>(), isA<ApiException>())),
      );
    });

    test('白空格名字被规整成 null', () async {
      final (client, _) = await clientWith(
        (endpoint, args) async => {
          'ok': true,
          'value': {
            'status': 'ready',
            'value': {'id': 'u-1', 'name': '   ', 'contact': 'x', 'avatarUrl': '  '},
          },
        },
      );
      addTearDown(client.close);

      final profile = await AccountRepository(client).fetch();
      expect(profile.loggedIn, isTrue);
      expect(profile.displayName, isNull);
      expect(profile.avatarUrl, isNull);
    });
  });
}
