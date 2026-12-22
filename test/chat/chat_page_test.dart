/// `ChatPage` 的两类约束：
///
/// 1. **安全区**（0.1.2 修复：上侵入状态栏 / 下侵入导航栏）；
/// 2. **会话重放不再成环**（0.1.3 修复：新建会话后聊天页一直刷新）。
///
/// 第 2 类的做法：给假 WebView 一个按脚本内容作答的 `onJs`，然后手动触发
/// `onPageFinished`（即 `ChatPage.onPageReady`），断言
/// * 目标会话**已是当前显示会话**时 → 不点行、不 reload（旧实现会 force 重放）；
/// * 目标会话**不是当前会话**时 → 只点一次行，成功后不 reload；
/// * 行等不到且已经用过一次 reload → 显示「无法切换到该会话」，不再重试。
library;

import 'package:dsh_client/dsh_client.dart' as dsh;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
// 屏蔽 material 里的 `ConnectionState`（与 shell 的连接状态同名）。
import 'package:material_ui/material_ui.dart' hide ConnectionState;
import 'package:webview_flutter/webview_flutter.dart';

import 'package:deepseek_harness_r/chat/chat_page.dart';
import 'package:deepseek_harness_r/chat/dsh_webview.dart' show kSettingsChannelName;
import 'package:deepseek_harness_r/chat/session_switcher.dart';
import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/shell/app_connection.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import '../api/support/fake_carrier.dart';
import 'support/fake_webview_platform.dart';

/// 直接给定初始状态的连接 notifier（跳过真实建连）。
class _FixedConnectionNotifier extends ConnectionStateNotifier {
  _FixedConnectionNotifier(super.ref, ConnectionState initial) {
    state = initial;
  }
}

const Size kScreen = Size(400, 800);
const double kTopInset = 24;
const double kBottomInset = 34;

/// 一次 ChatPage 测试的脚手架。
class Harness {
  Harness(this.container, this.platform);

  final ProviderContainer container;
  final FakeWebViewPlatform platform;

  FakePlatformWebViewController get controller => platform.controller;

  /// 侧边栏选中某个会话（桥接层写的就是这个 provider）。
  void selectSession(String id) => container.read(chatSessionProvider.notifier).state = id;

  /// 模拟一次页面加载完成 → `DshChatWebView.onPageFinished` → `ChatPage.onPageReady`。
  Future<void> firePageReady() async => platform.delegate!.firePageFinished();

  int get reloadCount => controller.reloadCount;

  /// 只看 `runJavaScriptReturningResult` 的调用（CSS 注入走 `runJavaScript`，不算）。
  List<String> get jsResults => controller.jsResultCalls;

  bool get clickedRow => jsResults.any((String js) => js.contains('row.click()'));

  void clearCalls() => controller.jsResultCalls.clear();
}

/// 装好 ProviderScope + ChatPage，并用 [onJs] 接管 JS 求值。
Future<Harness> pumpChatPage(
  WidgetTester tester, {
  Object? Function(String js)? onJs,
  String? initialSession,
}) async {
  tester.view.physicalSize = kScreen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final fakeController = installFakeWebViewPlatform();
  fakeController.onJs = onJs;
  final platform = lastFakeWebViewPlatform!;

  final client = dsh.DshClient.withCarrier(FakeCarrier());
  addTearDown(client.close);

  final host = HostProfile.create(
    name: '测试主机',
    baseUri: Uri.parse('http://127.0.0.1:13900'),
    now: DateTime.fromMillisecondsSinceEpoch(1000),
  );

  final container = ProviderContainer(
    overrides: <Override>[
      connectionStateProvider.overrideWith(
        (ref) => _FixedConnectionNotifier(ref, Connected(host, client)),
      ),
      chatWebUrlProvider.overrideWith((ref) async => Uri.parse('http://127.0.0.1:13900/')),
      chatControllerProvider.overrideWithValue(
        WebViewController.fromPlatform(fakeController),
      ),
      // 切换器用**短超时**：widget 测试跑在 FakeAsync 里，`Future.delayed` 由
      // 假时钟推进，而 `SessionSwitcher` 的 deadline 用的是真实 `DateTime.now()`，
      // 用产品默认的 5s / 900ms 会让测试里的循环按真实时间空转。
      sessionSwitcherProvider.overrideWithValue(
        SessionSwitcher(
          WebViewController.fromPlatform(fakeController),
          pollInterval: const Duration(milliseconds: 1),
          clickSettleTimeout: const Duration(milliseconds: 80),
          rowWaitTimeout: const Duration(milliseconds: 80),
          reloadTimeout: const Duration(milliseconds: 200),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  // 在挂载前写好选中会话：此时还没有 `ref.listen`，不会触发「侧边栏那次切换」，
  // 于是测试看到的就只是 `onPageReady` 这一个入口的行为。
  if (initialSession != null) {
    container.read(chatSessionProvider.notifier).state = initialSession;
  }

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildDswTheme(Brightness.light),
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              size: kScreen,
              padding: EdgeInsets.only(top: kTopInset, bottom: kBottomInset),
              viewPadding: EdgeInsets.only(top: kTopInset, bottom: kBottomInset),
            ),
            child: const ChatPage(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return Harness(container, platform);
}

/// 让挂起的异步链（probe → showsSession → switchTo → 轮询）跑完。
///
/// **必须用 `tester.runAsync`**：`SessionSwitcher` 的截止时间用真实
/// `DateTime.now()` 判定，而 `Future.delayed` 在 widget 测试里落在 FakeAsync
/// 域内（只能靠 `pump` 推进假时钟）。两者不同步时轮询会一直空转，所以这里
/// 把整条链放进真实异步区跑，再 `pump` 一次让 `setState` 的 UI 落地。
Future<void> settleAsync(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
  await tester.pump();
}

void main() {
  testWidgets('WebView 顶部让开状态栏、底部让开导航栏', (tester) async {
    await pumpChatPage(tester);

    final Rect rect = tester.getRect(find.byKey(kFakeWebViewKey));
    expect(rect.top, greaterThanOrEqualTo(kTopInset), reason: '顶部必须让开状态栏');
    expect(
      rect.bottom,
      lessThanOrEqualTo(kScreen.height - kBottomInset),
      reason: '底部必须让开导航栏',
    );
    // 宽度不需要内缩（横屏刘海才涉及左右安全区，这里两侧为 0）。
    expect(rect.left, 0);
    expect(rect.width, kScreen.width);

    // 让 DshChatWebView.dispose 跑掉，取消 30s 加载超时 Timer。
    await tester.pumpWidget(const SizedBox());
  });

  group('B1：新建会话走「点官方新会话按钮」', () {
    /// [kNewSessionProbeJs] 的特征子串（读当前会话）。
    const String probeNeedle = "stored.sessionId ? ('session:' + stored.sessionId)";

    /// [kStartNewSessionJs] 的特征子串（点官方按钮）。
    const String clickNeedle = 'button.click()';

    testWidgets('newSessionStarterProvider 已接线，调用只点官方按钮、不 reload', (tester) async {
      int probes = 0;
      final harness = await pumpChatPage(
        tester,
        onJs: (String js) {
          if (js.contains(clickNeedle)) return 1;
          if (js.contains(probeNeedle)) {
            probes += 1;
            // 第 1 次是「点击前读当前会话」，之后官方已切到新会话。
            return probes == 1 ? 'session:old-id' : 'session:new-id';
          }
          return '';
        },
      );

      final starter = harness.container.read(newSessionStarterProvider);
      expect(starter, isNotNull, reason: '壳层据此接线 DshSidebar.onNewSession');

      late String? id;
      await tester.runAsync(() async {
        id = await starter!.call();
      });
      await tester.pump();

      expect(id, 'new-id');
      // 只点了官方按钮：没有「等会话行出现」的轮询，也没有 reload。
      expect(
        harness.jsResults.where((String js) => js.contains(clickNeedle)),
        isNotEmpty,
      );
      expect(harness.clickedRow, isFalse, reason: '不点会话行');
      expect(harness.reloadCount, 0, reason: 'B1：新建不 reload');
      // 也不该弹「无法切换到该会话」。
      expect(find.text('无法切换到该会话'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('未连上 / 无控制器时 starter 为 null（侧栏退回 Host API 兜底）', (tester) async {
      final container = ProviderContainer(
        overrides: <Override>[
          connectionStateProvider.overrideWith(
            (ref) => _FixedConnectionNotifier(ref, const NoHost()),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(chatControllerProvider), isNull);
      expect(container.read(newSessionStarterProvider), isNull);
    });
  });

  group('onPageReady 的会话重放', () {
    testWidgets('目标会话已是当前显示会话 → 不点行、不 reload（旧实现在这里 force 重放）',
        (tester) async {
      final harness = await pumpChatPage(
        tester,
        initialSession: 'sess-1',
        onJs: (String js) {
          if (js.contains('[class*="mainPanel"]')) return 1; // probe：页面就绪
          if (js.contains('[aria-selected="true"]')) {
            // 官方 web 已经显示 sess-1。
            return 'session:sess-1';
          }
          return 0;
        },
      );

      await tester.runAsync(harness.firePageReady);
      await settleAsync(tester);

      expect(harness.clickedRow, isFalse, reason: '已是当前会话时不该再点行');
      expect(harness.reloadCount, 0, reason: 'onPageReady 绝不能触发 reload');
      // 只有 probe + 「当前显示的是哪个会话」两次求值，没有任何点击 / 落盘。
      expect(harness.jsResults.length, 2);
      expect(harness.jsResults.last, contains('[aria-selected="true"]'));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('目标会话不是当前会话 → 只点一次行，成功即止（不 reload）', (tester) async {
      var selected = 'session:sess-0';
      final harness = await pumpChatPage(
        tester,
        initialSession: 'sess-1',
        onJs: (String js) {
          if (js.contains('[class*="mainPanel"]')) return 1;
          if (js.contains('[aria-selected="true"]')) return selected;
          if (js.contains('=== null ? 0 : 1')) return 1; // 行已存在
          if (js.contains('row.click()')) {
            selected = 'session:sess-1';
            return 1;
          }
          if (js.contains('return row.getAttribute')) return 1;
          return 0;
        },
      );

      await tester.runAsync(harness.firePageReady);
      await settleAsync(tester);

      expect(harness.clickedRow, isTrue, reason: '不是当前会话时应点一次行');
      expect(harness.reloadCount, 0);
      expect(
        harness.jsResults.where((String js) => js.contains('row.click()')).length,
        lessThanOrEqualTo(1),
        reason: '点击必须幂等，不能重复',
      );

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('行一直不出现且 reload 已用过一次 → 显示错误提示，不再无限重试', (tester) async {
      final harness = await pumpChatPage(
        tester,
        initialSession: 'sess-missing',
        onJs: (String js) {
          if (js.contains('[class*="mainPanel"]')) return 1;
          // 没有选中行、目标行也永远不出现。
          if (js.contains('=== null ? 0 : 1')) return 0;
          if (js.contains('[aria-selected="true"]')) return '';
          if (js.contains('localStorage.setItem')) return 1;
          if (js.contains('document.readyState')) return 1;
          if (js.contains('return row.getAttribute')) return 0;
          return 0;
        },
      );

      await tester.runAsync(harness.firePageReady);
      await settleAsync(tester);

      expect(find.text('无法切换到该会话'), findsOneWidget);
      expect(harness.reloadCount, 1, reason: '同一目标只允许一次 reload 兜底');

      // 再触发几次「页面就绪」，绝不能多出 reload（这就是旧版的死循环）。
      await tester.runAsync(harness.firePageReady);
      await settleAsync(tester);
      await tester.runAsync(harness.firePageReady);
      await settleAsync(tester);
      expect(harness.reloadCount, 1, reason: 'reload 之后不再重试，循环必须终止');

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('用户已碰过 WebView → onPageReady 不再自动切换（用户一碰即停）', (tester) async {
      final harness = await pumpChatPage(
        tester,
        initialSession: 'sess-away',
        onJs: (String js) {
          if (js.contains('[class*="mainPanel"]')) return 1;
          if (js.contains('=== null ? 0 : 1')) return 1;
          // 官方显示的是另一个会话（用户自己点开的那个）。
          if (js.contains('[aria-selected="true"]')) return 'session:sess-user';
          if (js.contains('row.click()')) return 1;
          if (js.contains('return row.getAttribute')) return 1;
          return 0;
        },
      );

      // 模拟用户在 WebView 上按下了手指。
      harness.container.read(sessionSwitcherProvider)!.cancelAutoSwitch();
      harness.clearCalls();

      await tester.runAsync(harness.firePageReady);
      await settleAsync(tester);

      expect(harness.jsResults, isEmpty, reason: '用户接管后连 JS 都不该再求值');
      expect(harness.clickedRow, isFalse);
      expect(harness.reloadCount, 0);

      await tester.pumpWidget(const SizedBox());
    });
  });

  // ── F1（0.1.5）：官方左上角图标整个藏掉，不再有开抽屉通道 ────────────────
  group('F1 开抽屉通道已删', () {
    testWidgets('不再注册 dshrOpenDrawer channel（U7 的整条链路回退）', (tester) async {
      final Harness h = await pumpChatPage(tester);
      // U7 的开抽屉通道必须彻底删掉；0.1.9 起只多一个**纯上报**用的
      // `dshrSettingsChannel`（官方设置面板的分区清单），且它不拦截任何点击。
      expect(h.controller.javaScriptChannels, isNot(contains('dshrOpenDrawer')));
      expect(h.controller.javaScriptChannels.keys, <String>[kSettingsChannelName]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('页面就绪注入的脚本里隐藏 [data-shell-leading]，且没有任何点击改写', (tester) async {
      final Harness h = await pumpChatPage(tester);
      await h.firePageReady();
      await tester.pump();

      final String injected = h.controller.jsCalls.firstWhere(
        (String js) => js.contains('__dshr_hide_sidebar__'),
      );
      final String flat = injected.replaceAll(RegExp(r'\\s+'), ' ');
      expect(flat, contains('data-shell-leading'));
      expect(flat, contains('display: none !important'));
      expect(injected, isNot(contains('addEventListener')));
      expect(injected, isNot(contains('__dshrOpenDrawer')));
      await tester.pumpWidget(const SizedBox());
    });
  });

  // ── F1（0.1.9 真机反馈）：连接 → 加载页 → WebView 之间不能闪黑 ─────────────
  //
  // 用户准确描述了时机：不是冷启动，而是「配置好主机 → 点连接 → 加载聊天页
  // 之前」闪一次黑。那一帧的来源是 **WebView 平台视图自身的背景色**
  // （安卓 `WebSettings.setBackgroundColor`）：网页首帧之前，屏幕上画的
  // 就是这个颜色。0.1.9 之前它被写死成深色 `0xFF0E1116`。
  group('F1：WebView 平台视图底色跟随主题，不出现深色帧', () {
    testWidgets('setBackgroundColor 收到的不是固定深色，而是主题 bgPrimary', (tester) async {
      final Harness h = await pumpChatPage(tester);

      // 0.1.9 的深色值：必须彻底消失。
      expect(
        h.controller.backgroundColor,
        isNot(const Color(0xFF0E1116)),
        reason: 'F1：这个深色值正是「加载页前黑一下」的来源',
      );
      // 浅色主题下应当就是页面底色（纯白），与占位页 / 壳层铺底一致。
      final DswTokens tokens = DswTokens.of(Brightness.light);
      expect(h.controller.backgroundColor, tokens.bgPrimary);
      expect(h.controller.backgroundColor, const Color(0xFFFFFFFF));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('占位页底色 = 令牌 bgPrimary，与 WebView 平台视图同色', (tester) async {
      tester.view.physicalSize = kScreen;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: <Override>[
          // 未连接 → ChatPage 渲染 [_ChatMessage] 占位页（不是 WebView）。
          connectionStateProvider.overrideWith(
            (ref) => _FixedConnectionNotifier(ref, const NoHost()),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildDswTheme(Brightness.light),
            home: const Scaffold(body: ChatPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final ColoredBox placeholder = tester.widget<ColoredBox>(
        find.byKey(kChatPlaceholderKey),
      );
      final DswTokens tokens = DswTokens.of(Brightness.light);
      expect(
        placeholder.color,
        tokens.bgPrimary,
        reason: 'F1：占位页与 WebView 平台视图必须同色，否则中间有色跳',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('主题换深色时 WebView 底色跟着换（不残留浅色或深色常量）', (tester) async {
      final Harness h = await pumpChatPage(tester);
      final Color lightBg = h.controller.backgroundColor!;

      // 同一棵树换成深色主题：ChatPage 会把新的令牌色下发到 controller。
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            theme: buildDswTheme(Brightness.dark),
            home: const Scaffold(body: ChatPage()),
          ),
        ),
      );
      // `MaterialApp` 换主题时会跑一段 `AnimatedTheme`，必须等它走完，
      // 否则读到的还是浅色主题（并且 `didUpdateWidget` 还没换底色）。
      await tester.pumpAndSettle();

      final Color darkBg = h.controller.backgroundColor!;
      expect(
        darkBg,
        DswTokens.of(Brightness.dark).bgPrimary,
        reason: 'F1：深色主题下平台视图底色跟令牌走',
      );
      expect(darkBg, isNot(lightBg), reason: '两套主题必须不同色');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
