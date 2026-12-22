/// 方案 C：`OfficialSettingsHostPage`（官方面板原生宿主二级页）。
///
/// 钉死四件事：
/// 1. **三态渲染**：loading 不透明（`ColoredBox` 色 = `bgLayer2`，浅 `#FFFFFF` /
///    深 `#2C2C2E`）、ready 透明（露出下层 WebView 面板）、failed 页内提示 +
///    重试（不弹层）；
/// 2. **流程**：先进二级页 → 下层设置路由被摘光（只留 Shell + 自己）→ 等几帧 →
///    `enter` → phase；失败 / 超时都进 failed；重试会再次 `enter`；
/// 3. **返回**：隐藏（`hide`）而**不**关闭（`close`）+ 清场 + pop 自己 + 壳层按
///    `returnTo` 重推一级页 / 第三方插件页；
/// 4. 换主机（controller 换掉）→ 退场且不重推设置页。
library;

import 'dart:async';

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
import 'package:deepseek_harness_r/shell/official_settings_bridge.dart'
    show
        OfficialSettingsBridge,
        OfficialSettingsEnterResult,
        OfficialSettingsOpenFailure,
        OfficialSettingsOpenRequest,
        OfficialSettingsReturnTo,
        kOfficialSettingsPanelNotMountedMessage,
        kSettingsCloseJs,
        officialSettingsOpenRequestProvider,
        officialSettingsSceneProvider;
import 'package:deepseek_harness_r/shell/official_settings_bridge.dart'
    show SettingsChannelHub;
import 'package:deepseek_harness_r/shell/official_settings_host_page.dart'
    show
        OfficialSettingsHostPage,
        kOfficialSettingsHostEnterTimeout,
        kOfficialSettingsHostFailedKey,
        kOfficialSettingsHostFailedTitle,
        kOfficialSettingsHostLoadingKey,
        kOfficialSettingsHostReadyKey,
        kOfficialSettingsHostRetryKey,
        kOfficialSettingsHostRetryLabel,
        officialSettingsHostRoute;
import 'package:deepseek_harness_r/shell/official_settings_providers.dart'
    show officialSettingsBridgeProvider;
import 'package:deepseek_harness_r/sidebar/sidebar_providers.dart' show activeSessionProvider;
import 'package:deepseek_harness_r/theme/dsw_theme.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import '../chat/support/fake_webview_platform.dart';
import '../sidebar/sidebar_test_support.dart';

const double kWidth = 400;
const double kHeight = 800;

/// 浅色页面底色（设置一级页那层 `#F1F2F5`）—— 加载层**绝不能**是它。
const Color kSettingsPageGray = Color(0xFFF1F2F5);

/// 可控的假桥：只替换 `enter` / `hide` / `cleanupOverlays` / `close` 的行为，
/// DOM 细节一律不碰（本文件测的是宿主页状态机，不是桥的脚本）。
class _FakeBridge extends OfficialSettingsBridge {
  _FakeBridge({required super.controller, required super.hub});

  /// `enter` 被调用的 label 序列（重试会追加）。
  final List<String> enterLabels = <String>[];

  /// 每次 `enter` 的返回；用完最后一个就一直用最后一个。
  final List<OfficialSettingsEnterResult? Function()> results =
      <OfficialSettingsEnterResult? Function()>[];

  int hideCalls = 0;
  int cleanupCalls = 0;
  int closeCalls = 0;

  /// 为 true 时 `enter` 永不返回（测总超时兜底）。
  bool hangForever = false;

  @override
  Future<OfficialSettingsEnterResult> enter({required String label, bool reveal = true}) {
    enterLabels.add(label);
    if (hangForever) return Completer<OfficialSettingsEnterResult>().future;
    if (results.isEmpty) {
      return Future<OfficialSettingsEnterResult>.value(const OfficialSettingsEnterResult.success());
    }
    final int index = (enterLabels.length - 1).clamp(0, results.length - 1);
    final OfficialSettingsEnterResult? result = results[index]();
    if (result == null) return Completer<OfficialSettingsEnterResult>().future;
    return Future<OfficialSettingsEnterResult>.value(result);
  }

  @override
  Future<void> hide() async => hideCalls++;

  @override
  Future<int> cleanupOverlays() async {
    cleanupCalls++;
    return 0;
  }

  @override
  Future<void> close() async => closeCalls++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// pump 若干帧（宿主页 `initState` 里要等 3 帧才开始 `enter`）。
  ///
  /// **不能 `pumpAndSettle`**：loading 态那个 `CircularProgressIndicator` 是无限
  /// 动画，`pumpAndSettle` 会一直 pump 下去（并把假时钟推过 8s 总超时，把状态推进
  /// 到 failed）。所以这里只按帧 pump。
  Future<void> pumpFrames(WidgetTester tester, {int frames = 12}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// 只装一个宿主页 + 一个「下层」标记，单独验证三态渲染。
  Future<({ProviderContainer container, _FakeBridge bridge, FakePlatformWebViewController controller})>
  pumpHostPage(
    WidgetTester tester, {
    required OfficialSettingsOpenRequest request,
    List<OfficialSettingsEnterResult? Function()>? results,
    bool hangForever = false,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(kWidth, kHeight);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final platformController = FakePlatformWebViewController();
    final bridge = _FakeBridge(
      controller: WebViewController.fromPlatform(platformController),
      hub: SettingsChannelHub(),
    );
    bridge.hangForever = hangForever;
    if (results != null) bridge.results.addAll(results);
    addTearDown(bridge.hub.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          officialSettingsBridgeProvider.overrideWithValue(bridge),
          chatControllerProvider.overrideWithValue(WebViewController.fromPlatform(platformController)),
        ],
        child: MaterialApp(
          theme: buildDswTheme(brightness),
          home: const _HostPageLauncher(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 从「下层」按请求推宿主页（等价 `app_shell.dart` 的 pushAndRemoveUntil）。
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(officialSettingsHostRoute(request));
    await pumpFrames(tester);

    final container = ProviderScope.containerOf(tester.element(find.byType(_HostPageLauncher)));
    return (container: container, bridge: bridge, controller: platformController);
  }

  const OfficialSettingsOpenRequest generalRequest = OfficialSettingsOpenRequest(
    sectionId: 'general',
    sectionLabel: '通用设置',
  );

  group('三态渲染', () {
    testWidgets('loading：内容区不透明、色 = bgLayer2（浅 #FFFFFF），且不是设置页灰', (tester) async {
      // 让 enter 永不返回，稳定停在 loading。
      final h = await pumpHostPage(tester, request: generalRequest, hangForever: true);

      final finder = find.byKey(kOfficialSettingsHostLoadingKey);
      expect(finder, findsOneWidget, reason: '加载态必须有不透明覆盖层');
      final ColoredBox box = tester.widget<ColoredBox>(finder);
      expect(box.color, DswTokens.light.bgLayer2);
      expect(box.color, const Color(0xFFFFFFFF));
      expect(box.color, isNot(kSettingsPageGray), reason: '不是设置页底色 #F1F2F5');
      // 铺满整屏（含状态栏区域）：用户加载期间看不到聊天页。
      final Rect rect = tester.getRect(finder);
      expect(rect.size, const Size(kWidth, kHeight));
      // 转圈在中间。
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // 场景还没置位（就绪前不写 provider）。
      expect(h.container.read(officialSettingsSceneProvider), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('loading：深色下同样是 bgLayer2（#2C2C2E）', (tester) async {
      await pumpHostPage(
        tester,
        request: generalRequest,
        hangForever: true,
        brightness: Brightness.dark,
      );
      final ColoredBox box = tester.widget<ColoredBox>(
        find.byKey(kOfficialSettingsHostLoadingKey),
      );
      expect(box.color, DswTokens.deep.bgLayer2);
      expect(box.color, const Color(0xFF2C2C2E));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('ready：内容区透明（露 WebView 面板），场景置位', (tester) async {
      final h = await pumpHostPage(tester, request: generalRequest);

      expect(find.byKey(kOfficialSettingsHostLoadingKey), findsNothing);
      expect(find.byKey(kOfficialSettingsHostReadyKey), findsOneWidget);
      // 透明：ready 层是**不绘制任何像素**的 SizedBox（no child），
      // 且不再有任何 `ColoredBox` 铺底 —— 下层 WebView 里的面板原样露出。
      final SizedBox ready = tester.widget<SizedBox>(find.byKey(kOfficialSettingsHostReadyKey));
      expect(ready.child, isNull, reason: 'ready 层不能画任何东西');
      expect(
        find.descendant(
          of: find.byType(OfficialSettingsHostPage),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
        reason: 'ready 态内容区必须完全透明',
      );
      expect(find.byKey(kOfficialSettingsHostFailedKey), findsNothing);
      final scene = h.container.read(officialSettingsSceneProvider);
      expect(scene, isNotNull);
      expect(scene!.sectionId, 'general');
      expect(scene.sectionLabel, '通用设置');
      expect(h.bridge.enterLabels, <String>['通用设置']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('failed：页内「设置面板没有打开」+ 说明 + 重试（不弹层、不透明）', (tester) async {
      await pumpHostPage(
        tester,
        request: generalRequest,
        results: <OfficialSettingsEnterResult? Function()>[
          () => const OfficialSettingsEnterResult.failed(OfficialSettingsOpenFailure.panelNotMounted),
        ],
      );

      expect(find.byKey(kOfficialSettingsHostFailedKey), findsOneWidget);
      final ColoredBox box = tester.widget<ColoredBox>(
        find.byKey(kOfficialSettingsHostFailedKey),
      );
      expect(box.color, DswTokens.light.bgLayer2, reason: '失败态同样不透明');
      expect(find.text(kOfficialSettingsHostFailedTitle), findsOneWidget);
      // 说明按失败原因取桥里的既有文案（panelNotMounted 那一条）。
      expect(find.text(kOfficialSettingsPanelNotMountedMessage), findsOneWidget);
      expect(find.byKey(kOfficialSettingsHostRetryKey), findsOneWidget);
      expect(find.text(kOfficialSettingsHostRetryLabel), findsOneWidget);
      // 不弹层：失败只在页内。
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('加载流程', () {
    testWidgets('重试：失败后点重试会再次 enter，成功即 ready', (tester) async {
      final h = await pumpHostPage(
        tester,
        request: generalRequest,
        results: <OfficialSettingsEnterResult? Function()>[
          () => const OfficialSettingsEnterResult.failed(OfficialSettingsOpenFailure.panelNotMounted),
          () => const OfficialSettingsEnterResult.success(),
        ],
      );
      expect(h.bridge.enterLabels, hasLength(1));
      expect(find.text(kOfficialSettingsHostFailedTitle), findsOneWidget);

      await tester.tap(find.byKey(kOfficialSettingsHostRetryKey));
      await pumpFrames(tester);

      expect(h.bridge.enterLabels, hasLength(2), reason: '重试要再调一次 enter');
      expect(find.byKey(kOfficialSettingsHostReadyKey), findsOneWidget);
      expect(h.container.read(officialSettingsSceneProvider), isNotNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('总超时兜底：enter 卡死 ${kOfficialSettingsHostEnterTimeout.inSeconds}s → failed', (tester) async {
      final h = await pumpHostPage(tester, request: generalRequest, hangForever: true);
      expect(find.byKey(kOfficialSettingsHostLoadingKey), findsOneWidget);

      await tester.pump(kOfficialSettingsHostEnterTimeout + const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.byKey(kOfficialSettingsHostFailedKey), findsOneWidget);
      expect(find.text(kOfficialSettingsHostFailedTitle), findsOneWidget);
      expect(h.container.read(officialSettingsSceneProvider), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('没有桥（聊天页没准备好）→ 直接 failed，且不进场景', (tester) async {
      tester.view.physicalSize = const Size(kWidth, kHeight);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            officialSettingsBridgeProvider.overrideWithValue(null),
            chatControllerProvider.overrideWithValue(null),
          ],
          child: MaterialApp(theme: buildDswTheme(Brightness.light), home: const _HostPageLauncher()),
        ),
      );
      await tester.pumpAndSettle();
      tester.state<NavigatorState>(find.byType(Navigator)).push(officialSettingsHostRoute(generalRequest));
      await pumpFrames(tester);

      expect(find.byKey(kOfficialSettingsHostFailedKey), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(_HostPageLauncher)));
      expect(container.read(officialSettingsSceneProvider), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('点击穿透（ready 态面板必须可交互）', () {
    testWidgets('ready：点内容区 → 下层（WebView 那一层）收到点击', (tester) async {
      _HostPageLauncherState.taps = 0;
      await pumpHostPage(tester, request: generalRequest);
      expect(find.byKey(kOfficialSettingsHostReadyKey), findsOneWidget);

      // 内容区正中（页面中央，避开 56 高的页头）。
      await tester.tapAt(const Offset(kWidth / 2, kHeight / 2));
      await tester.pump(const Duration(milliseconds: 16));

      expect(_HostPageLauncherState.taps, 1, reason: 'ready 态不能吃掉触摸');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('loading：点内容区 → 下层**收不到**点击（不透明层挡住）', (tester) async {
      _HostPageLauncherState.taps = 0;
      await pumpHostPage(tester, request: generalRequest, hangForever: true);

      await tester.tapAt(const Offset(kWidth / 2, kHeight / 2));
      await tester.pump(const Duration(milliseconds: 16));

      expect(_HostPageLauncherState.taps, 0, reason: '加载层同时挡住触摸');
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('返回链路（hide 而非 close）', () {
    testWidgets('ready 态按返回：hide + 清场 + pop 自己，绝不 close', (tester) async {
      final h = await pumpHostPage(tester, request: generalRequest);
      expect(find.byKey(kOfficialSettingsHostReadyKey), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('返回'));
      await pumpFrames(tester);

      expect(h.bridge.hideCalls, 1, reason: '隐藏而非关闭');
      expect(h.bridge.cleanupCalls, 1, reason: '离开要清 WebView 浮层');
      expect(h.bridge.closeCalls, 0, reason: 'close() 会清 activeId，只有退出流程才调');
      expect(find.byType(OfficialSettingsHostPage), findsNothing, reason: 'pop 自己');
      expect(h.container.read(officialSettingsSceneProvider), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('loading 态按返回也能立刻退（不卡在转圈）', (tester) async {
      final h = await pumpHostPage(tester, request: generalRequest, hangForever: true);
      expect(find.byKey(kOfficialSettingsHostLoadingKey), findsOneWidget);

      // 系统返回键：宿主页自己接管（PopScope canPop:false）。
      await tester.binding.handlePopRoute();
      await pumpFrames(tester);

      expect(find.byType(OfficialSettingsHostPage), findsNothing);
      expect(h.bridge.hideCalls, greaterThanOrEqualTo(1));
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('壳层集成：栈 + 重推 returnTo 页', () {
    /// 装一个真 `ShellScaffold` + 假 WebView 平台（与 scene 测试同一套）。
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

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            connectionStateProvider.overrideWith(
              (ref) => _FixedConnectionNotifier(ref, Connected(host, client)),
            ),
            chatControllerProvider.overrideWith((ref) => ref.watch(_testControllerProvider)),
            chatWebUrlProvider.overrideWith((ref) async => Uri.parse('http://127.0.0.1:13900/')),
            activeSessionProvider.overrideWith((ref) => null),
            ...sidebarOverrides(client: client, workspaces: dataTree(const [])),
          ],
          child: MaterialApp(theme: buildDswTheme(Brightness.light), home: const ShellScaffold()),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(ShellScaffold)));
      container.read(_testControllerProvider.notifier).set(WebViewController.fromPlatform(fakeController));
      await tester.pumpAndSettle();
      container.read(webViewReadyProvider.notifier).markReady();
      await tester.pumpAndSettle();
      return (container: container, controller: fakeController);
    }

    /// 等价「一级页点某分区」：设置页推上去以后发请求。
    Future<void> openFromSettings(
      WidgetTester tester,
      ProviderContainer container,
      FakePlatformWebViewController controller, {
      OfficialSettingsReturnTo returnTo = OfficialSettingsReturnTo.first,
    }) async {
      // 先挂一层设置页（真实入口路径：侧栏「设置」→ 一级页 → 点分区）。
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);

      container.read(officialSettingsOpenRequestProvider.notifier).request(
        OfficialSettingsOpenRequest(
          sectionId: 'general',
          sectionLabel: '通用设置',
          returnTo: returnTo,
        ),
      );
      await pumpFrames(tester);
    }

    testWidgets('进入：栈里只剩 Shell + 宿主页（设置页被摘掉、WebView 重新可见）', (tester) async {
      final h = await pumpShell(tester);
      await openFromSettings(tester, h.container, h.controller);

      expect(find.byType(OfficialSettingsHostPage), findsOneWidget);
      // 设置一级页被 `pushAndRemoveUntil` 摘掉（不能只是被盖住）。
      expect(find.byType(SettingsPage, skipOffstage: false), findsNothing);
      expect(find.byType(ShellScaffold, skipOffstage: false), findsOneWidget);
      // 宿主页就绪后场景置位。
      expect(h.container.read(officialSettingsSceneProvider), isNotNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('返回：hide（不 close）+ 清场 + 重推一级页', (tester) async {
      final h = await pumpShell(tester);
      await openFromSettings(tester, h.container, h.controller);
      h.controller.jsCalls.clear();

      // 宿主页页头返回。
      await tester.tap(find.bySemanticsLabel('返回').first);
      await pumpFrames(tester);

      final List<String> calls = h.controller.jsCalls;
      expect(
        calls.any((String js) => js.contains('visibility') && js.contains('hidden')),
        isTrue,
        reason: '应把面板藏起来',
      );
      expect(
        calls.any((String js) => js.contains(kSettingsCloseJs)),
        isFalse,
        reason: '隐藏而非关闭（close 会清 activeId）',
      );
      expect(calls.any((String js) => js.contains('KeyboardEvent')), isTrue, reason: '离开要清浮层');
      expect(find.byType(OfficialSettingsHostPage), findsNothing);
      expect(find.byType(SettingsPage), findsOneWidget, reason: 'returnTo=first → 重推一级页');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('从第三方插件页进入：一级页 + 插件页都被摘掉，栈里只剩 Shell + 宿主页', (tester) async {
      final h = await pumpShell(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      // 「一级页 → 第三方插件页」两级压栈（真实路径）。
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const SettingsPage())));
      await tester.pumpAndSettle();
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const ThirdPartyPluginsPage())));
      await tester.pumpAndSettle();
      expect(find.byType(ThirdPartyPluginsPage), findsOneWidget);

      h.container.read(officialSettingsOpenRequestProvider.notifier).request(
        const OfficialSettingsOpenRequest(
          sectionId: 'third-party:我的插件',
          sectionLabel: '我的插件',
          returnTo: OfficialSettingsReturnTo.thirdParty,
        ),
      );
      await pumpFrames(tester);

      expect(find.byType(OfficialSettingsHostPage), findsOneWidget);
      // 两层设置路由都被摘掉（不是被盖住）。
      expect(find.byType(SettingsPage, skipOffstage: false), findsNothing);
      expect(find.byType(ThirdPartyPluginsPage, skipOffstage: false), findsNothing);
      expect(h.container.read(officialSettingsSceneProvider)?.sectionLabel, '我的插件');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('返回：returnTo=thirdParty → 重推第三方插件页（一级页垫在下面）', (tester) async {
      final h = await pumpShell(tester);
      await openFromSettings(
        tester,
        h.container,
        h.controller,
        returnTo: OfficialSettingsReturnTo.thirdParty,
      );

      await tester.tap(find.bySemanticsLabel('返回').first);
      await pumpFrames(tester);

      expect(find.byType(OfficialSettingsHostPage), findsNothing);
      expect(find.byType(ThirdPartyPluginsPage), findsOneWidget);
      expect(find.byType(SettingsPage, skipOffstage: false), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('换主机（controller 换掉）→ 宿主页退场且不重推设置页', (tester) async {
      final h = await pumpShell(tester);
      await openFromSettings(tester, h.container, h.controller);
      expect(find.byType(OfficialSettingsHostPage), findsOneWidget);

      // 模拟换主机 / 重连：controller 换成一个新实例（生产里 provider 自己重建）。
      final second = installFakeWebViewPlatform();
      h.container.read(_testControllerProvider.notifier).set(WebViewController.fromPlatform(second));
      await pumpFrames(tester);

      // 页面栈上不该留宿主页，也不该冒出设置页（整个流程作废）。
      expect(find.byType(OfficialSettingsHostPage), findsNothing);
      expect(find.byType(SettingsPage, skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

/// 可切换的 controller 槽：「换主机 / 重连」= 换一个 controller 实例。
///
/// 生产里是 [chatControllerProvider] 自己因依赖变化重建；测试里显式换成
/// 另一个实例，用来验证宿主页的 `ref.listen(chatControllerProvider)` 退场逻辑。
final _testControllerProvider = NotifierProvider<_TestControllerNotifier, WebViewController?>(
  _TestControllerNotifier.new,
);

class _TestControllerNotifier extends Notifier<WebViewController?> {
  @override
  WebViewController? build() => null;

  void set(WebViewController? controller) => state = controller;
}

class _FixedConnectionNotifier extends ConnectionStateNotifier {
  _FixedConnectionNotifier(super.ref, ConnectionState initial) {
    state = initial;
  }
}

/// 「下层」占位：宿主页之下的那一层（真机上就是 Shell 里的 WebView）。
///
/// 带一个「点到了吗」的回调 —— ready 态的宿主页必须**放行点击**，否则官方面板
/// 在真机上是死的（滚不动、点不动）。
class _HostPageLauncher extends StatefulWidget {
  const _HostPageLauncher();

  @override
  State<_HostPageLauncher> createState() => _HostPageLauncherState();
}

class _HostPageLauncherState extends State<_HostPageLauncher> {
  /// 下层收到的点击次数（全局可读，测试断言「点击穿透」用）。
  static int taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => taps += 1),
    child: const ColoredBox(color: Color(0xFF112233), child: SizedBox.expand()),
  );
}
