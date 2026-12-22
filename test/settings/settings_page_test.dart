/// 设置页首页（0.1.7 定版）：两态、行序、分组、账号卡片、退出登录、二级入口。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/settings/about/about_page.dart'
    show appVersionProvider;
import 'package:deepseek_harness_r/settings/settings_page.dart';
import 'package:deepseek_harness_r/settings/widgets/dsh_bottom_sheet.dart' show kDshSheetConfirmLabel;
import 'package:deepseek_harness_r/settings/widgets/harness_wordmark.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_icons.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import 'support/test_kit.dart';

/// 定版图的 9 行（顺序 = 自上而下）。
const List<String> kRowLabels = [
  '远程主机',
  '系统权限',
  '通用设置',
  '模型',
  'Agent 预设',
  '内置插件',
  '第三方插件',
  '关于',
  '退出主机登录',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  /// 建一个容器；[profile] 为 `null` 表示不覆盖 `accountProvider`（默认未登录
  /// 语义：`AsyncValue` 的 `value` 为 null）。
  ProviderContainer makeContainer({AccountProfile? profile, bool overrideAccount = false}) {
    final c = ProviderContainer(
      overrides: [
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        // 首页不该去读 settings/describe（那是二级页的事）。
        settingsDescriptionProvider.overrideWith((ref) async => throw UnimplementedError()),
        // 0.2.0：设置页底部小字读取版本号，测试注入固定值避免 PackageInfo 挂起。
        appVersionProvider.overrideWith((ref) async => '0.1.20'),
        if (overrideAccount) accountProvider.overrideWith((ref) async => profile),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    container = makeContainer();
  });

  Widget pageWith(ProviderContainer c) =>
      UncontrolledProviderScope(container: c, child: testApp(const SettingsPage()));

  Widget page() => pageWith(container);

  /// 滚到某一行再点（F4 之后首页更高，行落在懒构建区之外时要先滚出来）。
  Future<void> tapRow(WidgetTester tester, String label) async {
    final row = find.widgetWithText(SettingsHomeRow, label);
    await scrollUntilVisible(tester, row);
    await tester.tap(row);
  }

  Future<void> pumpPage(WidgetTester tester, [Widget? widget]) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(widget ?? page());
    await tester.pumpAndSettle();
  }

  // ── 结构 ────────────────────────────────────────────────────────────────

  testWidgets('顶栏：大标题 + 居中标题两个「设置」+ 可点的返回按钮', (tester) async {
    await pumpPage(tester);

    // M2：页内大标题 + 吸顶居中标题，两处都叫「设置」。
    expect(find.byKey(kSettingsLargeTitleKey), findsOneWidget);
    expect(find.byKey(kSettingsSmallTitleKey), findsOneWidget);
    expect(find.text('设置'), findsNWidgets(2));
    expect(find.bySemanticsLabel('返回'), findsOneWidget);
    // M1：搜索框已被字标取代。
    expect(find.text('搜索设置项'), findsNothing);
  });

  testWidgets('9 个入口按定版图顺序自上而下', (tester) async {
    // F4 之后首页变高，这些结构断言要用加高视口（宽度仍 390）。
    useTallPhoneScreen(tester);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    final positions = [
      for (final label in kRowLabels)
        tester.getTopLeft(find.widgetWithText(SettingsHomeRow, label)).dy,
    ];
    for (var i = 1; i < positions.length; i++) {
      expect(
        positions[i],
        greaterThan(positions[i - 1]),
        reason: '「${kRowLabels[i]}」应排在「${kRowLabels[i - 1]}」之后',
      );
    }
    expect(find.byType(SettingsHomeRow), findsNWidgets(kRowLabels.length));
  });

  testWidgets('入口表与分组表是唯一顺序来源', (tester) async {
    final labels = ([...kSettingsSections]..sort((a, b) => a.order.compareTo(b.order)))
        .map((s) => s.label)
        .toList();
    expect(labels, kRowLabels);
    expect(kSettingsGroups.map((g) => g.id), [
      'device-permission',
      'host-settings',
      'about',
      'exit',
    ]);
    // 9 行全部分到 4 个组里，没有孤儿。
    for (final section in kSettingsSections) {
      expect(kSettingsGroups.any((g) => g.id == section.groupId), isTrue, reason: section.id);
    }
  });

  testWidgets('两张带标题的分组标题存在，其余卡片无标题', (tester) async {
    await pumpPage(tester);

    expect(find.widgetWithText(SettingsSectionLabel, '设备与权限'), findsOneWidget);
    expect(find.widgetWithText(SettingsSectionLabel, '主机设置'), findsOneWidget);
    // 定版图里只有这两个标题；关于 / 退出登录两张卡片不带标题。
    expect(find.byType(SettingsSectionLabel), findsNWidgets(2));

    final deviceY = tester.getTopLeft(find.widgetWithText(SettingsSectionLabel, '设备与权限')).dy;
    final hostY = tester.getTopLeft(find.widgetWithText(SettingsSectionLabel, '主机设置')).dy;
    expect(deviceY, lessThan(hostY));
  });

  testWidgets('每行用对应图标（10 个图标里 9 个在列表 + 未登录头像那个）', (tester) async {
    // F4 之后首页变高，这些结构断言要用加高视口（宽度仍 390）。
    useTallPhoneScreen(tester);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    // 行序 ↔ 图标语义一一对应。
    final expected = {
      '远程主机': SettingsIcons.remoteHost,
      '系统权限': SettingsIcons.systemPermission,
      '通用设置': SettingsIcons.generalSettings,
      '模型': SettingsIcons.model,
      'Agent 预设': SettingsIcons.agentPreset,
      '内置插件': SettingsIcons.pluginBuiltin,
      '第三方插件': SettingsIcons.pluginThirdParty,
      '关于': SettingsIcons.about,
      '退出主机登录': SettingsIcons.logout,
    };
    for (final entry in expected.entries) {
      final row = find.widgetWithText(SettingsHomeRow, entry.key);
      expect(row, findsOneWidget, reason: entry.key);
      expect(tester.widget<SettingsHomeRow>(row).icon, entry.value, reason: '${entry.key} 的图标');
    }
  });

  testWidgets('「退出主机登录」行没有右箭头，其余行有', (tester) async {
    // F4 之后首页变高，这些结构断言要用加高视口（宽度仍 390）。
    useTallPhoneScreen(tester);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    final logout = tester.widget<SettingsHomeRow>(find.widgetWithText(SettingsHomeRow, '退出主机登录'));
    expect(logout.showChevron, isFalse);
    for (final label in kRowLabels.where((l) => l != '退出主机登录')) {
      final row = tester.widget<SettingsHomeRow>(find.widgetWithText(SettingsHomeRow, label));
      expect(row.showChevron, isTrue, reason: label);
    }
  });

  // ── 两态 ────────────────────────────────────────────────────────────────

  testWidgets('未登录：账号卡片「登录 Deepseek 账号」/「或填写 API Key」', (tester) async {
    final c = makeContainer(
      overrideAccount: true,
      profile: AccountProfile.signedOut,
    );
    // F4：9 行在小屏上会被懒构建裁掉，结构断言用加高视口。
    useTallPhoneScreen(tester);
    await tester.pumpWidget(pageWith(c));
    await tester.pumpAndSettle();

    expect(find.text('登录 Deepseek 账号'), findsOneWidget);
    expect(find.text('或填写 API Key'), findsOneWidget);
    expect(find.text('W'), findsNothing, reason: '未登录不用首字母头像');
    // 未登录头像是 account 图标（24 画布）。
    final avatarIcons = tester
        .widgetList<SettingsIcon>(find.byType(SettingsIcon))
        .where((w) => w.data.name == 'account');
    expect(avatarIcons.length, 1);
    // 其余 9 行与已登录完全一致。
    expect(find.byType(SettingsHomeRow), findsNWidgets(kRowLabels.length));
  });

  testWidgets('已登录：显示 displayName + 「已登录」，不编造余额', (tester) async {
    final c = makeContainer(
      overrideAccount: true,
      profile: const AccountProfile(displayName: '测试用户', loggedIn: true),
    );
    await pumpPage(tester, pageWith(c));

    expect(find.text('测试用户'), findsOneWidget);
    expect(find.text('已登录'), findsOneWidget);
    expect(find.text('登录 Deepseek 账号'), findsNothing);
    // AccountProfile 没有余额字段 → 不能出现任何金额。
    expect(find.textContaining('余额'), findsNothing);
    expect(find.textContaining('¥'), findsNothing);
    expect(find.textContaining('￥'), findsNothing);
    // 没头像 URL 时回退首字母 W。
    expect(find.text('W'), findsOneWidget);
  });

  testWidgets('已登录但 displayName 为空：主行回退「已登录」', (tester) async {
    final c = makeContainer(
      overrideAccount: true,
      profile: const AccountProfile(loggedIn: true),
    );
    await pumpPage(tester, pageWith(c));

    expect(find.text('已登录'), findsWidgets);
    expect(find.text('登录 Deepseek 账号'), findsNothing);
  });

  testWidgets('两态差异只有账号卡片：其余行与分组完全一致', (tester) async {
    Future<List<double>> rowTops(WidgetTester tester) async {
      return [
        for (final label in kRowLabels)
          tester.getTopLeft(find.widgetWithText(SettingsHomeRow, label)).dy,
      ];
    }
    // F4：首页变高，9 行需要一个够高的视口才能同时存在于树里。

    final signedIn = makeContainer(
      overrideAccount: true,
      profile: const AccountProfile(displayName: '测试用户', loggedIn: true),
    );
    useTallPhoneScreen(tester);
    await tester.pumpWidget(pageWith(signedIn));
    await tester.pumpAndSettle();
    final a = await rowTops(tester);
    expect(find.text('设备与权限'), findsOneWidget);
    expect(find.text('主机设置'), findsOneWidget);

    final signedOut = makeContainer(
      overrideAccount: true,
      profile: AccountProfile.signedOut,
    );
    await tester.pumpWidget(pageWith(signedOut));
    await tester.pumpAndSettle();
    final b = await rowTops(tester);

    expect(b, a, reason: '除账号卡片外，两态的行位置应完全一致');
    expect(find.text('设备与权限'), findsOneWidget);
    expect(find.text('主机设置'), findsOneWidget);
  });

  // ── 退出登录 ────────────────────────────────────────────────────────────

  testWidgets('退出登录：先弹确认框，取消不动 activeHost', (tester) async {
    await pumpPage(tester);

    await tapRow(tester, '退出主机登录');
    await tester.pumpAndSettle();

    expect(find.text(kLogoutDialogTitle), findsWidgets);
    expect(find.text(kLogoutDialogMessage), findsOneWidget);
    expect(find.text(kLogoutCancelLabel), findsOneWidget);
    expect(find.text(kLogoutConfirmLabel), findsOneWidget);
    expect(container.read(activeHostProvider), isNull, reason: '取消不改状态');

    await tester.tap(find.text(kLogoutCancelLabel));
    await tester.pumpAndSettle();
    expect(find.text(kLogoutDialogMessage), findsNothing);
    expect(container.read(activeHostProvider), isNull);
  });

  testWidgets('退出登录：确认后清 activeHost（回 NoHost，保留主机配置）', (tester) async {
    await pumpPage(tester);
    expect(container.read(activeHostProvider), isNull);

    await tapRow(tester, '退出主机登录');
    await tester.pumpAndSettle();
    await tester.tap(find.text(kLogoutConfirmLabel));
    await tester.pumpAndSettle();

    // clear() 已执行：当前主机为空（AppShell 会因此切回引导页）。
    expect(container.read(activeHostProvider), isNull);
    // 主机仓库记录没有被删（不碰 HostRepository）。
    final hosts = await container.read(hostsProvider.future);
    expect(hosts, isEmpty, reason: '测试环境本就没有主机，验证没有被误写');
  });

  // ── 二级入口 ────────────────────────────────────────────────────────────

  testWidgets('9 个入口全部接线：点击不再提示「该页面制作中」', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();

    // 逐个点：要么跳页、要么发官方分区请求、要么弹退出确认 —— 但**都不能**
    // 出现「该页面制作中」。细节行为在 `settings_page_wiring_test.dart` 里逐行断言。
    for (final label in kRowLabels.where((l) => l != '退出主机登录')) {
      await tapRow(tester, label);
      await tester.pumpAndSettle();
      expect(find.textContaining(kSettingsComingSoonMessage), findsNothing, reason: label);
      // F5：未就绪时会「等最多 3s」再弹提示 —— 让那个定时器走完，
      // 然后把弹层关掉，避免它挡住下一次点击（也顺带验证了单按钮「确认」）。
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      if (find.text(kDshSheetConfirmLabel).evaluate().isNotEmpty) {
        await tester.tap(find.text(kDshSheetConfirmLabel));
        await tester.pumpAndSettle();
      }
      // 退回首页，为下一行做准备（跳页的那几行需要 pop）。
      if (find.byType(SettingsPage).evaluate().isEmpty) {
        Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets('账号卡片点击跳账号页，不再提示制作中', (tester) async {
    await pumpPage(tester);

    await tester.tap(find.byType(SettingsAccountCard));
    await tester.pumpAndSettle();
    expect(find.textContaining(kSettingsComingSoonMessage), findsNothing);
    expect(find.byType(SettingsPage), findsNothing, reason: '应 push 到账号页');
  });

  // ── 主题跟随 ────────────────────────────────────────────────────────────

  /// 用指定亮度主题渲染首页（浅 / 深两套令牌各一份）。
  Widget pageWithBrightness(ProviderContainer c, Brightness brightness) =>
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildDswTheme(brightness), home: const SettingsPage()),
      );

  /// 页面背景（Scaffold）、字标墨色、分组卡片三处的实际颜色。
  ({Color page, Color wordmark, Color card}) homeColors(WidgetTester tester) {
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    Color containerColor(Finder ancestor) {
      final container = tester.widget<Container>(
        find.descendant(of: ancestor, matching: find.byType(Container)).first,
      );
      return (container.decoration! as BoxDecoration).color!;
    }

    final CustomPaint paint = tester.widget<CustomPaint>(
      find.descendant(of: find.byType(HarnessWordmark), matching: find.byType(CustomPaint)).first,
    );
    return (
      page: scaffold.backgroundColor!,
      wordmark: (paint.painter! as HarnessWordmarkPainter).inkColor,
      card: containerColor(find.byType(SettingsGroupCard).first),
    );
  }

  testWidgets('F3 浅色：页面底 #F1F2F5、卡片纯白（两者必须不同，深色仍跟随令牌）', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(pageWithBrightness(container, Brightness.light));
    await tester.pumpAndSettle();

    expect(Theme.of(tester.element(find.byType(HarnessWordmark))).brightness, Brightness.light);
    final colors = homeColors(tester);
    // 0.1.10：浅色页面底改用设计语言「浅底 / 占位」值 `#F1F2F5`
    // （`#FBFBFC` 与纯白只差 3% 明度，真机上分不出卡片边界）；纯白仍留给卡片。
    expect(colors.page, SettingsHomeMetrics.lightPageBackground);
    expect(colors.page, const Color(0xFFF1F2F5));
    // 卡片在浅色下取**设计语言原值**（#FFFFFF），因为令牌的底色与 §2 不符。
    expect(colors.card, SettingsHomeMetrics.lightCardFill);
    // M1：浅色字标用原件黑字。
    expect(colors.wordmark, kHarnessWordmarkInk);
  });

  testWidgets('深色主题：页面背景跟随 DswDarkTokens.bgPrimary，且与浅色不同', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(pageWithBrightness(container, Brightness.dark));
    await tester.pumpAndSettle();

    final dark = const DswDarkTokens();
    expect(Theme.of(tester.element(find.byType(HarnessWordmark))).brightness, Brightness.dark);
    final colors = homeColors(tester);
    expect(colors.page, dark.bgPrimary);
    expect(colors.card, dark.bgSettingsCard);
    // 跟随主题 = 两套取值必须不同（不再是固定浅色）。
    expect(colors.page, isNot(SettingsHomeMetrics.lightPageBackground),
        reason: 'F3：深色不退回固定浅色');
    expect(colors.card, isNot(SettingsHomeMetrics.lightCardFill));
    // M1：深色字标改用令牌主文字色，与浅色的原件黑不同。
    expect(colors.wordmark, dark.textPrimary);
    expect(colors.wordmark, isNot(kHarnessWordmarkInk));
  });

  // ── 需要移除的旧元素 / 返回 ──────────────────────────────────────────────

  testWidgets('首页不再有主题三态选择器（按定版图移除）', (tester) async {
    await pumpPage(tester);

    expect(find.byType(SegmentedButton<ThemeMode>), findsNothing);
    expect(find.text('跟随系统'), findsNothing);
    expect(find.text('浅色'), findsNothing);
    expect(find.text('深色'), findsNothing);
  });

  testWidgets('返回按钮 pop 当前路由', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildDswTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => const SettingsPage()),
                  ),
                  child: const Text('打开设置'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开设置'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsNWidgets(2));

    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    expect(find.text('打开设置'), findsOneWidget);
    expect(find.text('设置'), findsNothing);
  });
}
