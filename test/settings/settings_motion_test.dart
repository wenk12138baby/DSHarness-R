/// M1–M4：设置页一级页的动效与字标改造。
///
/// 每个 group 对应一个需求条目：
///
/// - M1 字标替换搜索框（含浅 / 深色上色差异）；
/// - M2 大标题 + 吸顶标题的滚动渐显 / 渐隐；
/// - M3 到顶 / 到底仍可滑（BouncingScrollPhysics）；
/// - M4 iOS 式右滑转场挂在 `MaterialApp.pageTransitionsTheme` 上。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/main.dart';
import 'package:deepseek_harness_r/settings/about/about_page.dart'
    show appVersionProvider;
import 'package:deepseek_harness_r/settings/settings_page.dart';
import 'package:deepseek_harness_r/settings/widgets/app_motion.dart';
import 'package:deepseek_harness_r/settings/widgets/harness_wordmark.dart';
import 'package:deepseek_harness_r/settings/widgets/page_transitions.dart';
import 'package:deepseek_harness_r/settings/widgets/scroll_edge_fade.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import 'support/test_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        // 首页不该读 settings/describe。
        settingsDescriptionProvider.overrideWith((ref) async => throw UnimplementedError()),
        appVersionProvider.overrideWith((ref) async => '0.1.20'),
      ],
    );
    addTearDown(container.dispose);
  });

  Widget pageWith(Brightness brightness) => UncontrolledProviderScope(
    container: container,
    child: MaterialApp(theme: buildDswTheme(brightness), home: const SettingsPage()),
  );

  Future<void> pumpPage(WidgetTester tester, [Brightness? brightness]) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(pageWith(brightness ?? Brightness.light));
    await tester.pumpAndSettle();
  }

  /// 读字标 painter 的墨层色。
  Color wordmarkInk(WidgetTester tester) {
    final CustomPaint paint = tester.widget<CustomPaint>(
      find.descendant(of: find.byType(HarnessWordmark), matching: find.byType(CustomPaint)).first,
    );
    return (paint.painter! as HarnessWordmarkPainter).inkColor;
  }

  /// 居中标题外面那层 [Opacity] 的实际透明度。
  double smallTitleOpacity(WidgetTester tester) {
    final opacity = tester.widget<Opacity>(
      find
          .ancestor(of: find.byKey(kSettingsSmallTitleKey), matching: find.byType(Opacity))
          .first,
    );
    return opacity.opacity;
  }

  /// 矮屏（390×600）：内容明显高于视口，滚动量足够走完渐显 / 渐隐整段插值。
  void useShortScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(390 * 3, 600 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// 当前滚动位置（确定性驱动用，避免拖动的回弹把断言带偏）。
  ScrollPosition scrollPosition(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      )
      .position;

  /// 大标题外面那层 [Opacity] 的实际透明度。
  ///
  /// 滚得足够远时 sliver 会把大标题整个回收（不在树上），那也算「完全淡出」，
  /// 返回 0 而不是抛异常。
  double largeTitleOpacity(WidgetTester tester) {
    final finder = find.ancestor(
      of: find.byKey(kSettingsLargeTitleKey),
      matching: find.byType(Opacity),
    );
    if (finder.evaluate().isEmpty) return 0;
    return tester.widget<Opacity>(finder.first).opacity;
  }

  // ── M1 字标 ─────────────────────────────────────────────────────────────

  group('M1 字标替换搜索框', () {
    testWidgets('字标在、TextField 与「搜索设置项」都不在', (tester) async {
      await pumpPage(tester);

      expect(find.byType(HarnessWordmark), findsOneWidget);
      expect(find.text('搜索设置项'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(EditableText), findsNothing);
    });

    testWidgets('浅色：墨层原件黑 #111111，反白层原件 #F9FAFB', (tester) async {
      await pumpPage(tester, Brightness.light);

      final CustomPaint paint = tester.widget<CustomPaint>(
        find.descendant(of: find.byType(HarnessWordmark), matching: find.byType(CustomPaint)).first,
      );
      final painter = paint.painter! as HarnessWordmarkPainter;
      expect(painter.inkColor, kHarnessWordmarkInk);
      expect(painter.inkColor, const Color(0xFF111111));
      expect(painter.onInkColor, kHarnessWordmarkOnInk);
      expect(painter.onInkColor, const Color(0xFFF9FAFB));
    });

    testWidgets('深色：墨层换成令牌主文字色，与浅色不同（颜色跟随主题）', (tester) async {
      await pumpPage(tester, Brightness.dark);

      final Color ink = wordmarkInk(tester);
      final dark = const DswDarkTokens();
      expect(ink, dark.textPrimary, reason: '深色字标 = t.textPrimary');
      expect(ink, isNot(kHarnessWordmarkInk), reason: '不能还是浅色的原件黑');

      final CustomPaint paint = tester.widget<CustomPaint>(
        find.descendant(of: find.byType(HarnessWordmark), matching: find.byType(CustomPaint)).first,
      );
      final painter = paint.painter! as HarnessWordmarkPainter;
      expect(painter.onInkColor, dark.bgPrimary, reason: '胶囊底反白字取背景色，镜像浅色');
    });

    testWidgets('尺寸按 187×24 等比，且在 16 边距的内容区里', (tester) async {
      await pumpPage(tester);

      final size = tester.getSize(find.byType(HarnessWordmark));
      expect(size.width / size.height, moreOrLessEquals(kHarnessWordmarkAspectRatio, epsilon: 0.01));
      // 预览站 `.brand-logo{height:26px}`：等比放大到高 26（宽 202.67），
      // 不是原件 187 宽；仍须放得进 390 屏的内容区（358）。
      expect(size.height, moreOrLessEquals(SettingsHomeMetrics.wordmarkHeight, epsilon: 0.5));
      expect(size.width, lessThanOrEqualTo(390.0 - 2 * DswTokens.space16 + 0.5));
      // 预览站 `.brand{align-items:center}`：水平居中。
      expect(tester.getCenter(find.byType(HarnessWordmark)).dx, moreOrLessEquals(390 / 2, epsilon: 1));
    });

    test('path 常量能构建（不依赖 SVG 文件与 pubspec assets）', () {
      final ink = harnessWordmarkInkPath();
      final onInk = harnessWordmarkOnInkPath();
      expect(ink.getBounds().isEmpty, isFalse);
      expect(onInk.getBounds().isEmpty, isFalse);
      // 原件 viewBox 是 187×24，两条路径的包围盒都应落在这个范围里。
      for (final bounds in [ink.getBounds(), onInk.getBounds()]) {
        expect(bounds.left, greaterThanOrEqualTo(-1));
        expect(bounds.right, lessThanOrEqualTo(kHarnessWordmarkViewBoxWidth + 1));
        expect(bounds.bottom, lessThanOrEqualTo(kHarnessWordmarkViewBoxHeight + 1));
      }
    });
  });

  // ── M2 大标题渐显 / 渐隐 ─────────────────────────────────────────────────

  group('M2 大标题 + 吸顶标题渐显', () {
    testWidgets('初始：大标题可见、居中标题透明', (tester) async {
      await pumpPage(tester);

      expect(find.byKey(kSettingsLargeTitleKey), findsOneWidget);
      expect(largeTitleOpacity(tester), 1.0, reason: '顶部时大标题全显');
      expect(smallTitleOpacity(tester), 0.0, reason: '顶部时居中标题不可见');
    });

    testWidgets('上滑后：居中标题 opacity > 0，大标题被盖住（opacity 降低）', (tester) async {
      await pumpPage(tester);

      final before = largeTitleOpacity(tester);
      scrollPosition(tester).jumpTo(320);
      await tester.pumpAndSettle();

      expect(smallTitleOpacity(tester), greaterThan(0), reason: 'M2：上滑后居中标题渐显');
      expect(largeTitleOpacity(tester), lessThan(before), reason: 'M2：大标题在淡出');
      // 大标题已经滚出吸顶栏底下：可能仍在树里（位置在吸顶栏上方），
      // 也可能被滚动骨架回收（懒构建）——两种都表示「被盖住」。
      final largeTitle = find.byKey(kSettingsLargeTitleKey);
      if (largeTitle.evaluate().isNotEmpty) {
        expect(
          tester.getTopLeft(largeTitle).dy,
          lessThan(SettingsHomeMetrics.topBarHeight),
          reason: 'M2：大标题被内容盖住',
        );
      }
    });

    testWidgets('继续上滑到顶：居中标题完全显示', (tester) async {
      // 矮屏：标准高度下设置页内容刚好一屏，滚不出足够行程。
      useShortScreen(tester);
      await tester.pumpWidget(pageWith(Brightness.light));
      await tester.pumpAndSettle();

      final position = scrollPosition(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(smallTitleOpacity(tester), 1.0);
      expect(largeTitleOpacity(tester), 0.0);
    });

    testWidgets('下拉回来：居中标题渐隐、大标题渐显（可逆）', (tester) async {
      useShortScreen(tester);
      await tester.pumpWidget(pageWith(Brightness.light));
      await tester.pumpAndSettle();

      final position = scrollPosition(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(smallTitleOpacity(tester), 1.0);

      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(smallTitleOpacity(tester), 0.0, reason: 'M2：拉回顶部后居中标题淡出');
      expect(largeTitleOpacity(tester), 1.0);
    });

    test('插值函数照抄 dsh-Go：大标题过 40% 后 20dp 内到全显', () {
      const hero = 100.0;
      expect(SettingsHomeTopBar.titleOpacity(0, hero), 0.0);
      expect(SettingsHomeTopBar.titleOpacity(hero * 0.4, hero), 0.0);
      expect(SettingsHomeTopBar.titleOpacity(hero * 0.4 + 10, hero), moreOrLessEquals(0.5));
      expect(SettingsHomeTopBar.titleOpacity(hero * 0.4 + 20, hero), 1.0);
      expect(SettingsHomeTopBar.titleOpacity(900, hero), 1.0, reason: '上限夹到 1');
    });

    testWidgets('保留 ‹ 返回按钮 44×44', (tester) async {
      await pumpPage(tester);

      expect(find.bySemanticsLabel('返回'), findsOneWidget);
      final box = find
          .ancestor(of: find.bySemanticsLabel('返回'), matching: find.byType(SizedBox))
          .first;
      expect(tester.getSize(box), const Size(44, 44));
    });
  });

  // ── M3 到顶 / 到底仍可滑 ─────────────────────────────────────────────────

  group('M3 回弹物理 + 边缘渐隐', () {
    testWidgets('滚动件用 BouncingScrollPhysics（含 always-scrollable 父级）', (tester) async {
      await pumpPage(tester);

      final scrollable = tester.widget<Scrollable>(
        find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      final physics = scrollable.physics;
      expect(physics, isA<BouncingScrollPhysics>(), reason: 'M3：iOS 式弹性回弹');
      expect((physics! as BouncingScrollPhysics).parent, isA<AlwaysScrollableScrollPhysics>());
      // 与公开常量同源。
      expect(SettingsHomeScrollView.physics, isA<BouncingScrollPhysics>());
    });

    testWidgets('到顶继续下拉：不抛异常，回弹后回到 0', (tester) async {
      await pumpPage(tester);

      final position = tester
          .state<ScrollableState>(
            find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
          )
          .position;
      expect(position.pixels, 0);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
      await tester.pump();
      // 拉过头时 overscroll 为负（BouncingScrollPhysics 的橡皮筋），不抛异常。
      expect(position.pixels, lessThanOrEqualTo(0.01));
      await tester.pumpAndSettle();
      expect(position.pixels, 0);
    });

    testWidgets('到底继续上滑：不抛异常，回弹后停在 maxScrollExtent', (tester) async {
      await pumpPage(tester);

      final position = tester
          .state<ScrollableState>(
            find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
          )
          .position;

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(position.pixels, moreOrLessEquals(position.maxScrollExtent, epsilon: 0.5));

      // 到底再继续上滑：越过 max 一点（弹簧），随后回弹。
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await tester.pump();
      expect(position.pixels, greaterThanOrEqualTo(position.maxScrollExtent - 0.5));
      await tester.pumpAndSettle();
      expect(position.pixels, moreOrLessEquals(position.maxScrollExtent, epsilon: 0.5));
    });

    testWidgets('底边渐隐在树上（ScrollEdgeFade），滚动时边缘会羽化', (tester) async {
      await pumpPage(tester);

      expect(find.byType(ScrollEdgeFade), findsOneWidget);
      // 顶部时上方没有内容可滚 → 顶边不暗（我们用 top: false）。
      expect(
        tester.widget<ScrollEdgeFade>(find.byType(ScrollEdgeFade)).top,
        isFalse,
      );
    });
  });

  // ── M4 iOS 式右滑转场 ────────────────────────────────────────────────────

  group('M4 二级页从右侧滑入', () {
    test('AppMotion 数值与 dsh-Go 同档（0.1.10 起 push 360ms）', () {
      // 0.1.10 起 300ms → 360ms（+20%，dsh-Go pushFluid 档）。
      expect(AppMotion.push, const Duration(milliseconds: 360));
      expect(AppMotion.quick, const Duration(milliseconds: 160));
      expect(AppMotion.glide, const Cubic(0.32, 0.72, 0.0, 1.0));
      expect(AppMotion.std, const Cubic(0.2, 0, 0, 1));
    });

    test('主题表的每个平台都用 AppPageTransitionsBuilder', () {
      for (final platform in TargetPlatform.values) {
        expect(
          kDswPageTransitionsTheme.builders[platform],
          isA<AppPageTransitionsBuilder>(),
          reason: platform.name,
        );
      }
      // 时长 = AppMotion.push。
      expect(
        const AppPageTransitionsBuilder().transitionDuration,
        AppMotion.push,
      );
    });

    testWidgets('DshRApp 的 MaterialApp 挂了 pageTransitionsTheme', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer(
        overrides: [secretStoreProvider.overrideWithValue(InMemorySecretStore())],
      );
      addTearDown(c.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: c, child: const DshRApp()),
      );
      await tester.pump();

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      for (final theme in [app.theme!, app.darkTheme!]) {
        final builder = theme.pageTransitionsTheme.builders[TargetPlatform.android];
        expect(builder, isA<AppPageTransitionsBuilder>());
      }
      // 0.1.7 的 P2 builder 仍保留。
      expect(app.builder, isNotNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('推入时新页从右侧滑入，下层左移（iOS 式）', (tester) async {
      usePhoneScreen(tester);
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navKey,
            theme: buildDswTheme(Brightness.light).copyWith(
              pageTransitionsTheme: kDswPageTransitionsTheme,
            ),
            home: const Scaffold(body: Center(child: Text('首页'))),
          ),
        ),
      );

      navKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Center(child: Text('二级页'))),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      // 动画进行中：二级页整体被从右侧推入（x 偏移 > 0）。
      final slide = tester.widgetList<SlideTransition>(find.byType(SlideTransition));
      expect(slide, isNotEmpty, reason: 'M4：推入用 SlideTransition');
      expect(
        slide.any((s) => s.position.value.dx > 0),
        isTrue,
        reason: 'M4：新页从右侧（dx > 0）滑入',
      );
      // 下层也在位移（左移 1/4 的 Recede）。
      expect(
        slide.any((s) => s.position.value.dx < 0),
        isTrue,
        reason: 'M4：下层左移',
      );

      await tester.pumpAndSettle();
      expect(find.text('二级页'), findsOneWidget);
      // 落位后不再有位移。
      for (final s in tester.widgetList<SlideTransition>(find.byType(SlideTransition))) {
        expect(s.position.value.dx, moreOrLessEquals(0, epsilon: 0.001));
      }
    });

    testWidgets('转场不改各行的 onTap（点击仍会跳二级页）', (tester) async {
      await pumpPage(tester);

      final row = find.widgetWithText(SettingsHomeRow, '远程主机');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();

      // 0.1.9 起二级页全部接线：点「远程主机」应真的进 HostsPage，不再提示制作中。
      expect(find.textContaining(kSettingsComingSoonMessage), findsNothing);
      expect(find.byType(SettingsPage), findsNothing, reason: '已跳到二级页');
    });
  });
}
