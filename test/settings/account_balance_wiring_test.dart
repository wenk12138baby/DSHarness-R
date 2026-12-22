/// 接线验证：`accountSubtitleProvider` 已接 `accountBalanceProvider`，
/// 一级页账号卡真的会显示「余额 ¥91.53」，余额拿不到时回退掩码账号。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';

import '../api/support/fake_carrier.dart';
import 'support/test_kit.dart';

const fastMux = MuxOptions(readyTimeout: Duration(seconds: 2), retryCaps: [Duration(milliseconds: 20)]);

Map<String, Object?> ok(Object? value) => {'ok': true, 'value': value};

Future<DshClient> clientWith(
  FutureOr<Map<String, Object?>> Function(String endpoint, Map<String, Object?> args) handler,
) async {
  final client = await DshClient.connectCarrier(FakeCarrier(onCall: handler), muxOptions: fastMux);
  return client;
}

Map<String, Object?> profileReady({String? contact = '138*******00'}) => ok({
  'status': 'ready',
  'value': {'id': 'u-1', 'name': '测试用户', 'contact': contact},
});

Map<String, Object?> balanceReady(List<Object?> recharge) => ok({
  'status': 'ready',
  'value': recharge,
  'bonusWallets': <Object?>[],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpCard(WidgetTester tester, DshClient client) async {
    final container = ProviderContainer(overrides: [dshClientProvider.overrideWithValue(client)]);
    addTearDown(container.dispose);
    usePhoneScreen(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // 只挂账号卡，验证 provider 链路；卡片内部就是一级页那一行。
        child: testApp(SettingsAccountSection(onTap: () {})),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('有余额：副行显示「余额 ¥91.53」，不显示掩码账号', (tester) async {
    final client = await clientWith((endpoint, args) async {
      return switch (endpoint) {
        'account/getProfile' => profileReady(),
        'account/getBalance' => balanceReady([
          {'currency': 'CNY', 'balance': '91.53'},
        ]),
        _ => ok(null),
      };
    });
    addTearDown(client.close);

    await pumpCard(tester, client);
    expect(find.text('余额 ¥91.53'), findsOneWidget);
    expect(find.text('138*******00'), findsNothing);
  });

  testWidgets('余额为空数组：副行回退掩码账号', (tester) async {
    final client = await clientWith((endpoint, args) async {
      return switch (endpoint) {
        'account/getProfile' => profileReady(),
        'account/getBalance' => balanceReady(<Object?>[]),
        _ => ok(null),
      };
    });
    addTearDown(client.close);

    await pumpCard(tester, client);
    expect(find.text('138*******00'), findsOneWidget);
    expect(find.textContaining('余额'), findsNothing);
  });

  testWidgets('0 余额：显示「余额 ¥0.00」而不是回退账号', (tester) async {
    final client = await clientWith((endpoint, args) async {
      return switch (endpoint) {
        'account/getProfile' => profileReady(),
        'account/getBalance' => balanceReady([
          {'currency': 'CNY', 'balance': '0'},
        ]),
        _ => ok(null),
      };
    });
    addTearDown(client.close);

    await pumpCard(tester, client);
    expect(find.text('余额 ¥0.00'), findsOneWidget);
    expect(find.text('138*******00'), findsNothing);
  });
}
