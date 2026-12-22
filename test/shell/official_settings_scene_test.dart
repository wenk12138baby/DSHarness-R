/// 壳层的「官方设置场景」状态机（视觉欺骗）。
///
/// 钉死三件事：
/// 1. **隐藏而非关闭**：系统返回 / 原生页头返回只 `visibility:hidden`，
///    **不**点官方关闭按钮（`close()` 会清 `activeId`，见 `shell-store.ts:21`）；
/// 2. **returnTo 正确**：从一级页进来 → 回一级页；从第三方插件页进来 → 回那一页；
/// 3. `close()` 只在「用户真的退出设置流程」（一级页再返回）时发生。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
// 屏蔽 material 里的 `ConnectionState`（与 shell 的连接状态同名）。
import 'package:material_ui/material_ui.dart' hide ConnectionState;
import 'package:webview_flutter/webview_flutter.dart';

import 'package:deepseek_harness_r/chat/chat_page.dart'
    show chatControllerProvider, chatWebUrlProvider, webViewReadyProvider;
import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/settings/plugins/third_party_plugins_page.dart';
import 'package:deepseek_harness_r/settings/settings_page.dart';
import 'package:deepseek_harness_r/shell/app_connection.dart';
import 'package:deepseek_harness_r/shell/app_shell.dart';
import 'package:deepseek_harness_r/shell/official_settings_host_page.dart'
    show OfficialSettingsHostHeader, OfficialSettingsHostPage;
import 'package:deepseek_harness_r/chat/dsh_webview.dart' show kSettingsChannelName;
import 'package:deepseek_harness_r/shell/official_settings_bridge.dart'
    show
        OfficialSettingsOpenRequest,
        OfficialSettingsReturnTo,
        kOfficialSettingsHeaderHeight,
        kOfficialSettingsNoTriggerMessage,
        kSettingsCloseJs,
        kSettingsFocusStyleId,
        officialSettingsExitRequestProvider,
        officialSettingsOpenRequestProvider,
        officialSettingsSceneProvider,
        settingsChannelHubProvider;
import 'package:deepseek_harness_r/sidebar/sidebar_providers.dart' show activeSessionProvider;
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

import '../chat/support/fake_webview_platform.dart';
import '../sidebar/sidebar_test_support.dart';

class _FixedConnectionNotifier extends ConnectionStateNotifier {
  _FixedConnectionNotifier(super.ref, ConnectionState initial) {
    state = initial;
  }
}

const double kWidth = 400;
const double kHeight = 800;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 装一个真 `ShellScaffold`，并把聊天区接上假 WebView platform。
  Future<({ProviderContainer container, FakePlatformWebViewController controller})> pumpShell(
    WidgetTester tester, {
    Object? Function(String js)? onJs,
  }) async {
    tester.view.physicalSize = const Size(kWidth, kHeight);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fakeController = installFakeWebViewPlatform();
    fakeController.onJs = onJs ?? ((String js) {
      if (js.contains('aria-haspopup="menu"')) return 'clicked label=menu';
      if (js.contains('[role="menuitem"]')) return 'clicked-setting texts=设置';
      return 1;
    });

    final client = await fakeClient(FakeSidebarHost());
    addTearDown(client.close);

    final HostProfile host = HostProfile.create(
      name: '测试主机',
      baseUri: Uri.parse('http://127.0.0.1:13900'),
      now: DateTime.fromMillisecondsSinceEpoch(1000),
    );

    final overrides = <Override>[
      connectionStateProvider.overrideWith(
        (ref) => _FixedConnectionNotifier(ref, Connected(host, client)),
      ),
      chatControllerProvider.overrideWithValue(
        WebViewController.fromPlatform(fakeController),
      ),
      chatWebUrlProvider.overrideWith((ref) async => Uri.parse('http://127.0.0.1:13900/')),
      activeSessionProvider.overrideWith((ref) => null),
      ...sidebarOverrides(client: client, workspaces: dataTree(const [])),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(theme: buildDswTheme(Brightness.light), home: const ShellScaffold()),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(ShellScaffold)));
    // 模拟 `onPageFinished`：官方设置区的就绪判定靠它。
    container.read(webViewReadyProvider.notifier).markReady();
    await tester.pumpAndSettle();
    return (container: container, controller: fakeController);
  }

  /// 发一个「打开某个官方分区」的请求（等价一级页点某行）。
  Future<void> requestSection(
    WidgetTester tester,
    ProviderContainer container, {
    String sectionId = 'general',
    String label = '通用设置',
    OfficialSettingsReturnTo returnTo = OfficialSettingsReturnTo.first,
  }) async {
    container.read(officialSettingsOpenRequestProvider.notifier).request(
      OfficialSettingsOpenRequest(
        sectionId: sectionId,
        sectionLabel: label,
        returnTo: returnTo,
      ),
    );
    await tester.pumpAndSettle();
    // `enter` 里有 `pollInterval` 的轮询，pump 几次让异步链落地。
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 350));
    }
    await tester.pumpAndSettle();
  }

  group('进入 / 退出官方设置场景', () {
    testWidgets('进入后：场景置位 + 原生页头出现 + 焦点样式写入', (tester) async {
      final h = await pumpShell(tester);
      await requestSection(tester, h.container);

      final scene = h.container.read(officialSettingsSceneProvider);
      expect(scene, isNotNull);
      expect(scene!.sectionId, 'general');
      // 页头标题 = 分区 label（视觉欺骗的那半层原生 UI）。
      // 0.1.11 方案 C：宿主页有自己的页头；`ChatPage` 里那条同规格页头仍存在
      // （盖在宿主页页头下面，看不见），所以按「宿主页内」定位。
      expect(
        find.descendant(of: find.byType(OfficialSettingsHostPage), matching: find.text('通用设置')),
        findsOneWidget,
      );
      // 藏顶部的 `<style>` 写进去了。
      expect(
        h.controller.jsCalls.any((String js) => js.contains(kSettingsFocusStyleId)),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('系统返回（PopScope 第②层）：只 hide，绝不 close', (tester) async {
      final h = await pumpShell(tester);
      await requestSection(tester, h.container);
      h.controller.jsCalls.clear();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.pumpAndSettle();

      final List<String> calls = h.controller.jsCalls;
      expect(
        calls.any((String js) => js.contains('visibility') && js.contains('hidden')),
        isTrue,
        reason: '应把面板藏起来',
      );
      // 「隐藏而非关闭」：`close()`（= kSettingsCloseJs 本身）不能跑，它会清 activeId。
      // 注意 F5 补充的 cleanup 脚本里也含 `button[class*="close"]`（那是清理残留浮层
      // 的兜底，不是退出设置流程），所以这里按**整条 close JS** 判定。
      expect(
        calls.any((String js) => js.contains(kSettingsCloseJs)),
        isFalse,
        reason: '「隐藏而非关闭」：close() 会清 activeId',
      );
      // F5 补充：hide 之后必须跑清理（Escape + 删残留浮层）。
      expect(
        calls.any((String js) => js.contains('KeyboardEvent')),
        isTrue,
        reason: 'F5 补充：离开场景时清 WebView 浮层',
      );
      expect(h.container.read(officialSettingsSceneProvider), isNull);
      // returnTo = first → 回到一级页。
      expect(find.byType(SettingsPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('原生页头返回：与系统返回同一出口（hide + 回一级页）', (tester) async {
      final h = await pumpShell(tester);
      await requestSection(tester, h.container);
      h.controller.jsCalls.clear();

      h.container.read(officialSettingsExitRequestProvider.notifier).requestExit();
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.pumpAndSettle();

      expect(
        h.controller.jsCalls.any((String js) => js.contains(kSettingsCloseJs)),
        isFalse,
        reason: '页头返回同样不能 close（close 会清 activeId）',
      );
      // F5 补充：同一条出口，清理照做。
      expect(
        h.controller.jsCalls.any((String js) => js.contains('KeyboardEvent')),
        isTrue,
      );
      expect(find.byType(SettingsPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('returnTo = thirdParty：返回时回第三方插件页，一级页垫在下面', (tester) async {
      final h = await pumpShell(tester);
      await requestSection(
        tester,
        h.container,
        sectionId: 'third-party:我的插件',
        label: '我的插件',
        returnTo: OfficialSettingsReturnTo.thirdParty,
      );
      expect(
        find.descendant(of: find.byType(OfficialSettingsHostPage), matching: find.text('我的插件')),
        findsOneWidget,
        reason: '页头是插件分区 label',
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.pumpAndSettle();

      expect(find.byType(ThirdPartyPluginsPage), findsOneWidget);
      // 一级页垫在它下面（返回时自然回去）。被上层路由盖住时是 offstage，
      // 所以这里要 `skipOffstage: false`。
      expect(find.byType(SettingsPage, skipOffstage: false), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Chrome 返回栈：三级返回顺序（场景 → 一级页 → 退出）', (tester) async {
      final h = await pumpShell(tester);
      await requestSection(tester, h.container);

      // 第①下：退出场景，回一级页。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);

      // 第②下：退出设置流程 → 这时才 close 官方面板。
      h.controller.jsCalls.clear();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsNothing);
      expect(
        h.controller.jsCalls.any((String js) => js.contains('button[class*="close"]')),
        isTrue,
        reason: '真正退出设置流程才 close（清 activeId）',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('原生页头高 56、盖在 WebView 顶部，标题居中、返回热区 44 宽', (tester) async {
      final h = await pumpShell(tester);
      await requestSection(tester, h.container, label: '模型', sectionId: 'models');

      // 0.1.11：宿主页页头（与 `chat_page.dart` 那条同规格，高 56、17/600）。
      final header = find.byType(OfficialSettingsHostHeader);
      expect(header, findsOneWidget);
      final Rect rect = tester.getRect(header);
      expect(rect.height, kOfficialSettingsHeaderHeight);
      expect(rect.width, kWidth);
      // 返回热区（Semantics「返回」）在页头最左。
      final Rect back = tester.getRect(
        find.descendant(of: header, matching: find.bySemanticsLabel('返回')),
      );
      expect(back.left, lessThan(24));
      // 标题是分区 label，居中。
      final Rect title = tester.getRect(
        find.descendant(of: header, matching: find.text('模型')),
      );
      expect(title.center.dx, closeTo(kWidth / 2, 1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('场景退出后原生页头撤掉（回一级页时不残留）', (tester) async {
      final h = await pumpShell(tester);
      await requestSection(tester, h.container);
      expect(find.byType(OfficialSettingsHostHeader), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 350));
      }
      await tester.pumpAndSettle();

      expect(find.byType(OfficialSettingsHostHeader), findsNothing);
      expect(find.byType(SettingsPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('JS channel 中继：页面 postMessage → settingsChannelHubProvider', (tester) async {
      final h = await pumpShell(tester);
      final hub = h.container.read(settingsChannelHubProvider);
      // 先挂监听再投递（broadcast 流不缓存），用同步列表收，避免 await 卡假时钟。
      final List<String> received = <String>[];
      final sub = hub.messages.listen(received.add);
      addTearDown(sub.cancel);

      // 模拟官方 web 的 `window.dshrSettingsChannel.postMessage(...)`。
      h.controller.fireJavaScriptChannel(
        kSettingsChannelName,
        '{"labels":["通用设置","我的插件"],"active":"通用设置"}',
      );
      await tester.pump();

      expect(received, hasLength(1));
      expect(received.single, contains('我的插件'));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('open 失败（页面里没有触发按钮）→ 不进场景，提示失败', (tester) async {
      final h = await pumpShell(tester, onJs: (String js) {
        // 打开脚本找不到按钮 / 面板探针查不到。
        if (js.contains('aria-haspopup="dialog"')) return 0;
        if (js.contains('[data-shortcut-modal="settings"]')) return 0;
        return 1;
      });
      await requestSection(tester, h.container);

      expect(h.container.read(officialSettingsSceneProvider), isNull);
      expect(find.textContaining(kOfficialSettingsNoTriggerMessage), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
