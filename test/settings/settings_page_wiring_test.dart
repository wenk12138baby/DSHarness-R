/// 一级页 10 行接线（0.1.9）：每一行点了**必须有事发生**。
///
/// 用户真机反馈（0.1.8）是「设置页所有选项二级页打不开都提示制作中」，根因就是
/// 一级页 `onTap` 除退出登录外全是占位提示。这组测试按行逐条钉死行为：
///
/// | 行 | 断言 |
/// |---|---|
/// | 账号卡 | push `AccountPage` |
/// | 远程主机 | push `HostsPage` |
/// | 系统权限 | push `PermissionsPage`（占位页，含一句灰字） |
/// | 通用/模型/Agent 预设/内置插件 | 发 `OfficialSettingsOpenRequest`（视觉欺骗） |
/// | 第三方插件 | push `ThirdPartyPluginsPage` |
/// | 关于 | push `AboutPage` |
/// | 退出主机登录 | 底部弹层（不动） |
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/chat/chat_page.dart' show chatControllerProvider, webViewReadyProvider;
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/settings/about/about_page.dart';
import 'package:deepseek_harness_r/settings/account/account_page.dart';
import 'package:deepseek_harness_r/settings/host/hosts_page.dart';
import 'package:deepseek_harness_r/settings/permissions/permissions_page.dart';
import 'package:deepseek_harness_r/settings/plugins/third_party_plugins_page.dart';
import 'package:deepseek_harness_r/settings/settings_page.dart';
import 'package:deepseek_harness_r/settings/widgets/dsh_bottom_sheet.dart' show DshBottomSheetPanel;
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/shell/official_settings_bridge.dart'
    show
        OfficialSettingsOpenRequest,
        OfficialSettingsReturnTo,
        kOfficialSettingsNotReadySheetMessage,
        kOfficialSettingsNotReadyTitle,
        officialSettingsOpenRequestProvider;
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

import '../chat/support/fake_webview_platform.dart';
import '../settings/support/test_kit.dart';

/// 一级页的 9 个行文案（账号卡另算，它没有行文案）。
const List<String> kRowLabels = <String>[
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

/// 走「视觉欺骗」的 4 行（rowId → 官方分区 id）。
const Map<String, String> kOfficialRows = <String, String>{
  '通用设置': 'general',
  '模型': 'models',
  'Agent 预设': 'agent-presets',
  '内置插件': 'plugins',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 造一个容器；[webReady] 为 true 时注入一个假 controller 并把页面标记为就绪。
  ProviderContainer makeContainer({
    AccountProfile? profile,
    bool overrideAccount = false,
    bool webReady = true,
    FakePlatformWebViewController? controller,
  }) {
    final container = ProviderContainer(
      overrides: <Override>[
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        appVersionProvider.overrideWith((ref) async => '0.1.20'),
        // 一级页不该去读 settings/describe（那是二级页的事）。
        settingsDescriptionProvider.overrideWith((ref) async => throw UnimplementedError()),
        if (overrideAccount) accountProvider.overrideWith((ref) async => profile),
        if (webReady)
          chatControllerProvider.overrideWithValue(
            WebViewController.fromPlatform(controller ?? FakePlatformWebViewController()),
          ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pumpPage(WidgetTester tester, ProviderContainer container) async {
    // F4：首页变高，整表结构断言需要加高视口（宽度仍 390）。
    useTallPhoneScreen(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildDswTheme(Brightness.light), home: const SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 滚到某一行再点（首页比首屏高，懒构建区之外的行要先滚出来）。
  Future<void> tapRow(WidgetTester tester, String label) async {
    final row = find.widgetWithText(SettingsHomeRow, label);
    await scrollUntilVisible(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  /// 「页面跳过去了」的判定：当前路由栈里已经不再只有一级页。
  void expectPushed(WidgetTester tester, Type pageType) {
    expect(find.byType(pageType), findsOneWidget, reason: '应该 push 到 $pageType');
  }

  // ── 原生二级页 ──────────────────────────────────────────────────────────

  group('原生二级页 push', () {
    testWidgets('远程主机 → HostsPage', (tester) async {
      final container = makeContainer();
      await pumpPage(tester, container);

      await tapRow(tester, '远程主机');

      expectPushed(tester, HostsPage);
      expect(find.byType(SettingsPage), findsNothing);
    });

    testWidgets('系统权限 → PermissionsPage（占位页，不再是「制作中」提示）', (tester) async {
      final container = makeContainer();
      await pumpPage(tester, container);

      await tapRow(tester, '系统权限');

      expectPushed(tester, PermissionsPage);
      expect(find.text(kPermissionsPageTitle), findsWidgets);
      expect(find.text(kPermRowNotification), findsOneWidget);
      expect(find.textContaining(kSettingsComingSoonMessage), findsNothing);
    });

    testWidgets('关于 → AboutPage', (tester) async {
      final container = makeContainer();
      await pumpPage(tester, container);

      await tapRow(tester, '关于');

      expectPushed(tester, AboutPage);
    });

    testWidgets('第三方插件 → ThirdPartyPluginsPage', (tester) async {
      final container = makeContainer();
      await pumpPage(tester, container);

      await tapRow(tester, '第三方插件');

      expectPushed(tester, ThirdPartyPluginsPage);
    });

    testWidgets('账号卡片 → AccountPage', (tester) async {
      final container = makeContainer(overrideAccount: true, profile: null);
      await pumpPage(tester, container);

      await tester.tap(find.byType(SettingsAccountCard));
      await tester.pumpAndSettle();

      expectPushed(tester, AccountPage);
    });
  });

  // ── 视觉欺骗：4 行官方分区 ──────────────────────────────────────────────

  group('视觉欺骗：4 行发「打开官方分区」请求', () {
    for (final String label in kOfficialRows.keys) {
      testWidgets('「$label」→ 请求 ${kOfficialRows[label]}，不 push 任何页面', (tester) async {
        final controller = installFakeWebViewPlatform();
        addTearDown(() => controller.jsCalls.clear());
        final container = makeContainer(controller: controller);
        await pumpPage(tester, container);
        // 模拟 `DshChatWebView.onPageFinished`：页面就绪后按钮才可用。
        container.read(webViewReadyProvider.notifier).markReady();
        await tester.pumpAndSettle();

        await tapRow(tester, label);

        final OfficialSettingsOpenRequest? request =
            container.read(officialSettingsOpenRequestProvider);
        expect(request, isNotNull, reason: '应发出打开官方分区的请求');
        expect(request!.sectionId, kOfficialRows[label]);
        expect(request.sectionLabel, label, reason: '点 navCell 用官方 label');
        expect(request.returnTo, OfficialSettingsReturnTo.first);
        // 一级页还在（等壳层收请求后再弹）。
        expect(find.byType(SettingsPage), findsOneWidget);
        expect(find.textContaining(kSettingsComingSoonMessage), findsNothing);
      });
    }

    testWidgets('页面未就绪（没有 controller）→ 等 3s 后弹层提示，不发请求', (tester) async {
      final container = makeContainer(webReady: false);
      await pumpPage(tester, container);

      await tapRow(tester, '通用设置');
      // F5：未就绪不再「立刻否」，而是最多等 3s；等超时后弹单按钮弹层。
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(find.byType(DshBottomSheetPanel), findsOneWidget, reason: 'F5：提示走底部弹层');
      expect(find.text(kOfficialSettingsNotReadyTitle), findsOneWidget);
      expect(find.text(kOfficialSettingsNotReadySheetMessage), findsOneWidget);
      expect(container.read(officialSettingsOpenRequestProvider), isNull);
      expect(find.byType(SettingsPage), findsOneWidget);
    });

    testWidgets('controller 有但页面还没 onPageFinished → 同样按未就绪处理', (tester) async {
      final container = makeContainer();
      // 显式把就绪标记压回 false（模拟「刚换主机，页面还在转」）。
      container.read(webViewReadyProvider.notifier).markNotReady();
      await pumpPage(tester, container);

      await tapRow(tester, '模型');
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(find.text(kOfficialSettingsNotReadySheetMessage), findsOneWidget);
      expect(container.read(officialSettingsOpenRequestProvider), isNull);
    });

    testWidgets('就绪后再点 → 正常发请求（就绪判定可恢复）', (tester) async {
      final container = makeContainer();
      container.read(webViewReadyProvider.notifier).markNotReady();
      await pumpPage(tester, container);
      container.read(webViewReadyProvider.notifier).markReady();
      await tester.pumpAndSettle();

      await tapRow(tester, 'Agent 预设');

      expect(container.read(officialSettingsOpenRequestProvider)?.sectionId, 'agent-presets');
    });
  });

  // ── 退出登录（不动，回归保护）────────────────────────────────────────────

  testWidgets('退出主机登录仍走底部弹层（未被接线改坏）', (tester) async {
    final container = makeContainer();
    await pumpPage(tester, container);

    await tapRow(tester, '退出主机登录');

    expect(find.text(kLogoutDialogTitle), findsWidgets);
    expect(container.read(activeHostProvider), isNull);
    // 弹层出现 = 没跳页。
    expect(find.byType(SettingsPage), findsOneWidget);
  });

  // ── 表结构没被改动（样式 / 顺序归另一个子智能体）─────────────────────────

  testWidgets('10 行仍在，顺序与分组表未被接线改动', (tester) async {
    final container = makeContainer();
    await pumpPage(tester, container);

    expect(find.byType(SettingsHomeRow), findsNWidgets(kRowLabels.length));
    final labels = ([...kSettingsSections]..sort((a, b) => a.order.compareTo(b.order)))
        .map((s) => s.label)
        .toList();
    expect(labels, kRowLabels);
    expect(kSettingsGroups.map((g) => g.id), <String>[
      'device-permission',
      'host-settings',
      'about',
      'exit',
    ]);
  });

  test('行 id → 官方分区 id 的映射覆盖 4 行（builtin-plugins → plugins）', () {
    expect(kOfficialSectionIdByRowId, <String, String>{
      'general': 'general',
      'models': 'models',
      'agent-presets': 'agent-presets',
      'builtin-plugins': 'plugins',
    });
  });
}
