/// P1 / P2（2026-11-29 真机反馈）的回归测试。
///
/// P1：引导页「添加主机」按钮太小 —— 断言实际渲染高度 ≥ 48 且用令牌色。
/// P2：配置好主机 → 进聊天页中间闪一次黑屏 —— 断言状态机的**每个**分叉外面
///     都铺了 `bgPrimary` 底（`ColoredBox` + `Scaffold.backgroundColor`），
///     并覆盖「切换过程中不出现黑」的最小回归（同一棵树里换 state）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide ConnectionState;

import 'package:deepseek_harness_r/api/sidebar_registry.dart';
import 'package:deepseek_harness_r/chat/chat_page.dart' show chatWebUrlProvider;
import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/shell/app_connection.dart';
import 'package:deepseek_harness_r/shell/app_shell.dart';
import 'package:deepseek_harness_r/sidebar/sidebar_providers.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import '../sidebar/sidebar_test_support.dart';

const Size kPhone = Size(400, 800);

/// 可随时改状态的连接 notifier（P2 要在一个测试里走完 NoHost → Connecting →
/// Connected，检中间帧的底色）。
// 测试内私有的可变 notifier；本地 helper 返回它，故屏蔽该 lint。
// ignore: library_private_types_in_public_api
class _MutableConnectionNotifier extends ConnectionStateNotifier {
  _MutableConnectionNotifier(super.ref, ConnectionState initial) {
    state = initial;
  }

  void set(ConnectionState next) => state = next;
}

// ignore: library_private_types_in_public_api
Future<_MutableConnectionNotifier> pumpAppShell(
  WidgetTester tester, {
  required ConnectionState initial,
  Size size = kPhone,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  late _MutableConnectionNotifier notifier;
  final FakeSidebarHost host = FakeSidebarHost();
  final client = await fakeClient(host);
  addTearDown(client.close);

  final overrides = <Override>[
    connectionStateProvider.overrideWith((ref) {
      notifier = _MutableConnectionNotifier(ref, initial);
      return notifier;
    }),
    chatWebUrlProvider.overrideWith((ref) async => Uri.parse('http://127.0.0.1:13900/')),
    activeSessionProvider.overrideWith((ref) => null),
    ...sidebarOverrides(
      client: client,
      workspaces: dataTree(const []),
      panels: const AsyncValue< List<SidebarPanelEntry>>.data(<SidebarPanelEntry>[]),
    ),
  ];

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildDswTheme(Brightness.light),
        darkTheme: buildDswTheme(Brightness.dark),
        home: const AppShell(),
      ),
    ),
  );
  await tester.pump();
  return notifier;
}

/// 铺底那一层的 key 必须在每个分叉上都能找到。
final Finder backdrop = find.byKey(kShellBackdropKey);

void main() {
  // ── P1：引导页按钮 ──────────────────────────────────────────────────────
  group('P1 引导页「添加主机」按钮 ≥ 48 高', () {
    testWidgets('实际渲染高度 50（48–52 区间内），最小宽 200', (tester) async {
      await pumpAppShell(tester, initial: const NoHost());
      await tester.pumpAndSettle();

      final Finder button = find.byType(FilledButton);
      expect(button, findsOneWidget);
      expect(find.text('添加主机'), findsOneWidget);

      final Size size = tester.getSize(button);
      expect(size.height, greaterThanOrEqualTo(48),
          reason: 'P1：默认 40dp 太小，用户要求 48–52');
      expect(size.height, lessThanOrEqualTo(52));
      expect(size.height, kOnboardingCtaMinHeight);
      expect(kOnboardingCtaMinHeight, 50);
      expect(size.width, greaterThanOrEqualTo(200));
      expect(size.width, greaterThanOrEqualTo(kOnboardingCtaMinWidth));
    });

    testWidgets('按钮样式走令牌（minimumSize / padding / textStyle）', (tester) async {
      await pumpAppShell(tester, initial: const NoHost());
      await tester.pumpAndSettle();

      final FilledButton button = tester.widget<FilledButton>(find.byType(FilledButton));
      final ButtonStyle style = button.style!;
      expect(style.minimumSize!.resolve(<WidgetState>{}), const Size(200, 50));
      final EdgeInsets padding =
          style.padding!.resolve(<WidgetState>{})! as EdgeInsets;
      expect(padding.left, kOnboardingCtaPaddingX);
      expect(padding.right, kOnboardingCtaPaddingX);
      expect(padding.top, kOnboardingCtaPaddingY);
      expect(padding.bottom, kOnboardingCtaPaddingY);
      // 字号上一档到 fontSizeM。
      expect(
        style.textStyle!.resolve(<WidgetState>{})!.fontSize,
        DswTokens.fontSizeM,
      );
    });

    testWidgets('点按钮仍然能进 HostsPage（行为不变）', (tester) async {
      await pumpAppShell(tester, initial: const NoHost());
      await tester.pumpAndSettle();

      await tester.tap(find.text('添加主机'));
      // HostsPage 可能有加载动画，pumpAndSettle 会超时；推几帧即可。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // HostsPage 自己也有一个「添加 DSH 主机」行，所以不能靠按钮文案判断路由；
      // 用新版预览站的副标题断言确实推到了 HostsPage
      // （`app_17k07zen7eg` 的 `.page-sub` 原文）。
      expect(find.text('远程主机'), findsOneWidget);
      expect(find.text('在手机上连接电脑或服务器上的 DSH'), findsOneWidget);
    });
  });

  // ── P2：状态机每一帧都铺 bgPrimary ──────────────────────────────────────
  group('P2 状态机每个分叉都铺 bgPrimary', () {
    testWidgets('NoHost：外层 ColoredBox = bgPrimary，且铺满整屏', (tester) async {
      await pumpAppShell(tester, initial: const NoHost());
      await tester.pumpAndSettle();

      expect(backdrop, findsOneWidget);
      expect(tester.widget<ColoredBox>(backdrop).color, DswTokens.light.bgPrimary);
      expect(tester.getSize(backdrop), kPhone, reason: '必须铺满，否则边缘还是会漏');
      // 引导页自己的 Scaffold 也是令牌色（不是默认黑）。
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        DswTokens.light.bgPrimary,
      );
    });

    testWidgets('Connecting：ColoredBox + Scaffold 都是 bgPrimary，没有黑缝', (tester) async {
      final HostProfile host = HostProfile.create(
        name: '测试主机',
        baseUri: Uri.parse('http://127.0.0.1:13900'),
        now: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      await pumpAppShell(tester, initial: Connecting(host));
      // 「正在连接…」里有无限循环的 CircularProgressIndicator，pumpAndSettle 会超时。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('正在连接…'), findsOneWidget);
      expect(backdrop, findsOneWidget);
      expect(tester.widget<ColoredBox>(backdrop).color, DswTokens.light.bgPrimary);
      expect(tester.getSize(backdrop), kPhone);

      final Scaffold scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, DswTokens.light.bgPrimary);
      // 「正在连接」页的 Scaffold 必须紧贴外层 ColoredBox（中间不能夹黑）。
      expect(
        find.ancestor(of: find.text('正在连接…'), matching: find.byType(Scaffold)),
        findsOneWidget,
      );
    });

    testWidgets('ConnectionFailed：同样是 bgPrimary 底', (tester) async {
      final HostProfile host = HostProfile.create(
        name: '坏主机',
        baseUri: Uri.parse('http://127.0.0.1:13900'),
        now: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      await pumpAppShell(
        tester,
        initial: ConnectionFailed(host, StateError('boom'), StackTrace.current),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('无法连接到'), findsOneWidget);
      expect(backdrop, findsOneWidget);
      expect(tester.widget<ColoredBox>(backdrop).color, DswTokens.light.bgPrimary);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold, skipOffstage: false).first)
            .backgroundColor,
        DswTokens.light.bgPrimary,
      );
    });

    testWidgets('Connected：外层 ColoredBox 包住 ShellScaffold，Scaffold 仍是 bgPrimary',
        (tester) async {
      final client = await fakeClient(FakeSidebarHost());
      addTearDown(client.close);
      final HostProfile host = HostProfile.create(
        name: '测试主机',
        baseUri: Uri.parse('http://127.0.0.1:13900'),
        now: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      await pumpAppShell(tester, initial: Connected(host, client));
      await tester.pump();
      await tester.pump();

      expect(find.byType(ShellScaffold), findsOneWidget);
      // 壳层自己那层 ColoredBox（kShellBackdropKey）在，且是令牌色。
      expect(backdrop, findsOneWidget);
      expect(tester.widget<ColoredBox>(backdrop).color, DswTokens.light.bgPrimary);
      expect(tester.getSize(backdrop), kPhone, reason: 'WebView 首帧前露出的就是这层');

      final Scaffold scaffold = tester.widget<Scaffold>(
        find.descendant(of: find.byType(ShellScaffold), matching: find.byType(Scaffold)),
      );
      expect(scaffold.backgroundColor, DswTokens.light.bgPrimary);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('NoHost → Connecting → Connected 切换过程中没有任何一帧黑底', (tester) async {
      final client = await fakeClient(FakeSidebarHost());
      addTearDown(client.close);
      final HostProfile host = HostProfile.create(
        name: '测试主机',
        baseUri: Uri.parse('http://127.0.0.1:13900'),
        now: DateTime.fromMillisecondsSinceEpoch(1000),
      );

      final notifier = await pumpAppShell(tester, initial: const NoHost());
      await tester.pumpAndSettle();
      expect(backdrop, findsOneWidget);

      // 1) 进 Connecting：**只 pump 一帧**（正是真机上「闪一下」的那一帧）。
      notifier.set(Connecting(host));
      await tester.pump();
      expect(backdrop, findsOneWidget, reason: 'Connecting 首帧就要有底色');
      expect(tester.widget<ColoredBox>(backdrop).color, DswTokens.light.bgPrimary);

      // 2) 进 Connected：同样只 pump 一帧。
      notifier.set(Connected(host, client));
      await tester.pump();
      expect(backdrop, findsOneWidget, reason: 'Connected 首帧就要有底色');
      expect(tester.widget<ColoredBox>(backdrop).color, DswTokens.light.bgPrimary);
      expect(tester.getSize(backdrop), kPhone);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('深色主题下铺的是深色 bgPrimary（不是写死白）', (tester) async {
      tester.view.physicalSize = kPhone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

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
              (ref) => _MutableConnectionNotifier(ref, Connecting(host)),
            ),
            chatWebUrlProvider.overrideWith((ref) async => null),
            activeSessionProvider.overrideWith((ref) => null),
            ...sidebarOverrides(
              client: client,
              workspaces: dataTree(const []),
              panels: const AsyncValue<List<SidebarPanelEntry>>.data(<SidebarPanelEntry>[]),
            ),
          ],
          child: MaterialApp(
            theme: buildDswTheme(Brightness.dark),
            home: const AppShell(),
          ),
        ),
      );
      // 同样是 Connecting（进度圈无限动画），只推几帧。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        tester.widget<ColoredBox>(backdrop).color,
        DswTokens.deep.bgPrimary,
        reason: '深色下必须是令牌深色底，不能落回白/黑',
      );
    });
  });
}
