/// 「账号与余额」二级页：已登录 / 未登录两态渲染、API Key 弹层、退出确认。
///
/// 数据用 `accountOverviewProvider.overrideWith` 注入（页面只读这个 provider），
/// 所以这里测的是**页面形状与交互**，接口语义在
/// `account_overview_test.dart` 里单独测。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/settings/account/account_components.dart';
import 'package:deepseek_harness_r/settings/account/account_page.dart';
import 'package:deepseek_harness_r/settings/widgets/dsh_bottom_sheet.dart';

import 'support/account_page_kit.dart';

/// 已登录 / 未登录两态的统一入口（默认就是定版图的数字）。
AccountOverview overview({
  bool signedIn = true,
  AccountProfile? profile,
  String? recharge = '¥91.53',
  String? bonus = '¥0.62',
  AccountLinks? links,
}) => signedIn
    ? signedInOverview(profile: profile, recharge: recharge, bonus: bonus, links: links)
    : signedOutOverview(links: links);

Future<void> pumpPage(
  WidgetTester tester,
  AccountOverview data, {
  Future<AccountOverview> Function()? loader,
}) async {
  usePhoneScreen(tester);
  final container = ProviderContainer(
    overrides: [
      accountOverviewProvider.overrideWith((ref) => loader?.call() ?? Future.value(data)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: testApp(const AccountPage())),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('已登录态', () {
    testWidgets('渲染 用户名 / 掩码手机号 / 双余额 / 两个按钮 / API Key / 退出账号', (tester) async {
      await pumpPage(tester, overview());

      // 大标题 + 页头按钮。
      expect(find.text('账号与余额'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('account-back')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('account-refresh')), findsOneWidget);

      // 账号卡。
      expect(find.text('测试用户'), findsOneWidget);
      expect(find.text('139******00'), findsOneWidget);
      expect(find.text('更多账号信息'), findsOneWidget);

      // 双余额：两列等宽，金额 26/600。
      expect(find.text('充值余额'), findsOneWidget);
      expect(find.text('赠送余额'), findsOneWidget);
      expect(find.text('¥91.53', findRichText: true), findsOneWidget);
      expect(find.text('¥0.62', findRichText: true), findsOneWidget);
      final amounts = tester.widgetList<BalanceAmount>(find.byType(BalanceAmount)).toList();
      expect(amounts, hasLength(2));
      final sizes = tester
          .widgetList<Text>(find.descendant(of: find.byType(BalanceAmount), matching: find.byType(Text)))
          .map((t) => t.style?.fontSize)
          .toList();
      expect(sizes, everyElement(AccountMetrics.amountSize));

      // 两个按钮。
      expect(find.byKey(const ValueKey<String>('account-usage')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('account-top-up')), findsOneWidget);
      expect(find.text('查询用量'), findsOneWidget);
      expect(find.text('充值'), findsOneWidget);

      // API Key 行（**没有「未设置」**）。
      expect(find.text('DeepSeek API Key'), findsOneWidget);
      expect(find.text('未设置'), findsNothing);

      // 退出账号。
      expect(find.byKey(const ValueKey<String>('account-sign-out')), findsOneWidget);
      expect(find.text('退出账号'), findsOneWidget);
    });

    testWidgets('两个按钮等宽并排、间距 12、高 46', (tester) async {
      await pumpPage(tester, overview());
      final usage = tester.getRect(find.byKey(const ValueKey<String>('account-usage')));
      final topUp = tester.getRect(find.byKey(const ValueKey<String>('account-top-up')));
      expect(usage.height, 46);
      expect(topUp.height, 46);
      expect(usage.width, closeTo(topUp.width, 0.01), reason: '两按钮等宽');
      expect(topUp.left - usage.right, closeTo(12, 0.01), reason: '间距 12');
    });

    testWidgets('余额拿不到时显示 --（不编造 0.00）', (tester) async {
      await pumpPage(tester, overview(recharge: null, bonus: null));
      expect(find.text('--', findRichText: true), findsNWidgets(2));
      expect(find.text('¥0.00', findRichText: true), findsNothing);
    });

    testWidgets('0 余额是有效读数：显示 ¥0.00', (tester) async {
      await pumpPage(tester, overview(recharge: '¥0.00', bonus: '¥0.00'));
      expect(find.text('¥0.00', findRichText: true), findsNWidgets(2));
    });
  });

  group('未登录态', () {
    testWidgets('引导文案 + 登录入口；不显示余额数字', (tester) async {
      await pumpPage(tester, overview(signedIn: false));

      expect(find.text('登录 Deepseek 账号'), findsOneWidget);
      // 引导说明（只讲结果，不讲机制；设计语言 §10）。
      expect(find.textContaining('登录由主机端完成'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('account-open-login')), findsOneWidget);

      // 不出现余额数字 / 余额标签 / 退出账号。
      expect(find.text('充值余额'), findsNothing);
      expect(find.text('赠送余额'), findsNothing);
      expect(find.textContaining('¥'), findsNothing);
      expect(find.text('退出账号'), findsNothing);
      // API Key 行常显（设计语言 §8.2），未登录时也能点。
      expect(find.text('DeepSeek API Key'), findsOneWidget);
      expect(find.text('未设置'), findsNothing);
    });
  });

  group('API Key 行', () {
    testWidgets('点击弹底部弹层「请到 模型 设置内添加」，且没有「未设置」', (tester) async {
      await pumpPage(tester, overview());
      expect(find.text('未设置'), findsNothing);

      await tester.tap(find.text('DeepSeek API Key'));
      await tester.pumpAndSettle();

      expect(find.byType(DshBottomSheetPanel), findsOneWidget);
      expect(find.text(kAccountApiKeySheetMessage), findsOneWidget);
      expect(find.text('请到 模型 设置内添加'), findsOneWidget);
    });
  });

  group('退出账号', () {
    testWidgets('点击弹二次确认（黑字，不用红）', (tester) async {
      await pumpPage(tester, overview());

      await tester.tap(find.byKey(const ValueKey<String>('account-sign-out')));
      await tester.pumpAndSettle();

      expect(find.byType(DshBottomSheetPanel), findsOneWidget);
      // 页面底部那行也叫「退出账号」，所以弹层里是第二个（弹层标题 16/600）。
      expect(find.text(kAccountSignOutTitle), findsNWidgets(2));
      expect(find.descendant(of: find.byType(DshBottomSheetPanel), matching: find.text(kAccountSignOutTitle)), findsOneWidget);
      expect(find.text(kAccountSignOutCancel), findsOneWidget);
      expect(find.text(kAccountSignOutConfirm), findsOneWidget);

      // 弹层里的按钮文字是主文字色（不是红）。
      final confirm = tester.widget<Text>(find.text(kAccountSignOutConfirm).last);
      expect(confirm.style?.color, isNot(Colors.red));
    });

    testWidgets('取消：不调用退出，页面不变', (tester) async {
      await pumpPage(tester, overview());
      await tester.tap(find.byKey(const ValueKey<String>('account-sign-out')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('dsh-sheet-action-$kAccountSignOutCancel')));
      await tester.pumpAndSettle();

      expect(find.byType(DshBottomSheetPanel), findsNothing);
      expect(find.text('测试用户'), findsOneWidget);
    });
  });

  group('页头', () {
    testWidgets('右上刷新会重新取一次读数', (tester) async {
      var loads = 0;
      await pumpPage(
        tester,
        overview(),
        loader: () async {
          loads++;
          return overview(recharge: loads == 1 ? '¥91.53' : '¥12.00');
        },
      );
      expect(find.text('¥91.53', findRichText: true), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('account-refresh')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();


      expect(loads, 2, reason: '刷新必须重新请求');
      expect(find.text('¥12.00', findRichText: true), findsOneWidget);
    });
  });
}
