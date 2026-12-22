/// `AccountRepository` 的二级页读数：`getState` 门控、links 来源、双余额映射。
///
/// 对应调研《DSH-R-余额接口调研.md》§2.3 / §4.2 / §5.2：
/// * `getState().status === 'signed-out'` 时**不查余额**（省 RPC）；
/// * `usageUrl` / `topUpUrl` 只从 Host 的 `links` 取，拿不到才用兜底；
/// * `value` = 充值余额、`bonusWallets` = 赠送余额，多币种优先 CNY；
/// * 任何失败都不抛错，金额为 `null`（UI 显示 `--`）。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';

import '../../api/support/fake_carrier.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Future<(DshClient, FakeCarrier)> clientWith(
  FutureOr<Map<String, Object?>> Function(String endpoint, Map<String, Object?> args) handler,
) async {
  final carrier = FakeCarrier(onCall: handler);
  final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
  return (client, carrier);
}

Map<String, Object?> ok(Object? value) => {'ok': true, 'value': value};

Map<String, Object?> stateValue({
  String status = 'credential-stored',
  String usageUrl = 'https://platform.deepseek.com/usage',
  String topUpUrl = 'https://platform.deepseek.com/top_up',
}) => ok({
  'status': status,
  'links': {'usageUrl': usageUrl, 'topUpUrl': topUpUrl},
  'attempt': null,
});

Map<String, Object?> profileReady({String? name = '测试用户', String? contact = '138*******00'}) => ok({
  'status': 'ready',
  'value': {'id': 'u-1', 'name': name, 'contact': contact},
});

Map<String, Object?> balanceReady(List<Object?> recharge, [List<Object?> bonus = const []]) => ok({
  'status': 'ready',
  'value': recharge,
  'bonusWallets': bonus,
});

Map<String, Object?> wallet(String currency, String balance) => {'currency': currency, 'balance': balance};

void main() {
  group('fetchState', () {
    test('解析 status 与 links', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        expect(endpoint, 'account/getState');
        // 无参方法：payload 必须是空 map（Host 的 parameters 是 `[]`）。
        expect(args, isEmpty);
        return stateValue(usageUrl: 'https://platform.example.test/usage');
      });
      addTearDown(client.close);

      final state = await AccountRepository(client).fetchState();
      expect(state, isNotNull);
      expect(state!.signedIn, isTrue);
      expect(state.links.usageUrl, Uri.parse('https://platform.example.test/usage'));
      expect(state.links.topUpUrl, Uri.parse('https://platform.deepseek.com/top_up'));
    });

    test('signed-out → signedIn=false', () async {
      final (client, _) = await clientWith((_, _) async => stateValue(status: 'signed-out'));
      addTearDown(client.close);

      final state = await AccountRepository(client).fetchState();
      expect(state!.signedIn, isFalse);
    });

    test('Host 没有 account 命名空间 → null（不抛）', () async {
      final (client, _) = await clientWith(
        (_, _) async => {
          'ok': false,
          'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
        },
      );
      addTearDown(client.close);

      expect(await AccountRepository(client).fetchState(), isNull);
    });

    test('links 不是 http(s) → 整组退回兜底', () async {
      final (client, _) = await clientWith(
        (_, _) async => stateValue(usageUrl: 'file:///etc/passwd', topUpUrl: ''),
      );
      addTearDown(client.close);

      final state = await AccountRepository(client).fetchState();
      expect(state!.links.usageUrl, AccountLinks.fallback.usageUrl);
      expect(state.links.topUpUrl, AccountLinks.fallback.topUpUrl);
    });
  });

  group('fetchOverview', () {
    test('未登录：不查 profile，也不查 balance（省两次 RPC）', () async {
      final (client, carrier) = await clientWith((endpoint, args) async {
        if (endpoint == 'account/getState') return stateValue(status: 'signed-out');
        throw StateError('不该调用 $endpoint');
      });
      addTearDown(client.close);

      final overview = await AccountRepository(client).fetchOverview();
      expect(overview.signedIn, isFalse);
      expect(overview.profile.loggedIn, isFalse);
      expect(overview.rechargeAmount, isNull);
      expect(overview.bonusAmount, isNull);

      final endpoints = carrier.calls.map((c) => c['endpoint']).toList();
      expect(endpoints, ['account/getState'], reason: '未登录不应发 getProfile / getBalance');
    });

    test('已登录：双余额分别来自 value 与 bonusWallets，多币种优先 CNY', () async {
      final (client, carrier) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getState' => stateValue(),
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady(
            [wallet('USD', '12.00'), wallet('CNY', '91.53')],
            [wallet('USD', '1.00'), wallet('CNY', '0.62')],
          ),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final overview = await AccountRepository(client).fetchOverview();
      expect(overview.signedIn, isTrue);
      expect(overview.profile.displayName, '测试用户');
      expect(overview.rechargeAmount, '¥91.53', reason: '充值余额取 value，优先 CNY');
      expect(overview.bonusAmount, '¥0.62', reason: '赠送余额取 bonusWallets，优先 CNY');

      final endpoints = carrier.calls.map((c) => c['endpoint']).toList();
      expect(
        endpoints,
        containsAll(<String>['account/getState', 'account/getProfile', 'account/getBalance']),
      );
      final balanceCall = carrier.calls.firstWhere((c) => c['endpoint'] == 'account/getBalance');
      final meta = (balanceCall['args'] as Map)['client']! as Map;
      expect(meta.keys, containsAll(<String>['version', 'locale', 'timezoneOffsetSeconds']));
    });

    test('0 余额是有效读数：¥0.00（不是 --）', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getState' => stateValue(),
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady([wallet('CNY', '0')]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final overview = await AccountRepository(client).fetchOverview();
      expect(overview.rechargeAmount, '¥0.00');
      expect(overview.bonusAmount, isNull, reason: '赠金数组为空 → 无读数，不编造 0.00');
    });

    test('余额 status=failed：资料照常、金额为 null（不抛）', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getState' => stateValue(),
          'account/getProfile' => profileReady(),
          'account/getBalance' => ok({'status': 'failed'}),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final overview = await AccountRepository(client).fetchOverview();
      expect(overview.signedIn, isTrue);
      expect(overview.profile.displayName, '测试用户');
      expect(overview.rechargeAmount, isNull);
      expect(overview.bonusAmount, isNull);
    });

    test('余额链路异常也静默降级（不抛给页面）', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getState' => stateValue(),
          'account/getProfile' => profileReady(),
          'account/getBalance' => {
            'ok': false,
            'error': {'code': 'gateway/timeout', 'message': 'slow', 'details': <String, Object?>{}},
          },
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final overview = await AccountRepository(client).fetchOverview();
      expect(overview.rechargeAmount, isNull);
      expect(overview.bonusAmount, isNull);
    });

    test('getState 不可用（旧 Host）：退化成直接读资料 + 余额，兜底 links', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getState' => {
            'ok': false,
            'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
          },
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady([wallet('CNY', '8.00')]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final overview = await AccountRepository(client).fetchOverview();
      expect(overview.signedIn, isTrue);
      expect(overview.rechargeAmount, '¥8.00');
      expect(overview.links.usageUrl, AccountLinks.fallback.usageUrl);
    });

    test('links 来自 Host（不硬编码 platform.deepseek.com）', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getState' => stateValue(
            usageUrl: 'https://platform.example.test/usage',
            topUpUrl: 'https://platform.example.test/top_up',
          ),
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady([wallet('CNY', '1.00')]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final overview = await AccountRepository(client).fetchOverview();
      expect(overview.links.usageUrl, Uri.parse('https://platform.example.test/usage'));
      expect(overview.links.topUpUrl, Uri.parse('https://platform.example.test/top_up'));
    });
  });

  group('signOut', () {
    test('Host 成功 → true', () async {
      final (client, carrier) = await clientWith((endpoint, args) async {
        expect(endpoint, 'account/signOut');
        return stateValue(status: 'signed-out');
      });
      addTearDown(client.close);

      expect(await AccountRepository(client).signOut(), isTrue);
      final call = carrier.calls.single;
      expect((call['args'] as Map)['client'], isA<Map>());
    });

    test('Host 没有该端点 → false（绝不假装成功）', () async {
      final (client, _) = await clientWith(
        (_, _) async => {
          'ok': false,
          'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
        },
      );
      addTearDown(client.close);

      expect(await AccountRepository(client).signOut(), isFalse);
    });

    test('Host 业务错误 → false', () async {
      final (client, _) = await clientWith(
        (_, _) async => {
          'ok': false,
          'error': {'code': 'account/storage-failed', 'message': 'bad store', 'details': <String, Object?>{}},
        },
      );
      addTearDown(client.close);

      expect(await AccountRepository(client).signOut(), isFalse);
    });
  });
}
