/// 一级页账号卡副行：`getProfile` + `getBalance` 的取数与降级。
///
/// 对应调研《DSH-R-余额接口调研.md》§4.2 / §5.2：余额优先、账号回退、
/// 8s 短超时、`0` 是有效读数、任何失败静默降级成掩码账号。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_exceptions.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';

import 'support/fake_carrier.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Future<(DshClient, FakeCarrier)> clientWith(
  FutureOr<Map<String, Object?>> Function(String endpoint, Map<String, Object?> args) handler,
) async {
  final carrier = FakeCarrier(onCall: handler);
  final client = await DshClient.connectCarrier(carrier, muxOptions: fastMux);
  return (client, carrier);
}

Map<String, Object?> ok(Object? value) => {'ok': true, 'value': value};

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
  group('formatBalanceText（副行文案）', () {
    test('普通金额：余额 ¥91.53，两位小数', () {
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '91.53')), '余额 ¥91.53');
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '91.5')), '余额 ¥91.50');
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '91')), '余额 ¥91.00');
    });

    test('0 是有效读数：余额 ¥0.00（不是「获取不到」）', () {
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0')), '余额 ¥0.00');
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0.00')), '余额 ¥0.00');
      // Platform 的十进制文法允许 `0E-16` 这种指数形式的 0。
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0E-16')), '余额 ¥0.00');
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0.0e+3')), '余额 ¥0.00');
    });

    test('小于 0.01 的非零：<¥0.01（与官方 formatBalance 一致）', () {
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0.001')), '余额 <¥0.01');
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0.004')), '余额 <¥0.01');
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0.01')), '余额 ¥0.01');
    });

    test('截断而不是四舍五入（不丢服务端精度）', () {
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '0.619')), '余额 ¥0.61');
      expect(formatBalanceText(const AccountWallet(currency: 'CNY', balance: '91.539')), '余额 ¥91.53');
    });

    test('USD 用 \$ 符号、未知币种保留代码；null 钱包为 null', () {
      expect(formatBalanceText(const AccountWallet(currency: 'USD', balance: '12.00')), r'余额 $12.00');
      expect(formatBalanceText(const AccountWallet(currency: 'HKD', balance: '12.00')), '余额 HKD 12.00');
      expect(formatBalanceText(null), isNull);
    });
  });

  group('maskContact（账号回退掩码）', () {
    test('手机号：保留前 3 后 2', () {
      expect(maskContact('13812345600'), '138******00', reason: '11 位手机号保留前 3 后 2');
      expect(maskContact(' 13812345600 '), '138******00');
    });

    test('邮箱：本地部分首字符 + *** + @域名', () {
      expect(maskContact('user@example.com'), 'w***@example.com');
      expect(maskContact('a@x.com'), 'a***@x.com');
    });

    test('已含 * 的串原样保留（Platform 通常已脱敏）', () {
      expect(maskContact('138*******00'), '138*******00');
      expect(maskContact('a***@x.com'), 'a***@x.com');
    });

    test('昵称原样、空为 null', () {
      expect(maskContact('测试用户'), '测试用户');
      expect(maskContact(null), isNull);
      expect(maskContact('   '), isNull);
    });

    test('一级页永不显示完整明文', () {
      expect(maskContact('13812345600'), isNot(contains('4566')));
      expect(maskContact('user@example.com'), isNot(contains('user@')));
    });
  });

  group('AccountRepository.fetchBalanceView', () {
    test('已登录 + 余额：balanceText 优先，附掩码 contact', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady([
            wallet('USD', '12.00'),
            wallet('CNY', '91.53'),
          ]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final view = await AccountRepository(client).fetchBalanceView();
      expect(view, isNotNull);
      expect(view!.hasBalance, isTrue);
      expect(view.balanceText, '余额 ¥91.53', reason: '优先 CNY，不是数组第一个 USD');
      expect(view.fallbackText, '138*******00');

      // 两个 RPC 的 client 参数都是 AccountClientMetadata 三字段。
      final carrier = (client.carrier as FakeCarrier);
      for (final endpoint in ['account/getProfile', 'account/getBalance']) {
        final call = carrier.calls.firstWhere((c) => c['endpoint'] == endpoint);
        final meta = (call['args'] as Map)['client']! as Map;
        expect(meta.keys, containsAll(<String>['version', 'locale', 'timezoneOffsetSeconds']));
        expect(meta['timezoneOffsetSeconds'], isA<int>());
      }
    });

    test('余额为空数组：静默降级成掩码账号，balanceText 为 null', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady(<Object?>[], <Object?>[]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final view = await AccountRepository(client).fetchBalanceView();
      expect(view, isNotNull);
      expect(view!.hasBalance, isFalse);
      expect(view.balanceText, isNull);
      expect(view.fallbackText, '138*******00');
    });

    test('只有赠金：primary 回退赠金', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady(<Object?>[], [wallet('CNY', '0.62')]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final view = await AccountRepository(client).fetchBalanceView();
      expect(view!.balanceText, '余额 ¥0.62');
    });

    test('0 余额：显示 余额 ¥0.00，不退化成账号', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(),
          'account/getBalance' => balanceReady([wallet('CNY', '0')]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final view = await AccountRepository(client).fetchBalanceView();
      expect(view!.hasBalance, isTrue, reason: '0 是有效读数');
      expect(view.balanceText, '余额 ¥0.00');
    });

    test('status=failed：降级账号，不抛错', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(),
          'account/getBalance' => ok({'status': 'failed'}),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final view = await AccountRepository(client).fetchBalanceView();
      expect(view!.balanceText, isNull);
      expect(view.fallbackText, '138*******00');
    });

    test('Host 无 account 命名空间：profile 也拿不到 → null（不抛错）', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return {
          'ok': false,
          'error': {'code': 'gateway/not-found', 'message': 'no route', 'details': <String, Object?>{}},
        };
      });
      addTearDown(client.close);

      expect(await AccountRepository(client).fetchBalanceView(), isNull);
    });

    test('未登录：不调 getBalance（省一次 RPC）', () async {
      final (client, carrier) = await clientWith((endpoint, args) async => ok(null));
      addTearDown(client.close);

      expect(await AccountRepository(client).fetchBalanceView(), isNull);
      expect(carrier.calls.map((c) => c['endpoint']), ['account/getProfile']);
    });

    test('profile 失败（status=failed）：不调 getBalance', () async {
      final (client, carrier) = await clientWith((endpoint, args) async => ok({'status': 'failed'}));
      addTearDown(client.close);

      expect(await AccountRepository(client).fetchBalanceView(), isNull);
      expect(carrier.calls.any((c) => c['endpoint'] == 'account/getBalance'), isFalse);
    });

    test('余额超时：按获取不到处理，不抛错，回退账号', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        if (endpoint == 'account/getProfile') return profileReady();
        // 永不应答 → 触发 timeout。
        return Completer<Map<String, Object?>>().future;
      });
      addTearDown(client.close);

      final view = await AccountRepository(
        client,
      ).fetchBalanceView(timeout: const Duration(milliseconds: 100));
      expect(view, isNotNull);
      expect(view!.balanceText, isNull, reason: '超时不显示 0.00');
      expect(view.fallbackText, '138*******00');
    });

    test('余额链路异常：同样静默降级，不把错误抛给一级页', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        if (endpoint == 'account/getProfile') return profileReady();
        throw const DshTransportException('down');
      });
      addTearDown(client.close);

      final view = await AccountRepository(client).fetchBalanceView();
      expect(view!.balanceText, isNull);
      expect(view.fallbackText, '138*******00');
    });

    test('contact 为空：fallbackText 退回 name；全空则 null', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(name: '测试用户', contact: null),
          'account/getBalance' => ok({'status': 'failed'}),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final view = await AccountRepository(client).fetchBalanceView();
      expect(view!.fallbackText, '测试用户');

      final (client2, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(name: null, contact: null),
          'account/getBalance' => ok({'status': 'failed'}),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client2.close);

      final view2 = await AccountRepository(client2).fetchBalanceView();
      expect(view2!.balanceText, isNull);
      expect(view2.fallbackText, isNull, reason: '由卡片兜底「已登录」');
    });

    test('profile 链路异常仍抛 ApiException（不吞真实错误）', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        throw const DshTransportException('down');
      });
      addTearDown(client.close);

      await expectLater(
        AccountRepository(client).fetchBalanceView(),
        throwsA(isA<ApiNetworkException>()),
      );
    });
  });

  group('accountBalanceProvider', () {
    test('读 getProfile + getBalance，暴露 AccountBalanceView', () async {
      final (client, _) = await clientWith((endpoint, args) async {
        return switch (endpoint) {
          'account/getProfile' => profileReady(contact: 'a***@x.com'),
          'account/getBalance' => balanceReady([wallet('CNY', '91.53')]),
          _ => throw StateError('unexpected $endpoint'),
        };
      });
      addTearDown(client.close);

      final container = ProviderContainer(overrides: [dshClientProvider.overrideWithValue(client)]);
      addTearDown(container.dispose);
      final view = await container.read(accountBalanceProvider.future);
      expect(view!.balanceText, '余额 ¥91.53');
      expect(view.fallbackText, 'a***@x.com');
    });
  });
}
