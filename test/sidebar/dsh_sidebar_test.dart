/// `DshSidebar` 的行为测试（官方参考图2 改版后）。
///
/// 覆盖（对应用户 9 条决策）：
/// 1. 品牌行（M2）：官方字标 `HarnessWordmark` + **无**圆圈加号 + 右侧「收起面板」，
///    不再有 `Deepseek` 文字 / `HARNESS` 药丸 / 鱼形 logo 三件套；
/// 2. 新会话按钮：品牌行正下方 / 官方描边卡片（白底 + 0.5px 描边 + radiusMd + 高 38）
///    + `newChatOutlineMedium`；
/// 3. 搜索框在**工作区标题行**位置 + hint 垂直居中（contentPadding 上下对称）；
/// 4. 工具区 5 行顺序与官方图标常量 + 行高 32 / 间距 2；
/// 5. 点 5 行各触发 `onPanelTap`（「更多」弹菜单不回调）；
/// 6. 无下方插件区（「注意事项」整块删除）；
/// 7. 账号行：`userOutlineMedium` 占位 + `ellipsisOutlineMedium` 三点（点击 = 进设置）；
/// 8. 工作区树图标：`folderClose/OpenRegular` + `triangleRightFillRegular` + `pinFillRegular`；
/// 9. 保留项：宽度由壳层传 / 通知态圆点 / 长按菜单 / 无数量。
library;

import 'package:dsh_client/dsh_client.dart' hide SessionSummary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/api/session_status.dart';
import 'package:deepseek_harness_r/api/sidebar_registry.dart';
import 'package:deepseek_harness_r/shell/harness_wordmark.dart';
import 'package:deepseek_harness_r/sidebar/dsh_sidebar.dart';
import 'package:deepseek_harness_r/sidebar/sidebar_metrics.dart';
import 'package:deepseek_harness_r/sidebar/sidebar_providers.dart';
import 'package:deepseek_harness_r/sidebar/widgets/account_bar.dart';
import 'package:deepseek_harness_r/sidebar/widgets/brand_row.dart';
import 'package:deepseek_harness_r/sidebar/widgets/new_session_button.dart';
import 'package:deepseek_harness_r/sidebar/widgets/panel_list.dart';
import 'package:deepseek_harness_r/sidebar/widgets/sidebar_row.dart' show kSidebarRowTitleWeight;
import 'package:deepseek_harness_r/sidebar/widgets/session_row.dart';
import 'package:deepseek_harness_r/sidebar/widgets/sidebar_search_bar.dart';
import 'package:deepseek_harness_r/theme/dsw_icons.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import 'sidebar_test_support.dart';

/// 记录 `clear(sid)` 调用的通知态仓库（真实仓库没有可观测的清除记录）。
class RecordingStatusRepository extends SessionStatusRepository {
  RecordingStatusRepository(super.client, super.sessions);

  final List<String> cleared = [];

  @override
  void clear(String sessionId) {
    cleared.add(sessionId);
    super.clear(sessionId);
  }
}

/// 读出侧栏里所有 `DswIcon` 的图标数据（按出现顺序）。
List<DswIconData> iconsIn(WidgetTester tester, Finder within) => tester
    .widgetList<DswIcon>(find.descendant(of: within, matching: find.byType(DswIcon)))
    .map((DswIcon icon) => icon.data)
    .toList();

void main() {
  late FakeSidebarHost host;

  setUp(() => host = FakeSidebarHost());

  /// 建 client + 覆盖。`tree` 是 `workspacesProvider` 的直接值。
  Future<List<Override>> overridesFor(
    AsyncValue<List<WorkspaceSummary>> tree, {
    AsyncValue<List<SidebarPanelEntry>>? panels,
    AsyncValue<Map<String, SessionNotice>>? notices,
    AsyncValue<AccountProfile?>? account,
    RecordingStatusRepository? statusRepository,
    DshClient? client,
  }) async {
    final resolved = client ?? await fakeClient(host);
    final overrides = sidebarOverrides(
      client: resolved,
      workspaces: tree,
      panels: panels,
      notices: notices,
      account: account,
    );
    if (statusRepository != null) {
      overrides.add(sessionStatusRepositoryProvider.overrideWithValue(statusRepository));
    }
    return overrides;
  }

  // ── 决策 #9 保留：宽度 ───────────────────────────────────────────────────

  group('宽度由壳层传入，本层不 clamp', () {
    testWidgets('窄宽度（120）原样使用，不再被抬到 264 下限', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        width: 120,
        size: const Size(900, 900),
      );
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(DshSidebar)).width, 120);
    });

    testWidgets('宽宽度（700）原样使用，不再被压到 420 上限', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        width: 700,
        size: const Size(900, 900),
      );
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(DshSidebar)).width, 700);
    });
  });

  // ── 决策 #1 / M2：品牌行 = 官方字标 + 收起面板 ──────────────────────────

  group('决策 #1 / M2 品牌行：官方字标 HarnessWordmark + 收起面板', () {
    testWidgets('品牌行含 HarnessWordmark，且不再有 HARNESS 药丸 / Deepseek 文字',
        (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        width: 700,
        size: const Size(900, 900),
      );
      await tester.pumpAndSettle();

      final brandRow = find.byType(BrandRow);
      // M2：品牌区收敛成一枚官方字标。
      expect(
        find.descendant(of: brandRow, matching: find.byType(HarnessWordmark)),
        findsOneWidget,
      );
      // 三件套全部消失（用户要求：不再有文字 + 药丸）。
      expect(find.text('HARNESS'), findsNothing, reason: 'M2：药丸已删');
      expect(find.text('Deepseek'), findsNothing, reason: 'M2：品牌名文字已删');
      expect(find.byKey(BrandRow.wordmarkKey), findsOneWidget);
      expect(find.byKey(const ValueKey('brandMark')), findsNothing);
      expect(find.byKey(const ValueKey('brandBadge')), findsNothing);
      // 右侧收起按钮保留。
      expect(find.byKey(BrandRow.toggleKey), findsOneWidget);
    });

    testWidgets('字标高度 = kBrandMarkHeight（27），宽度按 187:24 等比', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        // 宽抽屉：字标按自然宽（≈210.4）完整显示，不触发 scaleDown。
        width: 700,
        size: const Size(900, 900),
      );
      await tester.pumpAndSettle();

      expect(kBrandMarkHeight, closeTo(24 * kSidebarScale, 1e-9));
      expect(kBrandMarkHeight, 27);
      expect(kBrandWordmarkWidth, closeTo(kBrandMarkHeight * 187 / 24, 1e-9));

      final wordmark = find.byType(HarnessWordmark);
      final size = tester.getSize(wordmark);
      expect(size.height, closeTo(kBrandMarkHeight, 0.01));
      expect(size.width / size.height, closeTo(kHarnessWordmarkAspectRatio, 0.01));
      expect(tester.getSize(find.byKey(BrandRow.wordmarkKey)).height, kBrandMarkHeight);
    });

    // M2：字标自带主题跟随（`HarnessWordmark.inkOf / onInkOf`），品牌行**不传颜色**。
    HarnessWordmarkPainter wordmarkPainterOf(WidgetTester tester) => tester
        .widget<CustomPaint>(
          find
              .descendant(
                of: find.byType(HarnessWordmark),
                matching: find.byType(CustomPaint),
              )
              .first,
        )
        .painter! as HarnessWordmarkPainter;

    testWidgets('浅色：墨层 #111111 / 反白层 #F9FAFB（原件原值）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      expect(Theme.of(tester.element(find.byType(BrandRow))).brightness, Brightness.light);
      final painter = wordmarkPainterOf(tester);
      expect(painter.inkColor, kHarnessWordmarkInk);
      expect(painter.onInkColor, kHarnessWordmarkOnInk);
      // 与组件自报的取色一致（说明走的是主题跟随，不是写死）。
      expect(
        painter.inkColor,
        HarnessWordmark.inkOf(tester.element(find.byType(HarnessWordmark))),
      );
    });

    testWidgets('深色：墨层换成 textPrimary、反白层换成 bgPrimary（与浅色镜像）', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        brightness: Brightness.dark,
      );
      await tester.pumpAndSettle();

      expect(Theme.of(tester.element(find.byType(BrandRow))).brightness, Brightness.dark);
      final painter = wordmarkPainterOf(tester);
      expect(painter.inkColor, isNot(kHarnessWordmarkInk), reason: '深色下墨层必须换色');
      expect(painter.inkColor, DswTokens.deep.textPrimary);
      expect(painter.onInkColor, DswTokens.deep.bgPrimary);
      expect(painter.inkColor, isNot(painter.onInkColor));
    });

    testWidgets('窄屏（200dp）字标等比缩小，不溢出、不压扁', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        width: 200,
        size: const Size(400, 800),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: '窄屏不能溢出');
      final Rect wordmark = tester.getRect(find.byType(HarnessWordmark));
      // 宽度被压进可用宽度，但**比例不变**（FittedBox scaleDown，不是拉伸）。
      expect(
        wordmark.width,
        lessThanOrEqualTo(kBrandWordmarkWidth),
        reason: '窄屏必须缩小',
      );
      expect(wordmark.width / wordmark.height, closeTo(kHarnessWordmarkAspectRatio, 0.02));
      // 收起按钮仍在行尾、没被挤走。
      expect(find.byKey(BrandRow.toggleKey), findsOneWidget);
      final double rowRight = tester.getTopRight(find.byType(BrandRow)).dx;
      final double toggleRight = tester.getTopRight(find.byKey(BrandRow.toggleKey)).dx;
      expect(toggleRight, closeTo(rowRight, 0.01));
    });

    testWidgets('品牌行高度仍是 kSidebarBrandRowHeight', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(BrandRow)).height, kSidebarBrandRowHeight);
      expect(kSidebarBrandRowHeight, closeTo(60 * kSidebarScale, 1e-9));
    });

    testWidgets('品牌行右侧**没有**圆圈加号（官方图里也没有）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final brandRow = find.byType(BrandRow);
      // 旧实现的 key 必须消失。
      expect(find.byKey(const ValueKey('brandPlus')), findsNothing);
      // 品牌行内不再出现 plus 图标。
      expect(
        iconsIn(tester, brandRow).where((DswIconData i) => i.name == DswIcons.plus.name),
        isEmpty,
      );
    });

    testWidgets('右侧是官方的「收起面板」图标 panelLeftOutlineRegular，点击回调 onCloseTap', (tester) async {
      var closed = false;
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        onCloseTap: () => closed = true,
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(BrandRow.toggleKey);
      expect(toggle, findsOneWidget);

      final icons = iconsIn(tester, toggle);
      expect(icons, hasLength(1));
      expect(icons.single.name, DswIcons.panelLeftOutlineRegular.name);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(closed, isTrue);
    });
  });

  // ── 决策 #2：新会话按钮 ─────────────────────────────────────────────────

  group('决策 #2 新会话按钮：品牌行正下方的官方描边卡片', () {
    testWidgets('在品牌行正下方（品牌行 bottom == 按钮 top）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final brandBottom = tester.getBottomLeft(find.byType(BrandRow)).dy;
      final card = find.byKey(NewSessionButton.cardKey);
      expect(card, findsOneWidget);
      expect(tester.getTopLeft(card).dy, closeTo(brandBottom, 0.5));
      // 且在工具区之上。
      expect(tester.getTopLeft(card).dy, lessThan(tester.getTopLeft(find.byType(PanelList)).dy));
    });

    testWidgets('官方描边样式：高 38 / radiusMd / 0.5px 描边 / 白底', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final card = find.byKey(NewSessionButton.cardKey);
      expect(tester.getSize(card).height, kNewSessionHeight);
      // P3：官方 38 × kSidebarScale = 42.75，与整栏同比。
      expect(kNewSessionHeight, closeTo(38 * kSidebarScale, 1e-9),
          reason: '官方 .newSession { height: 38px } × kSidebarScale');

      final decoration =
          (tester.widget<AnimatedContainer>(card).decoration)! as BoxDecoration;
      expect(decoration.borderRadius, BorderRadius.circular(DswTokens.radiusMd));
      // 白底（官方 button-elevated-fill），不是透明 / 幽灵按钮。
      expect(decoration.color, DswTokens.light.buttonElevatedFill);
      expect(decoration.color!.a, greaterThan(0.99), reason: '必须是可见白底');

      final border = decoration.border! as Border;
      expect(border.top.color, DswTokens.light.borderL3);
      // 官方 0.5px 发丝描边。
      expect(border.top.width, DswTokens.strokeWidth / 2);
    });

    testWidgets('内容居中：圆圈加号（newChatOutlineMedium）+「新会话」', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final card = find.byKey(NewSessionButton.cardKey);
      expect(find.descendant(of: card, matching: find.text('新会话')), findsOneWidget);

      final icons = iconsIn(tester, card);
      expect(icons, hasLength(1));
      expect(icons.single.name, DswIcons.newChatOutlineMedium.name);
      // 官方 wide 态 size={14}。
      expect(icons.single, same(DswIcons.newChatOutlineMedium));

      // 居中：Row 的 mainAxisAlignment 是 center。
      final row = tester.widget<Row>(find.descendant(of: card, matching: find.byType(Row)).first);
      expect(row.mainAxisAlignment, MainAxisAlignment.center);
    });

    testWidgets('点击 = 走 onNewSession 通道（B1），只写一次 activeSessionProvider', (tester) async {
      var calls = 0;
      final overrides = await overridesFor(dataTree(const []));
      await pumpSidebar(
        tester,
        overrides: overrides,
        onNewSession: () async {
          calls += 1;
          return 'official-new-id';
        },
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(tester.element(find.byType(DshSidebar)));
      final writes = <String?>[];
      container.listen<String?>(activeSessionProvider, (_, next) => writes.add(next));

      await tester.tap(find.byKey(NewSessionButton.cardKey));
      await tester.pumpAndSettle();

      expect(calls, 1, reason: '走壳层注入的「点官方新会话按钮」通道');
      expect(host.createCount, 0, reason: '不再走 Host API 建会话（B1 根因）');
      expect(container.read(activeSessionProvider), 'official-new-id');
      expect(writes, ['official-new-id'], reason: '只写一次，避免 chat 层重复切换');
    });

    testWidgets('onNewSession 返回 null（官方没响应）时不写 provider、只提示', (tester) async {
      final overrides = await overridesFor(dataTree(const []));
      await pumpSidebar(tester, overrides: overrides, onNewSession: () async => null);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(tester.element(find.byType(DshSidebar)));
      await tester.tap(find.byKey(NewSessionButton.cardKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(container.read(activeSessionProvider), isNull);
      expect(find.textContaining('新建会话失败'), findsOneWidget);
    });
  });

  // ── 决策 #3：搜索框在工作区标题行 ───────────────────────────────────────

  group('决策 #3 搜索框移到工作区标题行', () {
    List<WorkspaceSummary> tree() => [
      workspaceOf('ws-1', '项目工作区', [
        sessionOf('s-1', title: 'DSH Android 开发'),
        sessionOf('s-2', title: 'dsh打包流程'),
      ]),
      workspaceOf(WorkspaceSummary.ungroupedWorkspaceId, '未分组', [
        sessionOf('s-3', title: '杂项讨论', workspaceId: WorkspaceSummary.ungroupedWorkspaceId),
      ]),
    ];

    testWidgets('搜索框在工具区之下、工作区树之上（替代「工作区」文字行）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree())));
      await tester.pumpAndSettle();

      final field = find.byKey(SidebarSearchBar.fieldKey);
      expect(field, findsOneWidget);

      final panelsBottom = tester.getBottomLeft(find.byType(PanelList)).dy;
      final fieldTop = tester.getTopLeft(field).dy;
      final firstWorkspaceTop = tester.getTopLeft(find.text('项目工作区')).dy;

      expect(fieldTop, greaterThanOrEqualTo(panelsBottom), reason: '在工具区之下');
      expect(fieldTop, lessThan(firstWorkspaceTop), reason: '在工作区树之上');
      // 「工作区」文字行已被搜索框取代（决策 #3）。
      expect(find.text('工作区'), findsNothing);
    });

    testWidgets('一行内是 [搜索图标] [输入框] [×清除]，hint 为「搜索历史会话」', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree())));
      await tester.pumpAndSettle();

      final bar = find.byType(SidebarSearchBar);
      final icons = iconsIn(tester, bar);
      expect(icons.map((DswIconData i) => i.name), contains(DswIcons.search.name));

      final field = tester.widget<TextField>(find.byKey(SidebarSearchBar.fieldKey));
      expect(field.decoration?.hintText, '搜索历史会话');

      // 清除按钮只在有文字时出现。
      expect(find.byKey(SidebarSearchBar.clearKey), findsNothing);
      await tester.enterText(find.byKey(SidebarSearchBar.fieldKey), 'dsh');
      await tester.pumpAndSettle();
      expect(find.byKey(SidebarSearchBar.clearKey), findsOneWidget);
    });

    testWidgets('hint 垂直居中：contentPadding 上下对称 + isDense + alignLabelWithHint', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree())));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byKey(SidebarSearchBar.fieldKey));
      final decoration = field.decoration!;

      // 1) 上下 contentPadding 必须相等（旧实现 isCollapsed:true → 上下 0，hint 贴顶）。
      final padding = decoration.contentPadding! as EdgeInsets;
      expect(padding.top, padding.bottom, reason: 'hint 垂直不居中的根因是上下不对称');
      expect(padding.top, greaterThan(0), reason: 'isCollapsed 的 0 padding 会贴顶');
      expect(padding.top, kSearchFieldContentPadding);

      // 2) isDense + alignLabelWithHint。
      expect(decoration.isDense, isTrue);
      expect(decoration.alignLabelWithHint, isTrue);
      expect(field.textAlignVertical, TextAlignVertical.center);

      // 3) 输入框高度对称：hint 的上下留白相等。
      final fieldRect = tester.getRect(find.byKey(SidebarSearchBar.fieldKey));
      final hintStyle = decoration.hintStyle!;
      final lineHeight = hintStyle.fontSize! * hintStyle.height!;
      final topGap = fieldRect.height / 2 - lineHeight / 2;
      final bottomGap = fieldRect.height / 2 - lineHeight / 2;
      expect(topGap, closeTo(bottomGap, 0.001), reason: 'hint 文本盒在输入框里垂直居中');
      expect(topGap, greaterThanOrEqualTo(0));
      // 输入框高度就是官方 .searchExpanded 的 32。
      expect(fieldRect.height, kSearchFieldHeight);
    });

    testWidgets('空查询显示全部分组；有结果平铺；无结果显示提示', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree())));
      await tester.pumpAndSettle();

      expect(find.byType(SessionRow), findsNWidgets(3));
      expect(find.text('项目工作区'), findsOneWidget);

      await tester.enterText(find.byKey(SidebarSearchBar.fieldKey), 'dsh');
      await tester.pumpAndSettle();
      // 大小写不敏感：两条命中，分组标题消失。
      expect(find.byType(SessionRow), findsNWidgets(2));
      expect(find.text('项目工作区'), findsNothing);

      await tester.enterText(find.byKey(SidebarSearchBar.fieldKey), 'zzz不存在');
      await tester.pumpAndSettle();
      expect(find.byType(SessionRow), findsNothing);
      expect(find.text('没有匹配的历史会话'), findsOneWidget);
    });

    testWidgets('点 ×清除 回到完整列表', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree())));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(SidebarSearchBar.fieldKey), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byType(SessionRow), findsNothing);

      await tester.tap(find.byKey(SidebarSearchBar.clearKey));
      await tester.pumpAndSettle();
      expect(find.byType(SessionRow), findsNWidgets(3));
      expect(find.text('项目工作区'), findsOneWidget);
    });

    testWidgets('点搜索结果写 activeSessionProvider 并清掉查询', (tester) async {
      final overrides = await overridesFor(dataTree(tree()));
      await pumpSidebar(tester, overrides: overrides);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(SidebarSearchBar.fieldKey), '杂项');
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byKey(SidebarSearchBar.fieldKey)),
      );
      await tester.tap(find.text('杂项讨论'));
      await tester.pumpAndSettle();

      expect(container.read(activeSessionProvider), 's-3');
      expect(container.read(sessionQueryProvider), isEmpty);
    });
  });

  // ── V6：侧边栏字体偏粗（行文字 400；品牌区 M2 起是矢量字标，无文字） ──

  group('V6 字重：会话/工具区行文字 400，品牌区无文字', () {
    /// 取某个 label 的 [Text]。
    Text textOf(WidgetTester tester, String label) =>
        tester.widget<Text>(find.descendant(of: find.byType(PanelList), matching: find.text(label)));

    testWidgets('F2：工具区 5 行文字是 w350（w300 → w350，真机深色下 300 发虚）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      // 规格里的 w350：SDK 没有这个命名常量，等价写法是 `FontWeight(350)`。
      expect(kSidebarRowTitleWeight, const FontWeight(350));
      for (final label in const ['插件', '插件市场', '自动化任务', '记忆系统', '更多']) {
        final text = textOf(tester, label);
        expect(
          text.style?.fontWeight,
          const FontWeight(350),
          reason: 'F2：工具区行「$label」应为 350（w300 真机深色下发虚）',
        );
      }
    });

    testWidgets('F2：会话行标题同样是 w350', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree([
            WorkspaceSummary(id: 'w1', title: '工作区 A', sessions: [
              sessionOf('s-1', title: '杂项讨论', workspaceId: 'w1'),
            ]),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final Text title = tester.widget<Text>(
        find.descendant(of: find.byType(SessionRow), matching: find.text('杂项讨论')),
      );
      expect(title.style?.fontWeight, const FontWeight(350));
    });

    testWidgets('会话行 + 工具区行文字都没有 w500（只用 400 / 600 两档）', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree(const [
            WorkspaceSummary(id: 'w1', title: '工作区 A', sessions: []),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      // 范围限定在本轮改动的两个文件渲染出来的文字（工具区 PanelList 的行
      // + 会话行 SessionRow）。「新会话」按钮不在本轮所有权范围内，不动它。
      final scopes = <Finder>[
        find.byType(PanelList),
        find.byType(SessionRow),
      ];
      var checked = 0;
      for (final scope in scopes) {
        if (scope.evaluate().isEmpty) continue;
        for (final text in tester.widgetList<Text>(
          find.descendant(of: scope, matching: find.byType(Text)),
        )) {
          checked++;
          expect(
            text.style?.fontWeight,
            isNot(FontWeight.w500),
            reason: 'V6：「${text.data}」用了 w500',
          );
        }
      }
      expect(checked, greaterThan(0), reason: '至少检查到一些文字');
    });

    testWidgets('M2：品牌行没有文字了，字重规则只管侧栏行（品牌区靠字标画）', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        width: 700,
        size: const Size(900, 900),
      );
      await tester.pumpAndSettle();

      // 品牌行里不再有任何 Text（`Deepseek` / `HARNESS` 都删了）。
      expect(
        find.descendant(of: find.byType(BrandRow), matching: find.byType(Text)),
        findsNothing,
      );
      expect(find.byType(HarnessWordmark), findsOneWidget);
    });
  });

  // ── 决策 #4 / #5：工具区 ────────────────────────────────────────────────

  group('决策 #4/#5 工具区：官方 5 行平铺', () {
    testWidgets('5 行顺序：插件 / 插件市场 / 自动化任务 / 记忆系统 / 更多', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final labels = ['插件', '插件市场', '自动化任务', '记忆系统', '更多'];
      final ys = [
        for (final label in labels) tester.getTopLeft(find.text(label)).dy,
      ];
      expect(ys, orderedEquals(<double>[...ys]..sort()), reason: '自上而下就是这 5 行');
      // 每行都在工具区里。
      for (final label in labels) {
        expect(
          find.descendant(of: find.byType(PanelList), matching: find.text(label)),
          findsOneWidget,
        );
      }
    });

    testWidgets('5 行图标 = 官方 5 个常量（顺序一致，且不是 Material Icons）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final icons = iconsIn(tester, find.byType(PanelList));
      expect(
        icons.map((DswIconData i) => i.name),
        <String>[
          DswIcons.pluginPinwheelOutlineRegular.name,
          DswIcons.marketLogo.name,
          DswIcons.clockOutlineRegular.name,
          DswIcons.brainOutlineRegular.name,
          DswIcons.appsAddOutlineRegular.name,
        ],
      );
      // 侧栏里不应再有 Material 图标。
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('行高 32 / 行间距 2（官方 .panelRow / .panelList gap）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      // P3：32 / 2 各自 × kSidebarScale → 36 / 2.25。
      expect(kPanelRowHeight, 36, reason: '官方 32 × 1.125');
      expect(kPanelRowHeight, closeTo(32 * kSidebarScale, 1e-9));
      expect(kPanelRowGap, closeTo(2 * kSidebarScale, 1e-9));

      final first = find.byKey(const ValueKey('panelRow-plugins'));
      final second = find.byKey(const ValueKey('panelRow-dsh-market'));
      final firstRect = tester.getRect(first);
      final secondRect = tester.getRect(second);
      expect(firstRect.height, 36);
      expect(secondRect.top - firstRect.bottom, closeTo(2 * kSidebarScale, 1e-9));
    });

    testWidgets('「插件」不再展开子行（kPluginSubEntries 已删）', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        onPanelTap: (_) {},
      );
      await tester.pumpAndSettle();

      expect(find.text('插件市场'), findsOneWidget, reason: '它本来就是一整行');

      await tester.tap(find.text('插件'));
      await tester.pumpAndSettle();

      // 仍是 5 行，没有多出子项。
      expect(iconsIn(tester, find.byType(PanelList)), hasLength(5));
      expect(find.text('插件市场'), findsOneWidget);
    });

    testWidgets('点击 5 行：前 4 行各触发 onPanelTap 且 id/label 正确；「更多」弹菜单不回调', (tester) async {
      // F2：不再看注册表 —— 这里连 `panels` 覆盖都不给（默认静态表只有两项），
      // 前 4 行仍然必须各自回调。
      final tapped = <SidebarPanelEntry>[];
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        onPanelTap: tapped.add,
      );
      await tester.pumpAndSettle();

      const expected = <(String, String)>[
        ('plugins', '插件'),
        ('dsh-market', '插件市场'),
        ('schedules', '自动化任务'),
        ('mnemon', '记忆系统'),
      ];
      for (final (id, label) in expected) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tapped.last.id, id, reason: '「$label」的 panelId');
        expect(tapped.last.label, label);
      }
      expect(tapped, hasLength(4));

      // 「更多」不触发 onPanelTap，而是弹菜单。
      await tester.tap(find.text('更多'));
      await tester.pumpAndSettle();
      expect(tapped, hasLength(4), reason: '「更多」弹菜单，不走跳转回调');
      expect(find.text('暂无更多面板'), findsOneWidget);
    });

    // ── U2（2026-11-29）：不再按「注册 / 未注册」置灰 ──────────────────────
    testWidgets('U2：即使注册表只回了 plugins，5 行文字也全是 textPrimary', (tester) async {
      // stock Host 的「插件市场 / 记忆系统」没有注册项。
      const registered = <SidebarPanelEntry>[
        SidebarPanelEntry(id: 'plugins', order: 0, label: '插件', source: 'static'),
      ];
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree(const []),
          panels: const AsyncValue.data(registered),
        ),
        onPanelTap: (_) {},
      );
      await tester.pumpAndSettle();

      // 仍然 5 行都在（不隐藏）。
      expect(iconsIn(tester, find.byType(PanelList)), hasLength(5));
      for (final String label in <String>['插件', '插件市场', '自动化任务', '记忆系统', '更多']) {
        final Text title = tester.widget<Text>(find.text(label));
        expect(
          title.style?.color,
          DswTokens.light.textPrimary,
          reason: 'U2：「$label」也必须是黑色，不再置灰',
        );
      }
      // 回归：旧实现的置灰色不能再出现。
      for (final String label in <String>['插件市场', '记忆系统']) {
        expect(
          tester.widget<Text>(find.text(label)).style?.color,
          isNot(DswTokens.light.textTertiary),
          reason: 'U2：「$label」曾被置灰成 textTertiary',
        );
      }
    });

    // ── F2（0.1.5 真机反馈）：不判定，直接 onPanelTap ─────────────────────
    testWidgets('F2：注册表里没有该入口也照样回调 onPanelTap（不再本地拦成「未安装」）', (tester) async {
      final tapped = <SidebarPanelEntry>[];
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree(const []),
          // stock Host 的静态表：没有 dsh-market / mnemon。
          panels: const AsyncValue.data(<SidebarPanelEntry>[
            SidebarPanelEntry(id: 'plugins', order: 0, label: '插件', source: 'static'),
          ]),
        ),
        onPanelTap: tapped.add,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('记忆系统'));
      await tester.pumpAndSettle();
      expect(tapped.map((SidebarPanelEntry e) => e.id), <String>['mnemon']);
      // 侧栏这一层不再弹任何提示（失败提示由壳层按脚本返回值给）。
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('F2：注册表为空 / 加载中也不拦，5 行全部可点', (tester) async {
      final tapped = <SidebarPanelEntry>[];
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree(const []),
          panels: const AsyncValue.data(<SidebarPanelEntry>[]),
        ),
        onPanelTap: tapped.add,
      );
      await tester.pumpAndSettle();

      for (final String label in <String>['插件', '插件市场', '自动化任务', '记忆系统']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      expect(
        tapped.map((SidebarPanelEntry e) => e.id),
        <String>['plugins', 'dsh-market', 'schedules', 'mnemon'],
      );
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  // ── F5（0.1.5 真机反馈）：空会话切走后从侧栏消失 ───────────────────────
  group('F5 空会话只显示当前那一个', () {
    /// 侧栏里所有会话行的 id（`SessionRow` 是 blank 与否都能读到的位置；
    /// blank 行的显示标题一律是「新会话」，不能靠 find.text 区分）。
    List<String> rowIds(WidgetTester tester) => tester
        .widgetList<SessionRow>(find.byType(SessionRow))
        .map((SessionRow row) => row.session.id)
        .toList();

    testWidgets('切到历史会话 → 空会话行消失；切回空会话 → 它又出现', (tester) async {
      final tree = [
        workspaceOf('ws-1', '工作区 A', [
          sessionOf('blank-1', blank: true),
          sessionOf('history', title: '历史会话'),
        ]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byKey(SidebarSearchBar.fieldKey)),
      );

      // 停在空会话上：两行都在（官方也保留当前那个 blank）。
      container.read(activeSessionProvider.notifier).state = 'blank-1';
      await tester.pumpAndSettle();
      expect(rowIds(tester), ['blank-1', 'history']);

      // 点历史会话：空会话**从侧栏消失**（官方 tree.ts:236 的可见性规则）。
      container.read(activeSessionProvider.notifier).state = 'history';
      await tester.pumpAndSettle();
      expect(
        rowIds(tester),
        ['history'],
        reason: 'F5：blank 会话不是当前主视图时不可见（不删、不归档，只是不显示）',
      );

      // 再回到空会话：它还在（Host 侧从未删除，可复用）。
      container.read(activeSessionProvider.notifier).state = 'blank-1';
      await tester.pumpAndSettle();
      expect(rowIds(tester), ['blank-1', 'history']);
    });

    testWidgets('F5：没选会话时任何 blank 行都不显示', (tester) async {
      final tree = [
        workspaceOf('ws-1', '工作区 A', [
          sessionOf('blank-1', blank: true),
          sessionOf('history', title: '历史会话'),
        ]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      expect(rowIds(tester), ['history']);
    });
  });

  // ── 决策 #6：无下方插件区 ───────────────────────────────────────────────

  group('决策 #6 去掉下方插件区', () {
    testWidgets('「注意事项」整块不再渲染，侧栏里没有任何 lower entry', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      expect(find.text('注意事项'), findsNothing);
      // 账号栏之上没有任何额外入口标题（只剩会话树 + 空白）。
      expect(find.textContaining('注意事项'), findsNothing);
    });
  });

  // ── 决策 #7：账号行 ─────────────────────────────────────────────────────

  group('决策 #7 账号行：头像占位 + 用户名 + 三点', () {
    testWidgets('未登录：userOutlineMedium 头像 + 「未登录」文案', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
      );
      await tester.pumpAndSettle();

      expect(find.text('未登录'), findsOneWidget);
      final icons = iconsIn(tester, find.byType(AccountBar));
      expect(
        icons.map((DswIconData i) => i.name),
        contains(DswIcons.userOutlineMedium.name),
      );
    });

    testWidgets('已登录：显示用户名', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree(const []),
          account: const AsyncValue.data(AccountProfile(loggedIn: true, displayName: '测试用户')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('测试用户'), findsOneWidget);
      expect(find.text('未登录'), findsNothing);
    });

    testWidgets('右侧三点用 ellipsisOutlineMedium', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final more = find.byKey(AccountBar.moreKey);
      expect(more, findsOneWidget);
      final icons = iconsIn(tester, more);
      expect(icons.map((DswIconData i) => i.name), [DswIcons.ellipsisOutlineMedium.name]);
    });

    // ── F4（0.1.5 真机反馈）：三点 = 整行，直接进设置 ────────────────────
    testWidgets('F4：点三点直接进设置（不再弹只有「设置」一项的菜单）', (tester) async {
      var settings = 0;
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        onSettingsTap: () => settings += 1,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(AccountBar.moreKey));
      await tester.pumpAndSettle();

      expect(settings, 1, reason: 'F4：三点与整行是同一个回调');
      // 旧菜单的入口必须彻底消失。
      expect(find.byKey(const ValueKey('accountMenuSettings')), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.textContaining('退出登录'), findsNothing);
    });

    testWidgets('F4：三点图标保留（ellipsisOutlineMedium）', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();

      final icons = iconsIn(tester, find.byKey(AccountBar.moreKey));
      expect(icons.map((DswIconData i) => i.name), [DswIcons.ellipsisOutlineMedium.name]);
    });

    testWidgets('点整行进设置', (tester) async {
      var settings = 0;
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        onSettingsTap: () => settings += 1,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('未登录'));
      await tester.pumpAndSettle();
      expect(settings, 1);
    });
  });

  // ── 决策 #8：工作区树图标 ───────────────────────────────────────────────

  group('决策 #8 工作区树图标', () {
    testWidgets('文件夹 folderOpen/Close + 展开箭头 triangleRightFillRegular', (tester) async {
      final tree = [
        workspaceOf('ws-1', '可折叠', [sessionOf('s-1', title: '组内会话')]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      // 默认展开 → folderOpenRegular + triangle 旋转 90°（箭头朝下）。
      var icons = iconsIn(tester, find.ancestor(of: find.text('可折叠'), matching: find.byType(Row)).first);
      expect(
        icons.map((DswIconData i) => i.name),
        containsAll(<String>[DswIcons.folderOpenRegular.name, DswIcons.triangleRightFillRegular.name]),
      );
      final rotation = tester.widget<AnimatedRotation>(find.byType(AnimatedRotation).first);
      expect(rotation.turns, 0.25, reason: '展开 = 右箭头转 90°');

      // 折叠后换成 folderCloseRegular。
      await tester.tap(find.text('可折叠'));
      await tester.pumpAndSettle();
      icons = iconsIn(tester, find.ancestor(of: find.text('可折叠'), matching: find.byType(Row)).first);
      expect(icons.map((DswIconData i) => i.name), contains(DswIcons.folderCloseRegular.name));
      expect(tester.widget<AnimatedRotation>(find.byType(AnimatedRotation).first).turns, 0);
    });

    testWidgets('已置顶会话用 pinFillRegular（不是 Material push_pin）', (tester) async {
      final tree = [
        workspaceOf('ws-1', '工作区 A', [sessionOf('s-2', title: '置顶的', pinned: true)]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      final icons = iconsIn(tester, find.byType(SessionRow));
      expect(icons.map((DswIconData i) => i.name), contains(DswIcons.pinFillRegular.name));
      expect(find.byIcon(Icons.push_pin), findsNothing);
    });
  });

  // ── 决策 #9：保留项 ─────────────────────────────────────────────────────

  group('决策 #9 保留：通知态圆点 / 长按菜单 / 无数量', () {
    testWidgets('会话行通知态：默认无点 / pending 黄点 / done 绿点', (tester) async {
      final tree = [
        workspaceOf('ws-1', '工作区 A', [
          sessionOf('s-1', title: '无点'),
          sessionOf('s-2', title: '黄点'),
          sessionOf('s-3', title: '绿点'),
        ]),
      ];
      final notices = <String, SessionNotice>{
        's-2': SessionNotice.pending,
        's-3': SessionNotice.done,
      };
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(tree), notices: AsyncValue.data(notices)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('notice-pending')), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-done')), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-none')), findsOneWidget);

      final pending = tester.widget<Container>(find.byKey(const ValueKey('notice-pending')));
      final done = tester.widget<Container>(find.byKey(const ValueKey('notice-done')));
      expect((pending.decoration! as BoxDecoration).color, const Color(0xFFF59E0B));
      expect((done.decoration! as BoxDecoration).color, const Color(0xFF22C55E));
    });

    testWidgets('点会话后 clear(sid) 被调用（黄点回无）', (tester) async {
      final client = await fakeClient(host);
      final repository = RecordingStatusRepository(client, SessionRepository(client));
      addTearDown(repository.dispose);

      final tree = [
        workspaceOf('ws-1', '工作区 A', [sessionOf('s-1', title: '有待办')]),
      ];
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree(tree),
          notices: const AsyncValue.data({'s-1': SessionNotice.pending}),
          statusRepository: repository,
          client: client,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('notice-pending')), findsOneWidget);
      await tester.tap(find.text('有待办'));
      await tester.pumpAndSettle();
      expect(repository.cleared, ['s-1']);
    });

    testWidgets('分组标题右侧不显示会话数量', (tester) async {
      final tree = [
        workspaceOf('ws-1', '项目工作区', [
          sessionOf('s-1', title: '一'),
          sessionOf('s-2', title: '二'),
        ]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      expect(find.text('项目工作区'), findsOneWidget);
      expect(find.text('2'), findsNothing);
      expect(find.text('1'), findsNothing);
    });

    testWidgets('长按菜单：重命名 / 归档 / 置顶，没有「永久删除」', (tester) async {
      final tree = [
        workspaceOf('ws-1', '工作区 A', [sessionOf('s-1', title: '长按我')]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('长按我'));
      await tester.pumpAndSettle();

      expect(find.text('重命名'), findsOneWidget);
      expect(find.text('归档会话'), findsOneWidget);
      expect(find.text('置顶会话'), findsOneWidget);
      expect(find.textContaining('删除'), findsNothing);
    });

    testWidgets('折叠 / 选中态：点会话行写入 activeSessionProvider', (tester) async {
      final tree = [
        workspaceOf('ws-1', '可折叠', [sessionOf('s-1', title: '组内会话')]),
        workspaceOf('ws-2', '另一组', [sessionOf('s-2', title: '另一条')]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('可折叠'));
      await tester.pumpAndSettle();
      expect(find.text('组内会话'), findsNothing);
      expect(find.text('另一条'), findsOneWidget);

      final container = ProviderScope.containerOf(tester.element(find.byType(SessionRow).first));
      await tester.tap(find.text('另一条'));
      await tester.pumpAndSettle();
      expect(container.read(activeSessionProvider), 's-2');
    });

    testWidgets('未归属会话的组标题为「未分组工作区」', (tester) async {
      final tree = [
        workspaceOf(WorkspaceSummary.ungroupedWorkspaceId, '未分组', [
          sessionOf('s-3', title: '散会话', workspaceId: WorkspaceSummary.ungroupedWorkspaceId),
        ]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      expect(find.text('未分组工作区'), findsOneWidget);
      expect(find.text('未分组'), findsNothing);
    });

    testWidgets('空列表态：显示「暂无会话」，品牌行 / 新会话 / 账号栏仍在', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(const [])));
      await tester.pumpAndSettle();
      expect(find.text('暂无会话'), findsOneWidget);
      expect(find.byType(HarnessWordmark), findsOneWidget);
      expect(find.text('新会话'), findsOneWidget);
      expect(find.text('未登录'), findsOneWidget);
    });

    testWidgets('loading 态出骨架，不显示「暂无会话」', (tester) async {
      await pumpSidebar(tester, overrides: await overridesFor(const AsyncValue.loading()));
      await tester.pump();
      expect(find.text('暂无会话'), findsNothing);
      expect(find.byType(HarnessWordmark), findsOneWidget);
    });

    testWidgets('error 态显示错误文案', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(AsyncValue.error(Exception('boom'), StackTrace.empty)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('会话列表加载失败'), findsOneWidget);
    });

    // ── U6（2026-11-29）：选中态全部取消，通知态圆点保留 ────────────────
    testWidgets('U6：activeSessionId 变化不再产生任何选中样式（SessionRow 已无 selected）',
        (tester) async {
      final tree = [
        workspaceOf('ws-1', '工作区 A', [
          sessionOf('s-1', title: '第一条'),
          sessionOf('s-2', title: '第二条'),
        ]),
      ];
      await pumpSidebar(tester, overrides: await overridesFor(dataTree(tree)));
      await tester.pumpAndSettle();

      // 选中前每行文字的样式。
      final TextStyle? before = tester.widget<Text>(find.text('第二条')).style;
      final List<TextStyle?> allBefore = <TextStyle?>[
        for (final String t in <String>['第一条', '第二条'])
          tester.widget<Text>(find.text(t)).style,
      ];
      expect(before, isNotNull);

      final container = ProviderScope.containerOf(tester.element(find.byType(SessionRow).first));
      container.read(activeSessionProvider.notifier).state = 's-2';
      await tester.pumpAndSettle();

      final List<TextStyle?> after = <TextStyle?>[
        for (final String t in <String>['第一条', '第二条'])
          tester.widget<Text>(find.text(t)).style,
      ];
      expect(after, allBefore, reason: 'U6：选中后文字颜色/字重都不许变');

      // 行底色也不许因为选中而画出来（只有悬停才会）。
      for (final SessionRow row in tester.widgetList<SessionRow>(find.byType(SessionRow))) {
        final AnimatedContainer box = tester.widget<AnimatedContainer>(
          find.descendant(of: find.byWidget(row), matching: find.byType(AnimatedContainer)).first,
        );
        expect(
          (box.decoration! as BoxDecoration).color,
          Colors.transparent,
          reason: 'U6：会话行不许有选中底色',
        );
      }
    });

    testWidgets('U6：工具区点击后不留高亮（activeSidebarPanelProvider 已删）', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(const [])),
        onPanelTap: (_) {},
      );
      await tester.pumpAndSettle();

      final Finder row = find.byKey(const ValueKey('panelRow-plugins'));
      AnimatedContainer box() => tester.widget<AnimatedContainer>(
        find.descendant(of: row, matching: find.byType(AnimatedContainer)).first,
      );
      expect((box().decoration! as BoxDecoration).color, Colors.transparent);

      await tester.tap(find.text('插件'));
      await tester.pumpAndSettle();

      expect(
        (box().decoration! as BoxDecoration).color,
        Colors.transparent,
        reason: 'U6：点过的面板行不许留在高亮态',
      );
    });

    testWidgets('U6 保留项：通知态圆点（黄 / 绿）照旧显示', (tester) async {
      final tree = [
        workspaceOf('ws-1', '工作区 A', [
          sessionOf('s-1', title: '待审批'),
          sessionOf('s-2', title: '跑完了'),
        ]),
      ];
      await pumpSidebar(
        tester,
        overrides: await overridesFor(
          dataTree(tree),
          notices: const AsyncValue.data(<String, SessionNotice>{
            's-1': SessionNotice.pending,
            's-2': SessionNotice.done,
          }),
        ),
      );
      await tester.pumpAndSettle();

      // 圆点仍是「pending 黄 / done 绿」两个 key（U6 只删选中态，不动通知态）。
      expect(find.byKey(const ValueKey('notice-pending'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('notice-done'), skipOffstage: false), findsOneWidget);
      Color colorOf(String key) => (tester
                  .widget<Container>(find.byKey(ValueKey<String>(key), skipOffstage: false))
                  .decoration!
              as BoxDecoration)
          .color!;
      expect(colorOf('notice-pending'), DswTokens.light.warning);
      expect(colorOf('notice-done'), DswTokens.light.success);
    });
  });

  // ── 常量自证 ────────────────────────────────────────────────────────────

  group('常量自证（防止有人把官方值改回来）', () {
    test('M2：品牌字标宽度由高 × 原件 187:24 算出（不是鱼形的 1.359:1）', () {
      expect(kBrandWordmarkWidth, closeTo(kBrandMarkHeight * 187 / 24, 1e-9));
      expect(kBrandWordmarkWidth / kBrandMarkHeight, closeTo(187 / 24, 1e-9));
      expect(kHarnessWordmarkAspectRatio, closeTo(187 / 24, 1e-9));
      // P3：24 × 1.125 = 27 高 → 自然宽约 210.4。
      expect(kBrandMarkHeight, closeTo(24 * kSidebarScale, 1e-9));
      expect(kBrandWordmarkWidth, greaterThan(200));
      // 旧的鱼形常量已随三件套一起删除。
      expect(kBrandWordmarkWidth, isNot(closeTo(kBrandMarkHeight * 23.16 / 17.04, 1e-9)));
    });

    test('P3 同比例放大：新会话 42.75 / 面板行 36 / 间距 2.25 / 搜索行 40.5', () {
      expect(kNewSessionHeight, closeTo(38 * kSidebarScale, 1e-9));
      expect(kNewSessionIconSize, 16, reason: 'P3：14 → 16');
      expect(kPanelRowHeight, closeTo(32 * kSidebarScale, 1e-9));
      expect(kPanelRowGap, closeTo(2 * kSidebarScale, 1e-9));
      expect(kSearchRowHeight, closeTo(36 * kSidebarScale, 1e-9));
      expect(kSearchFieldHeight, closeTo(32 * kSidebarScale, 1e-9));
      // 对称 contentPadding：(36 - 28) / 2 = 4（字号上到 fontSizeM 后按新值算）。
      expect(
        kSearchFieldContentPadding * 2 + kSidebarTitleLineHeight,
        closeTo(kSearchFieldHeight, 1e-9),
      );
    });

    test('P3：几何值统一乘 kSidebarScale（行高 / 图标 / 头像 / 账号行）', () {
      expect(kSidebarScale, 1.125);
      // 行高 32 → 36，工具区行高与导航行高同源。
      expect(kSidebarRowHeight, 36);
      expect(kPanelRowHeight, kSidebarRowHeight);
      expect(kWorkspaceRowHeight, kSidebarRowHeight);
      // 图标 16 → 18，工具区 / 会话行 / 品牌收起按钮同源。
      expect(kSidebarIconSize, 18);
      expect(kPanelIconSize, kSidebarIconSize);
      expect(kBrandToggleIconSize, kSidebarIconSize);
      // 账号行：头像 32 → 36（+4，与整栏同比例；用户口语里的「44 → 48」
      // 与代码基线不一致，这里以基线 32 为准按 kSidebarScale 放大）。
      expect(kAccountAvatarSize, 36);
      expect(kAccountAvatarSize, closeTo(32 * kSidebarScale, 1e-9));
      expect(kAccountBarHeight, closeTo(40 * kSidebarScale, 1e-9));
      expect(kAccountMoreButtonSize, closeTo(36 * kSidebarScale, 1e-9));
      expect(kBrandToggleButtonSize, closeTo(28 * kSidebarScale, 1e-9));
    });

    test('P3：字号沿 DswTokens 阶梯上一档（不乘 1.125）', () {
      expect(kSidebarTitleFontSize, DswTokens.fontSizeM, reason: '14 → 16');
      expect(kSidebarTitleLineHeight, DswTokens.lineHeightM, reason: '22 → 28');
      expect(kSidebarPinSize, closeTo(14 * kSidebarScale, 1e-9));
      expect(kSidebarHintFontSize, DswTokens.fontSizeXs, reason: '12 → 13');
      // 侧栏里不允许再直接写裸 fontSizeS / iconSize（统一走本文件）。
    });

    test('5 个工具区入口的 id/label/顺序（官方源码常量）', () {
      expect(
        kSidebarPanelEntries.map((SidebarPanelEntry e) => (e.id, e.label)),
        <(String, String)>[
          ('plugins', '插件'),
          ('dsh-market', '插件市场'),
          ('schedules', '自动化任务'),
          ('mnemon', '记忆系统'),
        ],
      );
      expect(kSidebarPanelMoreId, 'more');
      expect(kSidebarPanelMoreLabel, '更多');
    });

    test('5 行图标映射到官方常量', () {
      expect(sidebarPanelIconFor('plugins'), same(DswIcons.pluginPinwheelOutlineRegular));
      expect(sidebarPanelIconFor('dsh-market'), same(DswIcons.marketLogo));
      expect(sidebarPanelIconFor('schedules'), same(DswIcons.clockOutlineRegular));
      expect(sidebarPanelIconFor('mnemon'), same(DswIcons.brainOutlineRegular));
      expect(sidebarPanelIconFor('more'), same(DswIcons.appsAddOutlineRegular));
    });
  });
}
