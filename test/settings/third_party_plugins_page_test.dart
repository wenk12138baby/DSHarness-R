/// 「第三方插件」二级页：首行固定、获取流程、点击跳转、缓存随主机失效。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:deepseek_harness_r/chat/chat_page.dart' show chatControllerProvider;
import 'package:deepseek_harness_r/settings/plugins/third_party_plugins_page.dart';
import 'package:deepseek_harness_r/settings/host/host_style.dart';
import 'package:deepseek_harness_r/settings/host/hosts_page.dart' show HostPageHeader;
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_ui.dart';
import 'package:deepseek_harness_r/shell/official_settings_bridge.dart'
    show
        OfficialSectionEntry,
        OfficialSettingsBridge,
        OfficialSettingsException,
        OfficialSettingsOpenRequest,
        OfficialSettingsReturnTo,
        SettingsChannelHub,
        officialSettingsOpenRequestProvider;
import 'package:deepseek_harness_r/shell/official_settings_providers.dart'
    show officialSettingsBridgeProvider;
import 'package:deepseek_harness_r/theme/dsw_theme.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import '../chat/support/fake_webview_platform.dart';

/// 假的桥：**不碰 WebView**，`fetchSections` 直接回放预设结果。
///
/// 继承真桥（而不是抽接口）是因为被测代码只认
/// `OfficialSettingsBridge?` 这一个类型；测试要钉的是**页面行为**，
/// 桥自己的 DOM 细节在 `test/shell/official_settings_bridge_test.dart` 里测。
class FakeBridge extends OfficialSettingsBridge {
  FakeBridge()
    : super(
        controller: WebViewController.fromPlatform(FakePlatformWebViewController()),
        hub: SettingsChannelHub(),
      );

  /// 每次 `fetchSections` 的应答。
  Future<List<OfficialSectionEntry>> Function()? onFetch;

  int fetchCalls = 0;

  @override
  Future<List<OfficialSectionEntry>> fetchSections() {
    fetchCalls += 1;
    return onFetch!();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FakeBridge fakeBridge() => FakeBridge();

  ProviderContainer makeContainer(OfficialSettingsBridge? bridge) {
    final container = ProviderContainer(
      overrides: <Override>[officialSettingsBridgeProvider.overrideWithValue(bridge)],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> pumpPage(WidgetTester tester, ProviderContainer container) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildDswTheme(Brightness.light),
          home: const ThirdPartyPluginsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('首行固定是「获取最新插件列表」，初始没有插件行', (tester) async {
    final FakeBridge bridge = fakeBridge()..onFetch = () async => const [];
    await pumpPage(tester, makeContainer(bridge));

    expect(find.text(kFetchPluginsLabel), findsOneWidget);
    expect(find.text(kThirdPartyPageTitle), findsWidgets);
    expect(find.byType(SettingsNavRow), findsNothing);
  });

  testWidgets('点首行 → 走 fetchSections，生成插件行', (tester) async {
    final FakeBridge bridge = fakeBridge()
      ..onFetch = () async => const [
        OfficialSectionEntry(id: 'third-party:我的插件', label: '我的插件', order: 0),
        OfficialSectionEntry(id: 'third-party:统计面板', label: '统计面板', order: 1),
      ];
    await pumpPage(tester, makeContainer(bridge));

    await tester.tap(find.text(kFetchPluginsLabel));
    await tester.pumpAndSettle();

    expect(bridge.fetchCalls, 1);
    expect(find.text('我的插件'), findsOneWidget);
    expect(find.text('统计面板'), findsOneWidget);
    // F8：插件项不再是 SettingsNavRow，而是与一级页同款的设置行。
    expect(find.text('插件设置'), findsNothing, reason: 'F8：副行文案取消，只留插件名 + 箭头');
    expect(find.text('我的插件'), findsOneWidget);
    expect(find.text('统计面板'), findsOneWidget);
  });

  testWidgets('获取过程中首行显示转圈', (tester) async {
    final FakeBridge bridge = fakeBridge();
    final completer = Completer<List<OfficialSectionEntry>>();
    bridge.onFetch = () => completer.future;
    await pumpPage(tester, makeContainer(bridge));

    await tester.tap(find.text(kFetchPluginsLabel));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete(const []);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('取到的全是官方分区（桥已过滤）→ 空列表 → 空态文案', (tester) async {
    final FakeBridge bridge = fakeBridge()..onFetch = () async => const [];
    await pumpPage(tester, makeContainer(bridge));

    await tester.tap(find.text(kFetchPluginsLabel));
    await tester.pumpAndSettle();

    expect(find.text(kThirdPartyEmptyMessage), findsOneWidget);
    expect(find.byType(SettingsNavRow), findsNothing);
  });

  testWidgets('取失败 → 显示可读提示（不是裸异常）', (tester) async {
    final FakeBridge bridge = fakeBridge()
      ..onFetch = () async => throw const OfficialSettingsException('未能读取官方设置分区清单，请稍后重试');
    await pumpPage(tester, makeContainer(bridge));

    await tester.tap(find.text(kFetchPluginsLabel));
    await tester.pumpAndSettle();

    expect(find.text('未能读取官方设置分区清单，请稍后重试'), findsOneWidget);
  });

  testWidgets('没有桥（未连接）→ 提示「聊天页还没准备好」', (tester) async {
    await pumpPage(tester, makeContainer(null));

    await tester.tap(find.text(kFetchPluginsLabel));
    await tester.pumpAndSettle();

    expect(find.textContaining('聊天页还没准备好'), findsOneWidget);
  });

  testWidgets('点某个插件 → 发官方分区请求，returnTo = thirdParty', (tester) async {
    final FakeBridge bridge = fakeBridge()
      ..onFetch = () async => const [
        OfficialSectionEntry(id: 'third-party:我的插件', label: '我的插件', order: 0),
      ];
    final container = makeContainer(bridge);
    await pumpPage(tester, container);

    await tester.tap(find.text(kFetchPluginsLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我的插件'));
    await tester.pumpAndSettle();

    final OfficialSettingsOpenRequest? request =
        container.read(officialSettingsOpenRequestProvider);
    expect(request, isNotNull);
    expect(request!.sectionId, 'third-party:我的插件');
    expect(request.sectionLabel, '我的插件');
    expect(request.returnTo, OfficialSettingsReturnTo.thirdParty, reason: '返回时要回本页');
  });

  testWidgets('换主机（controller 变）→ 已取到的清单作废，回到空态', (tester) async {
    final FakeBridge bridge = fakeBridge()
      ..onFetch = () async => const [
        OfficialSectionEntry(id: 'third-party:我的插件', label: '我的插件', order: 0),
      ];
    final container = ProviderContainer(
      overrides: <Override>[
        // 真实的 sections provider 会 watch 这个 controller：换实例 = 换主机。
        chatControllerProvider.overrideWithValue(
          WebViewController.fromPlatform(FakePlatformWebViewController()),
        ),
        officialSettingsBridgeProvider.overrideWithValue(bridge),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    await tester.tap(find.text(kFetchPluginsLabel));
    await tester.pumpAndSettle();
    expect(find.text('我的插件'), findsOneWidget);

    // 模拟「切主机 / 重连」：sections provider 重新构建（与 controller 变同一效果）。
    container.invalidate(thirdPartySectionsProvider);
    await tester.pumpAndSettle();

    expect(find.text('我的插件'), findsNothing, reason: '缓存必须随主机失效');
  });

  // ── F8（0.1.9 真机反馈）：按远程主机页重排 ───────────────────────────────

  group('F8：标题在页头下方 + 「插件列表」分区在获取卡之后', () {
    testWidgets('大标题 / 副标题都在页头**下方**，不在页头里', (tester) async {
      final FakeBridge bridge = fakeBridge()..onFetch = () async => const [];
      await pumpPage(tester, makeContainer(bridge));

      final largeTitle = find.byKey(kThirdPartyLargeTitleKey);
      expect(largeTitle, findsOneWidget);
      expect(find.text(kThirdPartyPageSubtitle), findsOneWidget);

      // 页头是 60 高、只有返回键；大标题必须排在它下面（y 更大）。
      final double headerBottom = tester.getBottomLeft(find.byType(HostPageHeader)).dy;
      expect(
        tester.getTopLeft(largeTitle).dy,
        greaterThanOrEqualTo(headerBottom),
        reason: 'F8：标题移到页头下方，不再塞在页头里',
      );
      // 大标题 24/600 左对齐（与远程主机页 `.page-title` 同规格）。
      final Text title = tester.widget<Text>(largeTitle);
      expect(title.style!.fontSize, HostPageMetrics.titleSize);
      expect(title.style!.fontWeight, FontWeight.w600);

      final Text subtitle = tester.widget<Text>(find.text(kThirdPartyPageSubtitle));
      expect(subtitle.style!.fontSize, HostPageMetrics.subtitleSize, reason: '副标题 12 灰');
      expect(subtitle.style!.color, SettingsHomeMetrics.lightTextSecondary);
    });

    testWidgets('「插件列表」分区标题在获取卡**下方**（不是上方）', (tester) async {
      final FakeBridge bridge = fakeBridge()
        ..onFetch = () async => const [
          OfficialSectionEntry(id: 'third-party:我的插件', label: '我的插件', order: 0),
        ];
      await pumpPage(tester, makeContainer(bridge));

      await tester.tap(find.text(kFetchPluginsLabel));
      await tester.pumpAndSettle();

      final sectionTitle = find.byKey(kThirdPartySectionTitleKey);
      expect(sectionTitle, findsOneWidget);
      expect(tester.widget<Text>(sectionTitle).data, kThirdPartySectionTitle);
      // 13/400 次要色（段标题样式）。
      final Text style = tester.widget<Text>(sectionTitle);
      expect(style.style!.fontSize, DswTokens.fontSizeXs);
      expect(style.style!.fontWeight, FontWeight.w400);
      expect(style.style!.color, SettingsHomeMetrics.lightTextSecondary);

      // 位置：在「获取」那行下面，在插件行上面。
      final double fetchY = tester.getBottomLeft(find.text(kFetchPluginsLabel)).dy;
      final double sectionY = tester.getTopLeft(sectionTitle).dy;
      final double pluginY = tester.getTopLeft(find.text('我的插件')).dy;
      expect(sectionY, greaterThan(fetchY), reason: 'F8：分区标题在获取卡下方');
      expect(pluginY, greaterThan(sectionY), reason: '插件行在分区标题下方');
    });

    testWidgets('获取卡与插件卡是两张不同的卡，且卡内无分隔线（F6）', (tester) async {
      final FakeBridge bridge = fakeBridge()
        ..onFetch = () async => const [
          OfficialSectionEntry(id: 'third-party:我的插件', label: '我的插件', order: 0),
          OfficialSectionEntry(id: 'third-party:统计面板', label: '统计面板', order: 1),
        ];
      await pumpPage(tester, makeContainer(bridge));

      await tester.tap(find.text(kFetchPluginsLabel));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsGroupCard), findsNWidgets(2), reason: '获取卡 + 插件卡');
      // F6：两行插件之间没有分隔线。
      final pluginCard = find.ancestor(
        of: find.text('我的插件'),
        matching: find.byType(SettingsGroupCard),
      ).first;
      expect(
        find.descendant(of: pluginCard, matching: find.byType(SettingsHomeDivider)),
        findsNothing,
        reason: 'F6：一卡无分隔线',
      );
    });

    testWidgets('空态①：没获取过 → 只有获取卡，不出现「插件列表」分区', (tester) async {
      final FakeBridge bridge = fakeBridge()..onFetch = () async => const [];
      await pumpPage(tester, makeContainer(bridge));

      expect(find.text(kFetchPluginsLabel), findsOneWidget);
      expect(find.byKey(kThirdPartySectionTitleKey), findsNothing);
      expect(find.text(kThirdPartySectionTitle), findsNothing);
      expect(find.text(kThirdPartyEmptyMessage), findsNothing);
      expect(find.byType(SettingsGroupCard), findsOneWidget);
    });

    testWidgets('空态②：获取了但为空 → 显示「插件列表」分区 + 空态文案', (tester) async {
      final FakeBridge bridge = fakeBridge()..onFetch = () async => const [];
      await pumpPage(tester, makeContainer(bridge));

      await tester.tap(find.text(kFetchPluginsLabel));
      await tester.pumpAndSettle();

      expect(find.byKey(kThirdPartySectionTitleKey), findsOneWidget);
      expect(find.text(kThirdPartySectionTitle), findsOneWidget);
      expect(find.text(kThirdPartyEmptyMessage), findsOneWidget);
    });
  });
}
