/// S3：底部弹层（`showDshBottomSheet`）的规格与「退出登录」接线。
///
/// 对照 `设计语言.md` §7.6 与账号二级页预览站 `.sheet` 的 CSS；
/// V5（用户 2026-11-29 决策）在此之上**整体放大 25%**，数值集中在
/// `DshSheetMetrics`。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/settings/settings_page.dart';
import 'package:deepseek_harness_r/settings/widgets/dsh_bottom_sheet.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';

import 'support/test_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // F5 单例守卫是模块级状态：每条用例前复位，避免互相污染。
  setUp(resetDshBottomSheetGuard);
  tearDown(resetDshBottomSheetGuard);

  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(
      overrides: [
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        settingsDescriptionProvider.overrideWith((ref) async => throw UnimplementedError()),
      ],
    );
    addTearDown(container.dispose);
  });

  Widget app() => UncontrolledProviderScope(container: container, child: testApp(const SettingsPage()));

  Future<void> pumpPage(WidgetTester tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  Future<void> openLogoutSheet(WidgetTester tester) async {
    // M1/M2 + F4 之后首页变高（大标题 + 字标 + 行高 60），这一行在首屏之外；
    // `SliverList` 懒构建，所以要先滚动把它构建出来再 ensureVisible。
    final row = find.widgetWithText(SettingsHomeRow, '退出主机登录');
    await scrollUntilVisible(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  testWidgets('点「退出主机登录」弹的是底部弹层，不再是 AlertDialog', (tester) async {
    await pumpPage(tester);
    await openLogoutSheet(tester);

    expect(find.byType(DshBottomSheetPanel), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing, reason: 'S3：替换 Material AlertDialog');
  });

  // ── F5：提示统一走底部弹层 + 单例守卫 ────────────────────────────────────

  group('F5 提示弹层', () {
    testWidgets('showDshNoticeSheet：标题 + 说明 + 单按钮「确认」', (tester) async {
      await pumpPage(tester);

      unawaited(
        showDshNoticeSheet(
          tester.element(find.byType(SettingsPage)),
          title: '未能打开设置',
          description: '聊天页尚未就绪，请稍后重试',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DshBottomSheetPanel), findsOneWidget);
      expect(find.text('未能打开设置'), findsOneWidget);
      expect(find.text('聊天页尚未就绪，请稍后重试'), findsOneWidget);
      expect(find.text(kDshSheetConfirmLabel), findsOneWidget);
      // 只有一个按钮。
      expect(find.byType(DshSheetAction), findsNothing);
      expect(find.text(kLogoutCancelLabel), findsNothing);

      await tester.tap(find.text(kDshSheetConfirmLabel));
      await tester.pumpAndSettle();
      expect(find.byType(DshBottomSheetPanel), findsNothing);
      expect(dshBottomSheetShowing, isFalse, reason: '关掉后守卫要放开');
    });

    testWidgets('单例守卫：已有弹层时再调直接忽略（不会叠两层）', (tester) async {
      await pumpPage(tester);
      final ctx = tester.element(find.byType(SettingsPage));

      unawaited(showDshNoticeSheet(ctx, title: '第一个提示'));
      await tester.pumpAndSettle();
      expect(find.byType(DshBottomSheetPanel), findsOneWidget);
      expect(dshBottomSheetShowing, isTrue);

      // 第二次调用：立刻返回 null，不新建路由。
      final result = await showDshBottomSheet(
        ctx,
        title: '第二个提示',
        actions: const [DshSheetAction(label: '确认', value: true)],
      );
      expect(result, isNull, reason: 'F5：被守卫忽略');
      await tester.pumpAndSettle();
      expect(find.byType(DshBottomSheetPanel), findsOneWidget, reason: '只有一层');
      expect(find.text('第一个提示'), findsOneWidget);
      expect(find.text('第二个提示'), findsNothing);
    });

    testWidgets('守卫自愈：弹层被关掉后可以再弹', (tester) async {
      await pumpPage(tester);
      final ctx = tester.element(find.byType(SettingsPage));

      unawaited(showDshNoticeSheet(ctx, title: '第一次'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(kDshSheetConfirmLabel));
      await tester.pumpAndSettle();
      expect(dshBottomSheetShowing, isFalse);

      unawaited(showDshNoticeSheet(ctx, title: '第二次'));
      await tester.pumpAndSettle();
      expect(find.text('第二次'), findsOneWidget);
    });

    testWidgets('守卫不卡死：宿主 context 卸载后仍能弹新弹层', (tester) async {
      await pumpPage(tester);
      final oldCtx = tester.element(find.byType(SettingsPage));

      // 弹一个弹层，然后把整棵树换掉（模拟离开页面 / 宿主被拆）。
      unawaited(showDshNoticeSheet(oldCtx, title: '会被拆掉'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      // 守卫按 `context.mounted` 判断，树没了就自动放开。
      expect(dshBottomSheetShowing, isFalse, reason: 'F5：守卫必须自愈，否则全局永远弹不出提示');
    });

    test('所有「提示」入口都不再是 SnackBar（源码级约束）', () {
      // 说明：这里只做文本级检查，避免为了断言 UI 细节去逐个 pump 每个页面。
      // 真正的行为断言在下面各页面的用例里（如「保存失败」弹层）。
      final dir = Directory('lib/settings');
      final offenders = <String>[];
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final src = f.readAsStringSync();
        if (src.contains('showDshSnackBar(') && !f.path.endsWith('dsw_snackbar.dart')) {
          offenders.add(f.path);
        }
      }
      expect(offenders, isEmpty, reason: 'F5：lib/settings 下所有提示都改用底部弹层');
    });
  });

  group('§7.6 规格', () {
    testWidgets('面板：白底、圆角 20 仅上边、贴底', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      final panel = find.byType(DshBottomSheetPanel);
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: panel, matching: find.byType(DecoratedBox)).first,
      );
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.color, SettingsHomeMetrics.lightCardFill);
      expect(
        decoration.borderRadius,
        const BorderRadius.vertical(top: Radius.circular(20)),
        reason: '§7.6：圆角 20 仅上边',
      );
      // 贴底：面板底边 = 屏幕底边。
      expect(tester.getBottomLeft(panel).dy, tester.view.physicalSize.height / tester.view.devicePixelRatio);
    });

    testWidgets('抓手条 36×4、#E0E1E5、居中、下间距 20（V5）', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      final panel = find.byType(DshBottomSheetPanel);
      final grip = find
          .descendant(of: panel, matching: find.byType(Container))
          .evaluate()
          .map((e) => e.widget as Container)
          .firstWhere((c) => (c.constraints?.maxWidth ?? 0) == DshSheetMetrics.gripWidth);
      expect(grip.constraints!.maxWidth, 36);
      expect(grip.constraints!.maxHeight, 4);
      expect((grip.decoration! as BoxDecoration).color, SettingsHomeMetrics.sheetGrip);
      expect(
        (grip.margin! as EdgeInsets).bottom,
        20,
        reason: 'V5：抓手条下间距 14 → 20',
      );
    });

    testWidgets('标题 16/600 + 说明 13 灰', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      final title = tester.widget<Text>(find.text(kLogoutDialogTitle).last);
      expect(title.style!.fontSize, 16, reason: '§7.6：标题 16');
      expect(title.style!.fontWeight, FontWeight.w600);

      final desc = tester.widget<Text>(find.text(kLogoutDialogMessage));
      expect(desc.style!.fontSize, 13);
      expect(desc.style!.color, SettingsHomeMetrics.lightTextSecondary);
    });

    testWidgets('两个按钮：「取消」「退出」、56 高、圆角 10、等宽并排、间距 12', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      final cancel = find.byKey(const ValueKey<String>('dsh-sheet-action-$kLogoutCancelLabel'));
      final confirm = find.byKey(const ValueKey<String>('dsh-sheet-action-$kLogoutConfirmLabel'));
      expect(cancel, findsOneWidget);
      expect(confirm, findsOneWidget);

      final cancelSize = tester.getSize(cancel);
      final confirmSize = tester.getSize(confirm);
      expect(cancelSize.height, 56, reason: 'V5：按钮高 46 → 56');
      expect(confirmSize.height, 56);
      expect(cancelSize.width, moreOrLessEquals(confirmSize.width, epsilon: 0.01), reason: '§7.5：等宽');

      final gap =
          tester.getTopLeft(confirm).dx - tester.getTopRight(cancel).dx;
      expect(gap, moreOrLessEquals(12, epsilon: 0.01), reason: '§7.5：间距 12');

      // 次按钮样式：白底 + 1px #E3E4E8 描边 + 黑字。
      final buttonBox = tester.widget<Container>(
        find.descendant(of: confirm, matching: find.byType(Container)).first,
      );
      final border = (buttonBox.decoration! as BoxDecoration).border! as Border;
      expect(border.top.color, SettingsHomeMetrics.sheetButtonBorder);
      expect(border.top.width, 1);
      final confirmText = tester.widget<Text>(find.text(kLogoutConfirmLabel));
      expect(confirmText.style!.color, SettingsHomeMetrics.lightTextPrimary, reason: '§2：不用红');
    });

    testWidgets('遮罩 rgba(0,0,0,.28)', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      final barrier = tester.widget<ModalBarrier>(
        find.byType(ModalBarrier).last,
      );
      expect(barrier.color, SettingsHomeMetrics.sheetMask);
      expect(SettingsHomeMetrics.sheetMask, const Color(0x47000000));
    });
  });

  group('行为', () {
    testWidgets('点「取消」关闭弹层、不动 activeHost', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      await tester.tap(find.text(kLogoutCancelLabel));
      await tester.pumpAndSettle();

      expect(find.byType(DshBottomSheetPanel), findsNothing);
      expect(container.read(activeHostProvider), isNull);
    });

    testWidgets('点遮罩关闭弹层', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      await tester.tapAt(const Offset(200, 40)); // 面板之外
      await tester.pumpAndSettle();
      expect(find.byType(DshBottomSheetPanel), findsNothing);
    });

    testWidgets('点「退出」执行 clear()（清 activeHost）', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      await tester.tap(find.text(kLogoutConfirmLabel));
      await tester.pumpAndSettle();

      expect(container.read(activeHostProvider), isNull);
      expect(find.byType(DshBottomSheetPanel), findsNothing);
    });
  });

  group('V5：整体放大 25%（数值集中在 DshSheetMetrics）', () {
    test('常量取值与放大口径', () {
      // 按钮 46 → 56（用户直接点名）。
      expect(DshSheetMetrics.buttonHeight, 56);
      // 抓手条下间距 14 → 20。
      expect(DshSheetMetrics.gripBottomGap, 20);
      // 标题 / 说明 / 按钮三处间距各 +4。
      expect(DshSheetMetrics.titleDescriptionGap, 12, reason: '8 → 12');
      expect(DshSheetMetrics.descriptionButtonGap, 20, reason: '16 → 20');
      // 面板内边距同比 ×1.25（16→20 / 12→15 / 24→30）。
      expect(DshSheetMetrics.panelPaddingX, 20);
      expect(DshSheetMetrics.panelPaddingTop, 15);
      expect(DshSheetMetrics.panelPaddingBottom, 30);
      // 不变项：抓手条 36×4、圆角 10、按钮间距 12、标题 16、按钮字 15。
      expect(DshSheetMetrics.gripWidth, 36);
      expect(DshSheetMetrics.gripHeight, 4);
      expect(DshSheetMetrics.buttonRadius, 10);
      expect(DshSheetMetrics.buttonGap, 12);
      expect(DshSheetMetrics.titleFontSize, 16);
      expect(DshSheetMetrics.buttonFontSize, 15);
    });

    testWidgets('渲染实测：按钮 56、抓手下间距 20、说明与按钮间距 20', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      final confirm = find.byKey(const ValueKey<String>('dsh-sheet-action-$kLogoutConfirmLabel'));
      expect(tester.getSize(confirm).height, 56, reason: 'V5：按钮 56');

      final panel = find.byType(DshBottomSheetPanel);
      final grip = find
          .descendant(of: panel, matching: find.byType(Container))
          .evaluate()
          .map((e) => e.widget as Container)
          .firstWhere((c) => (c.constraints?.maxWidth ?? 0) == DshSheetMetrics.gripWidth);
      expect((grip.margin! as EdgeInsets).bottom, 20, reason: 'V5：抓手条下间距 20');

      // 说明底部 → 按钮顶部 = descriptionButtonGap。
      final descRect = tester.getRect(find.text(kLogoutDialogMessage));
      final confirmRect = tester.getRect(confirm);
      expect(
        confirmRect.top - descRect.bottom,
        moreOrLessEquals(DshSheetMetrics.descriptionButtonGap, epsilon: 0.01),
        reason: 'V5：说明与按钮间距 20',
      );
    });

    testWidgets('按钮仍等宽、间距 12（放大不改并排关系）', (tester) async {
      await pumpPage(tester);
      await openLogoutSheet(tester);

      final cancel = find.byKey(const ValueKey<String>('dsh-sheet-action-$kLogoutCancelLabel'));
      final confirm = find.byKey(const ValueKey<String>('dsh-sheet-action-$kLogoutConfirmLabel'));
      expect(
        tester.getSize(cancel).width,
        moreOrLessEquals(tester.getSize(confirm).width, epsilon: 0.01),
      );
      expect(
        tester.getTopLeft(confirm).dx - tester.getTopRight(cancel).dx,
        moreOrLessEquals(12, epsilon: 0.01),
      );
    });
  });

  group('作为全 App 复用的组件', () {
    testWidgets('可选说明、单按钮也能用；返回被点按钮的 value', (tester) async {
      bool? result;
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showDshBottomSheet(
                    context,
                    title: '清空缓存',
                    actions: const [DshSheetAction(label: '好', value: true)],
                  );
                },
                child: const Text('开弹层'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('开弹层'));
      await tester.pumpAndSettle();

      expect(find.byType(DshBottomSheetPanel), findsOneWidget);
      expect(find.text('清空缓存'), findsOneWidget);
      expect(find.byType(Text).evaluate().where((e) => (e.widget as Text).data == '好'), isNotEmpty);

      await tester.tap(find.text('好'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(find.byType(DshBottomSheetPanel), findsNothing);
    });
  });
}
