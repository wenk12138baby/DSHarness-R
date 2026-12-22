/// shell 层：抽屉宽度 / 手势判定 / 关闭时机。
///
/// 断言的都是**装到真壳上**的行为，不是常量本身：
/// - 宽度：`Drawer` 实际尺寸 = 屏宽 × 78%，且 `DshSidebar` 宽度与之同源
///   （旧实现是抽屉 352 / 内容 280，右侧空 72dp）；
/// - 手势：横向 8dp 才表态、竖向先让位、关着时向左 reject（dsh-Go 的判定顺序）；
/// - 关闭：`activeSessionProvider` 一变抽屉就收，且**正好 250ms**。
///
/// 抽屉是自绘浮层（见 `lib/shell/app_shell.dart` 文件头），所以「关没关」用
/// 「抽屉左上角的全局 x」断言：全关时 `-drawerWidth`，全开时 `0`，
/// 正好落在中间就是动画还在跑。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
// 屏蔽 material 里的 `ConnectionState`（与 shell 的连接状态同名）。
import 'package:material_ui/material_ui.dart' hide ConnectionState;

import 'package:deepseek_harness_r/chat/chat_page.dart';
import 'dart:async';

import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/shell/app_connection.dart';
import 'package:deepseek_harness_r/shell/app_shell.dart';
import 'package:deepseek_harness_r/sidebar/dsh_sidebar.dart';
import 'package:deepseek_harness_r/api/sidebar_registry.dart';
import 'package:deepseek_harness_r/settings/widgets/dsh_bottom_sheet.dart'
    show DshBottomSheetPanel, kDshSheetConfirmLabel;
import 'package:deepseek_harness_r/shell/dsw_snackbar.dart';
import 'package:deepseek_harness_r/sidebar/sidebar_providers.dart';
import 'package:deepseek_harness_r/sidebar/widgets/brand_row.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

import '../chat/support/fake_webview_platform.dart';
import '../sidebar/sidebar_test_support.dart';

/// 屏宽：手机竖屏。
const double kWidth = 400;
const double kHeight = 800;

/// 抽屉宽度（78%）。
const double kDrawer = kWidth * kDrawerWidthRatio;

/// 直接给定初始状态的连接 notifier（跳过真实建连）。
class _FixedConnectionNotifier extends ConnectionStateNotifier {
  _FixedConnectionNotifier(super.ref, ConnectionState initial) {
    state = initial;
  }
}

/// 装一个真 [ShellScaffold]（聊天区退回占位文案，不建 WebView）。
///
/// [extraOverrides] 用于替换壳里其余 provider（如下方插件入口列表）。
Future<ProviderContainer> pumpShell(
  WidgetTester tester, {
  Size size = const Size(kWidth, kHeight),
  List<Override> extraOverrides = const <Override>[],
  /// 工作区树的数据源；给 stream 时用它（B4 要模拟 `api-session/removed`）。
  AsyncValue<List<WorkspaceSummary>>? workspaces,
  Stream<List<WorkspaceSummary>>? workspacesStream,
  /// 工具区注册表（默认只有官方内置两项）。
  AsyncValue<List<SidebarPanelEntry>>? panels,
}) async {
  tester.view.physicalSize = size;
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

  final overrides = <Override>[
    connectionStateProvider.overrideWith(
      (ref) => _FixedConnectionNotifier(ref, Connected(host, client)),
    ),
    // 聊天区停在「正在准备聊天区…」：不碰 WebView 平台实现。
    chatWebUrlProvider.overrideWith((ref) async => Uri.parse('http://127.0.0.1:13900/')),
    activeSessionProvider.overrideWith((ref) => null),
    ...sidebarOverrides(
      client: client,
      workspaces: workspaces ?? dataTree(const []),
      workspacesStream: workspacesStream,
      panels: panels,
    ),
    ...extraOverrides,
  ];

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: buildDswTheme(Brightness.light),
        home: const ShellScaffold(),
      ),
    ),
  );
  await tester.pump();

  return ProviderScope.containerOf(tester.element(find.byType(ShellScaffold)));
}

/// 抽屉元素（收起时是 offstage，find.byType 默认会跳过它）。
final Finder drawerFinder = find.byType(Drawer, skipOffstage: false);

/// 抽屉左上角的全局 x：`-抽屉宽` = 全关，`0` = 全开。
double drawerLeft(WidgetTester tester) => tester.getTopLeft(drawerFinder).dx;

/// 从左侧 [x] 起手，按真机节奏小步右滑 [dx] 像素（每步 10px / 16ms）。
Future<void> swipeRight(
  WidgetTester tester, {
  required double dx,
  double startX = 5,
  double startY = kHeight / 2,
}) async {
  final TestGesture gesture = await tester.startGesture(Offset(startX, startY));
  double moved = 0;
  int step = 0;
  while (moved < dx) {
    final double delta = (dx - moved) > 10 ? 10 : (dx - moved);
    step += 1;
    await gesture.moveBy(Offset(delta, 0), timeStamp: Duration(milliseconds: 16 * step));
    moved += delta;
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up(timeStamp: Duration(milliseconds: 16 * (step + 1)));
  await tester.pump();
}

/// 把抽屉完整拉开（先过 8dp 阈值，再一路拖到超过半程）。
Future<void> openDrawer(WidgetTester tester) async {
  await swipeRight(tester, dx: kDrawer);
  await tester.pump(kDrawerMotion);
}

void main() {
  group('宽度 = 屏宽 × 78%', () {
    testWidgets('Drawer 实际尺寸 = 78% 屏宽，且不再 clamp 出 280', (tester) async {
      await pumpShell(tester);

      expect(kDrawerWidthRatio, 0.78, reason: '用户 2026-11-28 决策');
      expect(kDrawer, closeTo(312, 0.001), reason: '400dp 屏 → 312dp');

      expect(drawerFinder, findsOneWidget);
      expect(tester.getSize(drawerFinder).width, closeTo(kDrawer, 0.001));

      // 内容宽度与抽屉同源：不再是被 Drawer 包住却只有 280 的那一块。
      expect(tester.getSize(find.byType(DshSidebar, skipOffstage: false)).width, closeTo(kDrawer, 0.001));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('宽屏按同一比例（不是固定 280/320）', (tester) async {
      await pumpShell(tester, size: const Size(1000, 800));

      expect(tester.getSize(drawerFinder).width, closeTo(780, 0.001));
      expect(tester.getSize(find.byType(DshSidebar, skipOffstage: false)).width, closeTo(780, 0.001));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('drawerWidthFor 随屏宽线性变化', (tester) async {
      late double width;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              width = drawerWidthFor(context);
              return const SizedBox();
            },
          ),
        ),
      );
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              width = drawerWidthFor(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(width, closeTo(360 * 0.78, 0.001));
    });
  });

  group('40% 触发区保持不变', () {
    testWidgets('触发区 = 屏宽 × 40%', (tester) async {
      tester.view.physicalSize = const Size(kWidth, kHeight);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late double zone;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) {
              zone = drawerEdgeDragWidthFor(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(kDrawerEdgeDragRatio, 0.4);
      expect(zone, closeTo(kWidth * 0.4, 0.01));
    });
  });

  group('手势判定（照 dsh-Go）', () {
    testWidgets('横向 8dp 才表态：走了 5dp 抽屉还不动，越过 8dp 才开始跟手', (tester) async {
      await pumpShell(tester);
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '初始全关');

      final TestGesture gesture = await tester.startGesture(const Offset(5, kHeight / 2));
      // 5dp：小于 8dp 的判定距离，识别器必须保持沉默。
      await gesture.moveBy(const Offset(5, 0), timeStamp: const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '5dp 不该开抽屉');

      // 再走 4dp（累计 9dp）：越过阈值，slop 期间攒的位移也要补上。
      await gesture.moveBy(const Offset(4, 0), timeStamp: const Duration(milliseconds: 32));
      await tester.pump(const Duration(milliseconds: 16));
      expect(drawerLeft(tester), greaterThan(-kDrawer), reason: '越过 8dp 应开始跟手');
      expect(drawerLeft(tester), closeTo(-kDrawer + 9, 0.5), reason: 'slop 期间 9dp 不能丢');

      await gesture.up(timeStamp: const Duration(milliseconds: 48));
      await tester.pump(kDrawerMotion);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('竖向位移超 kTouchSlop 立刻让位：抽屉不动', (tester) async {
      await pumpShell(tester);

      final TestGesture gesture = await tester.startGesture(const Offset(5, kHeight / 2));
      // 竖向为主：每步 (3, 7)，累计到 (9, 21) 时竖向已过 kTouchSlop(18) 且
      // 明显大于横向 —— 此时必须 reject，哪怕横向也已经越过 8dp。
      for (int i = 0; i < 3; i++) {
        await gesture.moveBy(
          const Offset(3, 7),
          timeStamp: Duration(milliseconds: 16 * (i + 1)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '滚列表不该被误判成开抽屉');

      await gesture.up(timeStamp: const Duration(milliseconds: 96));
      await tester.pump(kDrawerMotion);
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('抽屉关着时向左滑 reject：抽屉不动，手势留给聊天区', (tester) async {
      await pumpShell(tester);

      final TestGesture gesture = await tester.startGesture(const Offset(150, kHeight / 2));
      await gesture.moveBy(const Offset(-40, 0), timeStamp: const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001));

      await gesture.up(timeStamp: const Duration(milliseconds: 32));
      await tester.pump(kDrawerMotion);
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '左滑不能拉开抽屉');

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('40% 之外（右侧 60%）起手完全不参与手势：完全不追踪', (tester) async {
      await pumpShell(tester);

      // 从 60% 处（240dp）右滑 200dp：超出 40% 触发区（160dp），应完全不响应。
      await swipeRight(tester, dx: 200, startX: kWidth * 0.6);
      await tester.pump(kDrawerMotion);
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '右侧 60% 不拉抽屉');

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('拖过一半松手落到全开；再左滑推回', (tester) async {
      await pumpShell(tester);

      await openDrawer(tester);
      expect(drawerLeft(tester), closeTo(0, 0.001), reason: '拖过半程应全开');

      // 打开态：同一根手指左滑推回，且不受 40% 触发区限制（从屏幕中间起手）。
      final TestGesture gesture = await tester.startGesture(const Offset(kWidth / 2, kHeight / 2));
      for (int i = 0; i < 20; i++) {
        await gesture.moveBy(
          const Offset(-20, 0),
          timeStamp: Duration(milliseconds: 16 * (i + 1)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        // 跟手：拖动过程中抽屉位置应随手指连续左移（不是等松手才跳）。
        if (i == 4) {
          expect(drawerLeft(tester), lessThan(0), reason: '拖动中抽屉应已开始跟手');
        }
      }
      await gesture.up(timeStamp: const Duration(milliseconds: 400));
      await tester.pump(kDrawerMotion);
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '左滑推回应全关');

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('跳转类点击后立即收回（250ms）', () {
    testWidgets('activeSessionProvider 变化 → 抽屉 250ms 收回', (tester) async {
      final container = await pumpShell(tester);

      await openDrawer(tester);
      expect(drawerLeft(tester), closeTo(0, 0.001));

      container.read(activeSessionProvider.notifier).state = 'session-42';
      await tester.pump();
      await tester.pump();

      // 关到一半：还在动，位置在 [-kDrawer, 0] 之间。
      await tester.pump(const Duration(milliseconds: 120));
      final double midway = drawerLeft(tester);
      expect(midway, lessThan(0), reason: '120ms 时应已在收回');
      expect(midway, greaterThan(-kDrawer), reason: '120ms 时还没收完');

      // 200ms：仍在收（easeOutCubic 走完 99%，还差约 2.5dp）。
      await tester.pump(const Duration(milliseconds: 80));
      expect(drawerLeft(tester), greaterThan(-kDrawer + 1), reason: '200ms 时未收完');

      // 250ms：收完。这条同时挡住两个回归：
      //   * 用 `Scaffold.drawer` 的 `DrawerController.close()`（弹簧仿真，时长不可控）；
      //   * 用默认 `kDrawerOpenDuration` / 300ms 这类别的值。
      await tester.pump(const Duration(milliseconds: 50));
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '250ms 正好收完');
      expect(kDrawerMotion, const Duration(milliseconds: 250));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('抽屉关着时 activeSessionProvider 变化不报错、不误开', (tester) async {
      final container = await pumpShell(tester);

      container.read(activeSessionProvider.notifier).state = 'session-1';
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001));

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('遮罩与返回键', () {
    testWidgets('遮罩只铺抽屉右侧 22%，点它就收抽屉', (tester) async {
      await pumpShell(tester);
      await openDrawer(tester);
      expect(drawerLeft(tester), closeTo(0, 0.001));

      // 抽屉右侧仍能从聊天区看到（遮罩是半透明），点一下收回。
      await tester.tapAt(const Offset(kWidth - 20, kHeight / 2));
      await tester.pump();
      await tester.pump(kDrawerMotion);
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('抽屉开着时返回键先收抽屉（PopScope 不放行）', (tester) async {
      await pumpShell(tester);
      await openDrawer(tester);

      final Iterable<PopScope<Object?>> scopes =
          tester.widgetList<PopScope<Object?>>(find.byWidgetPredicate((Widget w) => w is PopScope<Object?>));
      expect(scopes, isNotEmpty, reason: '壳需要 PopScope 拦返回键');
      expect(scopes.first.canPop, isFalse, reason: '开着时不能直接退出');

      await tester.pumpWidget(const SizedBox());
    });
  });

  group('B2 遮罩跟随抽屉（明暗线不固定）', () {
    /// 遮罩当前的左边界（= 抽屉右缘）。
    double maskLeft(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(kDrawerMaskKey)).dx;

    testWidgets('遮罩左边界 = 抽屉右缘，且随动画值移动（120ms 时 ≈ width×0.5）', (tester) async {
      final container = await pumpShell(tester);

      // 全关：抽屉右缘 0 → 遮罩左边界 = 0 - radius（U1 的圆角让位）。
      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001));
      expect(
        maskLeft(tester),
        closeTo(-kDrawerRadius, 0.001),
        reason: 'progress=0 时右缘在 0，遮罩再让出圆角半径',
      );

      // 全开：抽屉右缘 = 抽屉宽 → 遮罩左边界 = 抽屉宽 - radius。
      await openDrawer(tester);
      expect(drawerLeft(tester), closeTo(0, 0.001));
      expect(maskLeft(tester), closeTo(kDrawer - kDrawerRadius, 0.001),
          reason: 'U1：遮罩左边界 = 抽屉右缘 - 圆角半径（圆角处露出遮罩，不漏直角）');

      // 收起过程中：遮罩必须跟着动。easeOutCubic 下 120ms 已走 ~87%，
      // 抽屉右缘落在 (0, kDrawer) 之间、并贴近 kDrawer —— 关键是**不等于终态**。
      container.read(activeSessionProvider.notifier).state = 'session-42';
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));

      final double drawerRight = drawerLeft(tester) + kDrawer;
      expect(drawerRight, lessThan(kDrawer), reason: '120ms 时抽屉还没收完');
      expect(drawerRight, greaterThan(0), reason: '120ms 时抽屉还没收到底');
      // 核心断言：明暗线随抽屉移动 —— 遮罩左边界 == 抽屉右缘 - 圆角半径。
      expect(maskLeft(tester), closeTo(drawerRight - kDrawerRadius, 0.001),
          reason: 'B2：遮罩曾固定为 width，不跟抽屉走；U1 再让出圆角半径');
      // 回归：不能还是「固定在抽屉最后打开的位置」那个旧值。
      expect(maskLeft(tester), isNot(closeTo(kDrawer, 0.001)),
          reason: '明暗线不能钉死在 78% 屏宽处');

      await tester.pump(kDrawerMotion);
      expect(maskLeft(tester), closeTo(-kDrawerRadius, 0.001));

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('拖动跟手时遮罩同步（半程 ≈ width×0.5 附近）', (tester) async {
      await pumpShell(tester);

      // 拖到约半程后停手（不松），此时 progress ≈ 0.5。
      final double half = kDrawer / 2;
      final TestGesture gesture = await tester.startGesture(const Offset(5, kHeight / 2));
      double moved = 0;
      int step = 0;
      while (moved < half) {
        final double delta = (half - moved) > 10 ? 10 : (half - moved);
        step += 1;
        await gesture.moveBy(Offset(delta, 0), timeStamp: Duration(milliseconds: 16 * step));
        moved += delta;
        await tester.pump(const Duration(milliseconds: 16));
      }

      final double drawerRight = drawerLeft(tester) + kDrawer;
      expect(drawerRight, closeTo(half, 20), reason: '拖到约半程');
      expect(maskLeft(tester), closeTo(drawerRight - kDrawerRadius, 0.001),
          reason: '拖动中明暗线贴住抽屉右缘（让出圆角）');

      await gesture.up(timeStamp: const Duration(milliseconds: 400));
      await tester.pump(kDrawerMotion);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('工具区入口跳转（决策 #5 / B3 / F2）', () {
    testWidgets('F2：不查注册表也能跳 —— 点「插件市场」照样下发 dsh-market', (tester) async {
      final controller = installFakeWebViewPlatform();
      controller.onJs = (String js) => js.contains('var panelId = ') ? true : '';
      // 注册表里根本没有 dsh-market（stock Host 的静态表只有两项）——
      // F2 之前这里会被 U3 拦成「未安装」提示。
      await pumpShell(tester);
      await openDrawer(tester);

      await tester.tap(find.text('插件市场'));
      await tester.pump();
      await tester.pump(kDrawerMotion);

      expect(
        controller.jsCalls.where((String js) => js.contains('var panelId = "dsh-market"')),
        isNotEmpty,
        reason: 'F2：不判定，直接交给 buildPanelOpenScript 去点',
      );
      expect(find.textContaining('未安装'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('F2：点「记忆系统」→ 下发 mnemon（同样不看注册表）', (tester) async {
      final controller = installFakeWebViewPlatform();
      controller.onJs = (String js) => js.contains('var panelId = ') ? true : '';
      await pumpShell(tester);
      await openDrawer(tester);

      await tester.tap(find.text('记忆系统'));
      await tester.pump();
      await tester.pump(kDrawerMotion);

      expect(
        controller.jsCalls.where((String js) => js.contains('var panelId = "mnemon"')),
        isNotEmpty,
      );
      expect(find.byType(SnackBar), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('F2 + F5：脚本返回 false → 底部弹层提示「未能打开」并带具体原因', (tester) async {
      final controller = installFakeWebViewPlatform();
      // 默认 onJs 给空串 → _jsTruthy 为 false。
      await pumpShell(tester);
      await openDrawer(tester);

      await tester.tap(find.text('插件市场'));
      await tester.pump();
      await tester.pump(kDrawerMotion);
      await tester.pump();

      // F5：所有提示统一走底部弹层（不再是 SnackBar）。
      expect(find.byType(SnackBar), findsNothing, reason: 'F5：提示改弹层');
      final panel = find.byType(DshBottomSheetPanel);
      expect(panel, findsOneWidget);
      expect(
        find.descendant(of: panel, matching: find.text(kPanelOpenFailedTitle)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: panel,
          matching: find.text('「插件市场」未能打开，请确认已在 DSH 中安装并启用该插件'),
        ),
        findsOneWidget,
      );
      // 单按钮「确认」。
      expect(find.text(kDshSheetConfirmLabel), findsOneWidget);
      expect(controller.jsCalls.where((String js) => js.contains('var panelId = ')), isNotEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('品牌行「收起面板」按钮 → 收抽屉', (tester) async {
      await pumpShell(tester);
      await openDrawer(tester);
      expect(drawerLeft(tester), closeTo(0, 0.001));

      await tester.tap(find.byKey(BrandRow.toggleKey));
      await tester.pump();
      await tester.pump(kDrawerMotion);

      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001));

      await tester.pumpWidget(const SizedBox());
    });
  });

  // ── U1：抽屉右侧大 R 角 ─────────────────────────────────────────────────
  group('U1 抽屉大 R 角（28，只有右侧两角）', () {
    testWidgets('Drawer 的 shape 是「右侧 28 / 左侧 0」，不是零圆角的空 shape', (tester) async {
      await pumpShell(tester);
      final Drawer drawer = tester.widget<Drawer>(drawerFinder);
      expect(drawer.shape, isA<RoundedRectangleBorder>());
      final RoundedRectangleBorder shape = drawer.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.horizontal(right: const Radius.circular(kDrawerRadius)));
      // 根因回归：旧的 `RoundedRectangleBorder()` 半径是 0（= 直角硬裁）。
      expect(shape.borderRadius, isNot(const BorderRadius.all(Radius.zero)));
      // 左侧贴屏幕边，必须直角。
      expect((shape.borderRadius as BorderRadius).topLeft, Radius.zero);
      expect((shape.borderRadius as BorderRadius).bottomLeft, Radius.zero);
      expect(kDrawerRadius, 28, reason: '用户 2026-11-29 决策：radius = 28');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('DshSidebar 自己的 Material 用同一套右侧圆角', (tester) async {
      await pumpShell(tester);
      await openDrawer(tester);
      final DshSidebar sidebar = tester.widget<DshSidebar>(
        find.byType(DshSidebar, skipOffstage: false),
      );
      expect(sidebar.radius, kDrawerRadius);

      final Material material = tester.widget<Material>(
        find.descendant(
          of: find.byType(DshSidebar, skipOffstage: false),
          matching: find.byType(Material, skipOffstage: false),
          skipOffstage: false,
        ).first,
      );
      expect(material.borderRadius, BorderRadius.horizontal(right: Radius.circular(kDrawerRadius)));
      expect(material.clipBehavior, Clip.antiAlias);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('明暗线适配 R 角：遮罩左边界 = 抽屉右缘 - radius', (tester) async {
      await pumpShell(tester);
      await openDrawer(tester);
      final double drawerRight = drawerLeft(tester) + kDrawer;
      final double maskLeft = tester.getTopLeft(find.byKey(kDrawerMaskKey)).dx;
      // U1：抽屉右缘是圆角、遮罩是直边。遮罩必须从圆角**起始处**开始，
      // 多出的 28dp 落在抽屉本体下面被盖住，只有透明圆角区吃到遮罩。
      expect(maskLeft, closeTo(drawerRight - kDrawerRadius, 0.001));
      expect(drawerRight - maskLeft, closeTo(kDrawerRadius, 0.001),
          reason: '让位量必须正好等于圆角半径');
      await tester.pumpWidget(const SizedBox());
    });
  });

  // ── U4：全 App SnackBar 白底黑字 ────────────────────────────────────────
  group('U4 提示条白底黑字', () {
    testWidgets('壳层用 SnackBarTheme 包住 Scaffold，且主题是白底黑字', (tester) async {
      await pumpShell(tester);
      final SnackBarTheme theme = tester.widget<SnackBarTheme>(find.byType(SnackBarTheme).first);
      expect(theme.data.backgroundColor, Colors.white);
      expect(theme.data.contentTextStyle?.color, Colors.black);
      expect(kDswSnackBarTheme.backgroundColor, Colors.white);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('showDshSnackBar 弹出来的就是白底黑字（不依赖主题）', (tester) async {
      await pumpShell(tester);
      final BuildContext context = tester.element(find.byType(ShellScaffold));
      showDshSnackBar(context, '测试提示');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final SnackBar bar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.backgroundColor, Colors.white);
      final Text text = tester.widget<Text>(find.text('测试提示'));
      expect(text.style?.color, Colors.black);
      await tester.pumpWidget(const SizedBox());
    });
  });

  // ── B4：会话被 removed 后 App 侧同步 ────────────────────────────────────
  group('B4 active session 被 removed 后清空', () {
    /// 用一条可控的流替换 `workspacesProvider`（模拟 `api-session/removed`）。
    Future<(ProviderContainer, StreamController<List<WorkspaceSummary>>)> pumpB4(
      WidgetTester tester,
    ) async {
      final StreamController<List<WorkspaceSummary>> stream =
          StreamController<List<WorkspaceSummary>>.broadcast();
      addTearDown(stream.close);
      final container = await pumpShell(tester, workspacesStream: stream.stream);
      return (container, stream);
    }

    testWidgets('activeSessionProvider 指向的 id 不在工作区树里 → 置 null', (tester) async {
      final (ProviderContainer container, StreamController<List<WorkspaceSummary>> stream) =
          await pumpB4(tester);

      container.read(activeSessionProvider.notifier).state = 's-2';
      await tester.pump();

      // 先给一份含 s-2 的树，确认不被误清。
      stream.add(<WorkspaceSummary>[
        workspaceOf('ws-1', '工作区 A', <SessionSummary>[sessionOf('s-1'), sessionOf('s-2')]),
      ]);
      await tester.pump();
      await tester.pump();
      expect(container.read(activeSessionProvider), 's-2');

      // 官方 `api-session/removed` 后，树里只剩 s-1。
      stream.add(<WorkspaceSummary>[
        workspaceOf('ws-1', '工作区 A', <SessionSummary>[sessionOf('s-1')]),
      ]);
      await tester.pump();
      await tester.pump();

      expect(container.read(activeSessionProvider), isNull, reason: 'B4：被 removed 的会话必须清空');
      expect(container.read(chatSessionProvider), isNull, reason: 'B4：聊天层也要同步成 null');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('会话还在树里时不会被误清（loading 态也不清）', (tester) async {
      final (ProviderContainer container, StreamController<List<WorkspaceSummary>> stream) =
          await pumpB4(tester);

      container.read(activeSessionProvider.notifier).state = 's-1';
      await tester.pump();

      stream.add(<WorkspaceSummary>[
        workspaceOf('ws-1', '工作区 A', <SessionSummary>[sessionOf('s-1')]),
      ]);
      await tester.pump();
      await tester.pump();
      expect(container.read(activeSessionProvider), 's-1');
      await tester.pumpWidget(const SizedBox());
    });
  });

  // ── B5：三层返回 ────────────────────────────────────────────────────────
  group('B5 系统返回三层', () {
    Iterable<PopScope<Object?>> popScopes(WidgetTester tester) =>
        tester.widgetList<PopScope<Object?>>(
          find.byWidgetPredicate((Widget w) => w is PopScope<Object?>),
        );

    testWidgets('第①层：抽屉开着 → canPop=false，返回只收抽屉', (tester) async {
      await pumpShell(tester);
      await openDrawer(tester);
      expect(popScopes(tester).first.canPop, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(kDrawerMotion);

      expect(drawerLeft(tester), closeTo(-kDrawer, 0.001), reason: '返回 = 收抽屉');
      expect(popScopes(tester).first.canPop, isFalse, reason: '0.2.2：始终拦截，收完抽屉后再返回弹退出确认');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('第②层：面板开着（抽屉关）→ canPop=false，返回发「点会话行」的关面板脚本', (tester) async {
      final controller = installFakeWebViewPlatform();
      controller.onJs = (String js) {
        // 打开面板脚本返回 true（点到了入口）。
        if (js.contains('var panelId = ')) return true;
        // B5 的 DOM 探针：面板态。
        if (js.contains('data-global-panel')) return 1;
        return 1;
      };
      await pumpShell(tester);
      await openDrawer(tester);

      await tester.tap(find.text('插件'));
      await tester.pump();
      await tester.pump(kDrawerMotion);
      // 让 _openPanel 的 await 链（runJavaScriptReturningResult + setState）跑完。
      await tester.pump();
      await tester.pump();

      expect(popScopes(tester).first.canPop, isFalse, reason: '面板态不能直接退出');

      controller.jsCalls.clear();
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump();

      expect(
        controller.jsCalls.where((String js) => js.contains('data-row-key^="session:"')),
        isNotEmpty,
        reason: 'B5：关面板 = 点会话行（官方 replaceMain(reveal) → selectPanel(null)）',
      );
      expect(popScopes(tester).first.canPop, isFalse, reason: '0.2.2：始终拦截，关完面板后再返回弹退出确认');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('第④层：抽屉关且无面板 → canPop=false，弹退出确认', (tester) async {
      await pumpShell(tester);
      expect(popScopes(tester).first.canPop, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      // 0.2.2：应弹「退出应用？」底部弹层（取消 / 退出）。
      expect(find.text(kExitAppTitle), findsOneWidget);
      expect(find.text(kExitAppCancel), findsOneWidget);
      expect(find.text(kExitAppConfirm), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
