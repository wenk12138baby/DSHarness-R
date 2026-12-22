import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:test/test.dart';

import 'support/fake_dsh.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Map<String, Object?> ok(Object? value) => {'ok': true, 'value': value};

Map<String, Object?> failure(String code, String message) => {
  'ok': false,
  'error': {'code': code, 'message': message, 'details': <String, Object?>{}},
};

Map<String, Object?> ready(List<Object?> value, List<Object?> bonusWallets) => {
  'status': 'ready',
  'value': value,
  'bonusWallets': bonusWallets,
};

Map<String, Object?> wallet(String currency, String balance) => {'currency': currency, 'balance': balance};

void main() {
  group('account/getBalance', () {
    late FakeDsh host;

    setUp(() async => host = await FakeDsh.start());
    tearDown(() async => host.close());

    Future<DshClient> connect() async {
      final client = await DshClient.connect(baseUri: host.baseUri, token: FakeDsh.token, muxOptions: fastMux);
      addTearDown(client.close);
      return client;
    }

    Map<String, Object?> argsOf(String endpoint) {
      final call = host.rpcCalls.lastWhere((c) => c['method'] == endpoint);
      return ((call['payload']! as Map)['args']! as Map).cast<String, Object?>();
    }

    test('ready 多币种：value 归 recharge、bonusWallets 归 bonus，primary 取 CNY', () async {
      host.handlers['account/getBalance'] = (_) => ok(
        ready(<Object?>[wallet('USD', '12.00'), wallet('CNY', '91.53')], <Object?>[wallet('CNY', '0.62')]),
      );

      final client = await connect();
      final balance = await client.getBalance();

      expect(balance, isNotNull);
      expect(balance!.recharge.map((w) => w.currency), ['USD', 'CNY']);
      expect(balance.recharge.map((w) => w.balance), ['12.00', '91.53']);
      expect(balance.bonus.single.balance, '0.62');
      // 优先 CNY，而不是数组第一个（USD）。
      expect(balance.primaryAmount, '91.53');
      expect(balance.primaryCurrency, 'CNY');

      // wire 参数：client 三字段，一个都不少。
      final clientArgs = argsOf('account/getBalance')['client']! as Map;
      expect(clientArgs.keys, containsAll(<String>['version', 'locale', 'timezoneOffsetSeconds']));
      expect(clientArgs['version'], isA<String>());
      expect((clientArgs['version']! as String), isNotEmpty);
      expect(clientArgs['locale'], isA<String>());
      expect(clientArgs['timezoneOffsetSeconds'], isA<int>());
    });

    test('只有赠金：value 空数组时 primary 回退到 bonus', () async {
      host.handlers['account/getBalance'] = (_) => ok(ready(<Object?>[], <Object?>[wallet('USD', '3.20')]));

      final client = await connect();
      final balance = await client.getBalance();

      expect(balance, isNotNull);
      expect(balance!.recharge, isEmpty);
      expect(balance.bonus.single.balance, '3.20');
      expect(balance.primaryAmount, '3.20');
      expect(balance.primaryCurrency, 'USD');
    });

    test('两个数组都空：视为获取不到（null），不是 ¥0.00', () async {
      host.handlers['account/getBalance'] = (_) => ok(ready(<Object?>[], <Object?>[]));

      final client = await connect();
      expect(await client.getBalance(), isNull);
    });

    test('status=failed：视为获取不到（null）', () async {
      host.handlers['account/getBalance'] = (_) => ok({'status': 'failed'});

      final client = await connect();
      expect(await client.getBalance(), isNull);
    });

    test('balance 为 0 是有效读数：不当失败', () async {
      host.handlers['account/getBalance'] = (_) => ok(ready(<Object?>[wallet('CNY', '0')], <Object?>[]));

      final client = await connect();
      final balance = await client.getBalance();

      expect(balance, isNotNull);
      expect(balance!.primaryAmount, '0');
      expect(balance.primaryCurrency, 'CNY');
    });

    test('null（未登录 / 凭据换了）：视为获取不到', () async {
      host.handlers['account/getBalance'] = (_) => ok(null);

      final client = await connect();
      expect(await client.getBalance(), isNull);
    });

    test('Host 没有 account 命名空间（gateway/not-found）：降级 null，不抛错', () async {
      host.handlers['account/getBalance'] = (_) => failure('gateway/not-found', 'no such endpoint');

      final client = await connect();
      expect(await client.getBalance(), isNull);
    });

    test('其他 Host 错误（gateway/internal）照常抛出', () async {
      host.handlers['account/getBalance'] = (_) => failure('gateway/internal', 'boom');

      final client = await connect();
      await expectLater(client.getBalance(), throwsA(isA<DshRemoteException>()));
    });

    test('异常形状（status 缺失 / 脏 wallet）按「获取不到」处理', () async {
      host.handlers['account/getBalance'] = (_) => ok({
        'status': 'ready',
        'value': [
          {'currency': null, 'balance': '1.00'},
          {'currency': 'CNY', 'balance': '  '},
        ],
        'bonusWallets': 'not-a-list',
      });

      final client = await connect();
      expect(await client.getBalance(), isNull);
    });
  });
}
