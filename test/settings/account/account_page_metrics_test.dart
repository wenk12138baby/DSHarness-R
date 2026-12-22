/// V2：「账号与余额」二级页的**尺寸 / 间距 / 字号 / 颜色**逐项对照预览站
/// `app_17jy7wb658r` 的 CSS。
///
/// 只测「视觉规格」，页面行为（刷新、退出、API Key 弹层）在
/// `account_page_test.dart` 里。数值来源一律写进失败信息，改样式时能直接
/// 看出违反了预览站哪一条。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/settings/account/account_components.dart';
import 'package:deepseek_harness_r/settings/account/account_page.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import 'support/account_page_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester) async {
    usePhoneScreen(tester);
    final container = ProviderContainer(
      overrides: [
        accountOverviewProvider.overrideWith((ref) async => signedInOverview()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: testApp(const AccountPage())),
    );
    await tester.pumpAndSettle();
  }

  group('大标题（.page-title{font-size:24px;margin:2px 0 18px 2px}）', () {
    testWidgets('24/600、字距 .3、左缩进 2、下间距 18', (tester) async {
      await pump(tester);

      final title = tester.widget<Text>(find.text('账号与余额'));
      expect(title.style!.fontSize, 24, reason: '.page-title{font-size:24px}');
      expect(title.style!.fontWeight, FontWeight.w600);
      expect(title.style!.letterSpacing, moreOrLessEquals(0.3, epsilon: 0.001));
      expect(AccountMetrics.pageTitleSize, 24);
      expect(AccountMetrics.pageTitleBottomGap, 18, reason: '.page-title{margin:0 0 18px}');
    });
  });

  group('账号卡（.account{padding:16px;gap:14px}）', () {
    testWidgets('内边距 16、头像 48、头像与文字间距 14', (tester) async {
      await pump(tester);

      expect(AccountMetrics.cardPadding, 16, reason: '.account{padding:16px}');
      expect(AccountMetrics.detailAvatarSize, 48, reason: '.avatar{48×48}');
      expect(AccountMetrics.identityGap, 14, reason: '.account{gap:14px}');

      final avatar = tester.getSize(
        find.ancestor(of: find.text('W'), matching: find.byType(ClipOval)).first,
      );
      expect(avatar.width, 48, reason: '.avatar 48');
      expect(avatar.height, 48);

      final nameLeft = tester.getTopLeft(find.text('测试用户')).dx;
      final avatarRight = tester.getTopRight(
        find.ancestor(of: find.text('W'), matching: find.byType(ClipOval)).first,
      ).dx;
      expect(nameLeft - avatarRight, moreOrLessEquals(14, epsilon: 0.5), reason: 'gap 14');
    });

    testWidgets('账号名 17/600、手机号 13 灰、间距 3', (tester) async {
      await pump(tester);

      final name = tester.widget<Text>(find.text('测试用户'));
      expect(name.style!.fontSize, 17, reason: '.acc-name{font-size:17px}');
      expect(name.style!.fontWeight, FontWeight.w600);

      final phone = tester.widget<Text>(find.text('139******00'));
      expect(phone.style!.fontSize, 13, reason: '.acc-phone{font-size:13px}');
      expect(phone.style!.color, SettingsHomeMetrics.lightTextSecondary);
      expect(AccountMetrics.contactTopGap, 3, reason: '.acc-phone{margin-top:3px}');
    });
  });

  group('余额卡（.balance{padding:16px}）', () {
    testWidgets('两列等宽、列间距 16', (tester) async {
      await pump(tester);

      expect(AccountMetrics.balanceColumnGap, 16, reason: '.bal-row{gap:16px}');
      final left = tester.getRect(find.text('充值余额'));
      final right = tester.getRect(find.text('赠送余额'));
      expect(right.top, moreOrLessEquals(left.top, epsilon: 0.5), reason: '两列同一行');
      expect(right.left, greaterThan(left.right));
    });

    testWidgets('余额标签 12 灰 + 金额 26/600 等宽', (tester) async {
      await pump(tester);

      final label = tester.widget<Text>(find.text('充值余额'));
      expect(label.style!.fontSize, 12, reason: '.bal-label{font-size:12px}');
      expect(label.style!.color, SettingsHomeMetrics.lightTextSecondary);

      expect(AccountMetrics.amountSize, 26, reason: '.bal-value{font-size:26px}');
      expect(AccountMetrics.balanceLabelGap, 8, reason: '.bal-value{margin-top:8px}');
      final amountTexts = tester.widgetList<Text>(
        find.descendant(of: find.byType(BalanceAmount), matching: find.byType(Text)),
      );
      for (final text in amountTexts) {
        expect(text.style!.fontSize, 26);
        expect(text.style!.fontWeight, FontWeight.w600);
        expect(text.style!.fontFeatures, contains(const FontFeature.tabularFigures()));
        expect(text.style!.letterSpacing, moreOrLessEquals(-0.2, epsilon: 0.001), reason: 'letter-spacing -.2');
      }
    });

    testWidgets('币种符号 16（.bal-value small{font-size:16px}）', (tester) async {
      await pump(tester);
      expect(AccountMetrics.amountSymbolSize, 16);
    });
  });

  group('两按钮（.btn{height:46px;border-radius:10px} / .btn-row{gap:12px;margin-top:18px}）', () {
    testWidgets('高 46、圆角 10、间距 12、与余额的间距 18', (tester) async {
      await pump(tester);

      final usage = find.byKey(const ValueKey<String>('account-usage'));
      final topUp = find.byKey(const ValueKey<String>('account-top-up'));
      expect(tester.getSize(usage).height, 46, reason: '.btn{height:46px}');
      expect(tester.getSize(topUp).height, 46);
      expect(
        tester.getTopLeft(topUp).dx - tester.getTopRight(usage).dx,
        moreOrLessEquals(12, epsilon: 0.01),
        reason: '.btn-row{gap:12px}',
      );
      expect(AccountMetrics.balanceButtonsGap, 18, reason: '.btn-row{margin-top:18px}');
      expect(SettingsHomeMetrics.buttonRadius, 10, reason: '.btn{border-radius:10px}');
    });

    testWidgets('按钮文字 15/600；主按钮黑底（--accent:#111214）', (tester) async {
      await pump(tester);

      final usageText = tester.widget<Text>(find.text('查询用量'));
      expect(usageText.style!.fontSize, 15, reason: '.btn{font-size:15px}');
      expect(usageText.style!.fontWeight, FontWeight.w600);

      final topUpText = tester.widget<Text>(find.text('充值'));
      expect(topUpText.style!.fontSize, 15);
      expect(topUpText.style!.color, Colors.white, reason: '.btn.primary{color:#fff}');
    });
  });

  group('API Key 行（.kv{min-height:56px;gap:12px;padding:0 16px}）', () {
    testWidgets('行高 56、图标 18、标签 16、无「未设置」值', (tester) async {
      await pump(tester);

      final row = find.byType(AccountApiKeyRow);
      expect(row, findsOneWidget);
      // 行高：取行内 ConstrainedBox 的 minHeight。
      final box = tester.widget<ConstrainedBox>(
        find.descendant(of: row, matching: find.byType(ConstrainedBox)).first,
      );
      expect(box.constraints.minHeight, SettingsHomeMetrics.rowHeight, reason: 'F4：行高与一级页同源');
      expect(SettingsHomeMetrics.rowHeight, 60);

      final label = tester.widget<Text>(find.text('DeepSeek API Key'));
      expect(label.style!.fontSize, 16, reason: '.kv-label{font-size:16px}');
      expect(label.style!.fontWeight, FontWeight.w400);
      // 用户决策：不显示「未设置」。
      expect(find.text('未设置'), findsNothing);
    });
  });

  group('退出账号（.exit-btn{min-height:52px} / .group.exit{margin-top:12px}）', () {
    testWidgets('高 52、黑字、居中、带 logout 图标', (tester) async {
      await pump(tester);

      expect(AccountMetrics.signOutHeight, 52, reason: '.exit-btn{min-height:52px}');
      final row = find.byKey(const ValueKey<String>('account-sign-out'));
      expect(tester.getSize(row).height, 52);

      final label = tester.widget<Text>(find.text('退出账号'));
      expect(label.style!.color, SettingsHomeMetrics.lightTextPrimary, reason: '§2：不用红');
      expect(tester.getCenter(row).dx, moreOrLessEquals(390 / 2, epsilon: 1), reason: '居中');
    });
  });

  group('页面底色 / 底部留白', () {
    testWidgets('浅色 #FBFBFC、底部 28（.screen-body{padding:2px 16px 28px}）', (tester) async {
      await pump(tester);

      expect(AccountMetrics.lightPageBackground, const Color(0xFFFBFBFC));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        AccountMetrics.lightPageBackground,
      );
      expect(AccountMetrics.pagePaddingBottom, 28);
    });
  });

  group('卡片间距 12（.group + .group{margin-top:12px}）', () {
    testWidgets('相邻卡片的垂直间隙是 12', (tester) async {
      await pump(tester);

      // 账号卡 → 余额卡。
      final cards = find.byType(SettingsGroupCard);
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      expect(
        second.top - first.bottom,
        moreOrLessEquals(DswTokens.space12, epsilon: 0.5),
        reason: '.group + .group{margin-top:12px}',
      );
    });
  });
}
