/// P3（2026-11-29 真机反馈）：侧边栏整体**同比例**放大一点的回归测试。
///
/// 用户反馈「工具区、会话区整体（含文字）偏小，账号行也偏小」。决策是
/// **同比例**放大「一点」—— 不只字号，行高 / 内边距 / 间距 / 图标 / 头像
/// 全部按同一个系数走（[kSidebarScale]），字号沿 `DswTokens` 阶梯上一档。
///
/// 本文件负责：
/// 1. 锁定 [kSidebarScale] 与各派生值的前后对照（防止只改字号不改行高）；
/// 2. 真机尺寸下的溢出回归：78% 抽屉（312dp）与极窄（200dp）都不能溢出；
/// 3. 窄屏兜底不被破坏（品牌字标 `FittedBox(scaleDown)` 等比缩小、极窄时藏账号行 ⋯）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/api/session_repository.dart';
import 'package:deepseek_harness_r/shell/harness_wordmark.dart';
import 'package:deepseek_harness_r/sidebar/sidebar_metrics.dart';
import 'package:deepseek_harness_r/sidebar/widgets/account_bar.dart';
import 'package:deepseek_harness_r/sidebar/widgets/brand_row.dart';
import 'package:deepseek_harness_r/sidebar/widgets/panel_list.dart';
import 'package:deepseek_harness_r/sidebar/widgets/session_row.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import 'sidebar_test_support.dart';

/// 建 client + provider 覆盖（与本目录其它测试同款）。
Future<List<Override>> overridesFor(
  AsyncValue<List<WorkspaceSummary>> workspaces, {
  FakeSidebarHost? host,
}) async {
  final client = await fakeClient(host ?? FakeSidebarHost());
  addTearDown(client.close);
  return sidebarOverrides(client: client, workspaces: workspaces);
}

/// 一条会显示在侧栏里的工作区树（3 条会话，含置顶）。
List<WorkspaceSummary> tree() => [
  workspaceOf('ws-1', '项目工作区', [
    sessionOf('s-1', title: 'dsh 侧边栏改版'),
    sessionOf('s-2', title: '会话切换'),
  ]),
  workspaceOf('ws-2', '另一个很长很长的工作区名字用来压测溢出', [
    sessionOf('s-3', title: '杂项讨论', pinned: true),
  ]),
];

void main() {
  // ── 尺寸对照表 ──────────────────────────────────────────────────────────
  group('P3 尺寸对照：几何值统一 × kSidebarScale', () {
    test('系数 = 1.125，且是唯一的放大来源', () {
      expect(kSidebarScale, 1.125);
      expect(kSidebarScale, 9 / 8);
    });

    test('行高：32 → 36（导航 / 会话 / 工具区 / 工作区标题同源）', () {
      expect(kSidebarRowHeight, 36);
      expect(kPanelRowHeight, 36);
      expect(kWorkspaceRowHeight, 36);
      expect(kSidebarRowHeight, closeTo(32 * kSidebarScale, 1e-9));
    });

    test('图标：16 → 18（工具区 / 会话行 / 品牌收起按钮 / 搜索框一致）', () {
      expect(kSidebarIconSize, 18);
      expect(kPanelIconSize, 18);
      expect(kBrandToggleIconSize, 18);
      expect(kSidebarIconSize, closeTo(16 * kSidebarScale, 1e-9));
      // 图标槽（官方 .slot 20）也跟着放大，不然放大后的图标会被裁。
      expect(kSidebarGlyphHeight, closeTo(20 * kSidebarScale, 1e-9));
      expect(kSidebarGlyphHeight, greaterThan(kSidebarIconSize));
    });

    test('内边距 / 间距：payload 与 paint inset 同比例（不只放字号）', () {
      expect(kSidebarInlinePadding, closeTo(8 * kSidebarScale, 1e-9));
      expect(kSidebarRowPadding, closeTo(12 * kSidebarScale, 1e-9));
      expect(kSidebarLabelGap, closeTo(6 * kSidebarScale, 1e-9));
      expect(kSidebarPaintInset, closeTo(3 * kSidebarScale, 1e-9));
      expect(kSidebarVerticalPadding, closeTo(6 * kSidebarScale, 1e-9));
    });

    test('账号行：头像 32 → 36、行高 40 → 45、⋯ 按钮 24+12 → 40.5', () {
      expect(kAccountAvatarSize, 36);
      expect(kAccountBarHeight, closeTo(40 * kSidebarScale, 1e-9));
      expect(kAccountMoreButtonSize, closeTo(36 * kSidebarScale, 1e-9));
      expect(kAccountNameGap, closeTo((6 + 2) * kSidebarScale, 1e-9));
      // 头像放大后仍必须能塞进账号行（上下留呼吸位）。
      expect(kAccountAvatarSize, lessThan(kAccountBarHeight));
    });

    test('品牌行同比：行高 60 → 67.5、字标高 24 → 27、宽按 187:24 等比', () {
      expect(kSidebarBrandRowHeight, closeTo(60 * kSidebarScale, 1e-9));
      expect(kBrandMarkHeight, closeTo(24 * kSidebarScale, 1e-9));
      expect(kBrandWordmarkWidth, closeTo(kBrandMarkHeight * 187 / 24, 1e-9));
      expect(kBrandToggleButtonSize, closeTo(28 * kSidebarScale, 1e-9));
      // 字标高度必须小于品牌行的可用高度（67.5 - 上下各 9 = 49.5）。
      expect(kBrandMarkHeight, lessThan(kSidebarBrandRowHeight - 18));
      // 27 高 × 7.79 的自然宽约 210.4，远大于行高（窄屏靠 FittedBox 缩小）。
      expect(kBrandWordmarkWidth, greaterThan(kSidebarBrandRowHeight));
    });

    test('搜索行同比：行高 36 → 40.5、输入框 32 → 36、contentPadding 对称', () {
      expect(kSearchRowHeight, closeTo(36 * kSidebarScale, 1e-9));
      expect(kSearchFieldHeight, closeTo(32 * kSidebarScale, 1e-9));
      expect(kSearchFieldHeight, lessThan(kSearchRowHeight));
      expect(
        kSearchFieldContentPadding * 2 + kSidebarTitleLineHeight,
        closeTo(kSearchFieldHeight, 1e-9),
        reason: 'hint 仍然垂直居中（上下 contentPadding 相等）',
      );
    });

    test('抽屉宽度不参与放大（用户 2026-11-28 决策仍是 78% 屏宽）', () {
      expect(kSidebarDefaultWidth, 280);
      expect(kSidebarMinWidth, 264);
      expect(kSidebarMaxWidth, 420);
    });

    test('字号沿 DswTokens 阶梯上一档，不是 × 1.125', () {
      expect(kSidebarTitleFontSize, DswTokens.fontSizeM);
      expect(kSidebarTitleLineHeight, DswTokens.lineHeightM);
      expect(kSidebarTitleFontSize, 16);
      expect(kSidebarHintFontSize, DswTokens.fontSizeXs);
      // 不是 14 × 1.125 = 15.75 这种非阶梯值。
      expect(kSidebarTitleFontSize, isNot(closeTo(14 * kSidebarScale, 1e-9)));
      expect((kSidebarTitleFontSize - 14), inInclusiveRange(1, 2));
    });
  });

  // ── 真机尺寸不溢出 ──────────────────────────────────────────────────────
  group('P3 放大后仍不溢出（78% 抽屉 / 窄屏兜底）', () {
    testWidgets('312dp（400 屏 × 78%）整栏渲染无溢出', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(tree())),
        width: 312,
        size: const Size(400, 800),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: '放大后 78% 抽屉不能溢出');
      // 会话行实际高度 = 放大后的行高。
      final Rect row = tester.getRect(find.byType(SessionRow).first);
      expect(row.height, kSidebarRowHeight);
      expect(row.height, 36);
    });

    testWidgets('工具区 5 行每行都是 36 高，间距同比', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(tree())),
        width: 312,
        size: const Size(400, 800),
      );
      await tester.pumpAndSettle();

      final Finder first = find.byKey(const ValueKey('panelRow-plugins'));
      final Finder second = find.byKey(const ValueKey('panelRow-dsh-market'));
      expect(tester.getSize(first).height, 36);
      expect(
        tester.getRect(second).top - tester.getRect(first).bottom,
        closeTo(kPanelRowGap, 1e-9),
      );
      expect(find.descendant(of: find.byType(PanelList), matching: find.text('记忆系统')),
          findsOneWidget);
    });

    testWidgets('200dp 极窄：字标 scaleDown，不溢出（兜底未被破坏）', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(tree())),
        width: 200,
        size: const Size(400, 800),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(BrandRow.wordmarkKey), findsOneWidget);
      expect(find.byType(HarnessWordmark), findsOneWidget);
      // 等比缩小，不是横向压扁。
      final Rect mark = tester.getRect(find.byType(HarnessWordmark));
      expect(mark.width, lessThanOrEqualTo(kBrandWordmarkWidth));
      expect(mark.width / mark.height, closeTo(kHarnessWordmarkAspectRatio, 0.02));
      expect(find.byKey(BrandRow.toggleKey), findsOneWidget);
    });

    testWidgets('120dp 极窄：账号行藏 ⋯，整行仍可点进设置', (tester) async {
      var settings = 0;
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(tree())),
        width: 120,
        size: const Size(400, 800),
        onSettingsTap: () => settings += 1,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'P3 放大后极窄抽屉也不能溢出');
      expect(find.byKey(AccountBar.moreKey), findsNothing, reason: '先牺牲 ⋯');
      // 行为不变：整行仍然是设置入口。
      await tester.tap(find.text('未登录'));
      await tester.pumpAndSettle();
      expect(settings, 1);
    });

    testWidgets('300dp 正常抽屉：⋯ 仍然在（兜底不能误伤正常宽度）', (tester) async {
      await pumpSidebar(
        tester,
        overrides: await overridesFor(dataTree(tree())),
        width: 300,
        size: const Size(400, 800),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(AccountBar.moreKey), findsOneWidget);
    });
  });
}
