/// 工具区（全局面板入口列表）：官方 **5 行平铺**。
///
/// 官方结构（`SidebarRoot.tsx:417-445` + `SidebarRoot.module.css:708-721`）：
/// ```
/// nav.panelList                 ← gap 2, margin-bottom 8
/// └─ div.panelEntry * n         ← border-inline 3px transparent, radius-md
///    └─ button.panelRow         ← min-height 32, padding 5px (12-3), gap 6
///       ├─ span.panelGlyph      ← 16（wide）图标
///       └─ span.panelTitle      ← 面板名
/// ```
/// ## 用户决策 #4 / #5 / #6 / U2 / U6（2026-11-29）与 F2（0.1.5）
///
/// * **5 行平铺，不展开子行**（删掉上轮的 `kPluginSubEntries` 展开）；
/// * 每行点击 → [onPanelTap] 把 [SidebarPanelEntry] 交给壳层，壳层用
///   `buildPanelOpenScript(panelId)` 注入 WebView；
/// * 「更多」= 弹菜单（首版空），不走 [onPanelTap]；
/// * **U2**：5 行文字一律 [DswTokens.textPrimary]，不再按「注册/未注册」置灰；
/// * **U6**：删除选中态（官方 `.panelEntryActive` 的底色），只留按压/悬停反馈；
/// * **F2（0.1.5 真机反馈）**：**不再查 `sidebarPanelsProvider`**。U3 的
///   「未注册就不跳、弹未安装提示」在真机上误判（装了 `dshmarket` / `dsh-mnemon`
///   也提示未安装 —— 该表只覆盖 `session/list` + boot 图 / 桥接，读不到可选插件
///   注册的 `sidebar.panellist`）。用户决策：点下去直接交给壳层跳转，
///   **失败再由壳层提示**。
///
/// ## 五个入口的 panel id 出处（全部是官方源码里的常量）
///
/// | 行 | panel id | 出处 |
/// |---|---|---|
/// | 插件 | `plugins` | `dsh-client-ui-plugin-manager/src/client/index.ts:167-173`（`PANEL_ID = 'plugins'`, order 0） |
/// | 插件市场 | `dsh-market` | `dshmarket/client/client.js` `SIDEBAR_PANEL_ID = "dsh-market"`（order 1，`label: () => t('nav')` = 「插件市场」） |
/// | 自动化任务 | `schedules` | `dsh-client-ui-schedule/src/client/index.ts:240-247`（`PANEL_ID = 'schedules'`, order 10） |
/// | 记忆系统 | `mnemon` | `dsh-mnemon/lib/client.js` `const _d = 'mnemon'`；`slots.register({name:'sidebar.panellist', id:'mnemon', order:30, label:()=>t('tab.label')})`（zh `记忆系统`） |
/// | 更多 | —（弹菜单） | `SidebarRoot.tsx:124` `PanelMoreMenu`，glyph = `IconAppsAddOutlineRegular` |
library;

import 'package:material_ui/material_ui.dart';

import '../../api/sidebar_registry.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';
import 'sidebar_row.dart';

/// 工具区的 5 个入口（**硬编码**，顺序即官方参考图的自上而下顺序）。
///
/// 图标常量名 = 官方组件名 camelCase（见 `lib/theme/README.md` 的图标清单）：
/// `pluginPinwheelOutlineRegular` / `marketLogo` / `clockOutlineRegular` /
/// `brainOutlineRegular` / `appsAddOutlineRegular`。
const List<SidebarPanelEntry> kSidebarPanelEntries = [
  SidebarPanelEntry(id: 'plugins', order: 0, label: '插件', source: 'static'),
  SidebarPanelEntry(id: 'dsh-market', order: 1, label: '插件市场', source: 'static'),
  SidebarPanelEntry(id: 'schedules', order: 10, label: '自动化任务', source: 'static'),
  SidebarPanelEntry(id: 'mnemon', order: 30, label: '记忆系统', source: 'static'),
];

/// 「更多」这一行的 id（不进 `sidebarPanellist` 注册表，点击弹菜单）。
const String kSidebarPanelMoreId = 'more';

/// 「更多」这一行的文案。
const String kSidebarPanelMoreLabel = '更多';

/// 面板 id → 官方图标数据。
///
/// 5 个入口的图标都取自官方组件（见 `lib/theme/README.md`）：
/// * `plugins` → `IconPluginPinwheelOutlineRegular`（`PluginsPanelIcon.tsx`）
/// * `dsh-market` → `MarketLogo`（`dshmarket` 的 `market-mark.ts`）
/// * `schedules` → `IconClockOutlineRegular`（`TaskManagerIcon.tsx`）
/// * `mnemon` → `dsh-mnemon` 的内联 `Pc`（大脑）
/// * `more` → `IconAppsAddOutlineRegular`（`SidebarRoot.tsx:136`）
DswIconData sidebarPanelIconFor(String panelId) => switch (panelId) {
  'plugins' => DswIcons.pluginPinwheelOutlineRegular,
  'dsh-market' => DswIcons.marketLogo,
  'schedules' => DswIcons.clockOutlineRegular,
  'mnemon' => DswIcons.brainOutlineRegular,
  kSidebarPanelMoreId => DswIcons.appsAddOutlineRegular,
  _ => DswIcons.pluginPinwheelOutlineRegular,
};

/// 工具区：官方 5 行平铺。
///
/// F2：本组件**不读任何注册表**（`sidebarPanelsProvider` 已不再参与判定），
/// 点击一律交给 [onPanelTap]，由壳层注入 JS 后按返回值决定是否提示失败。
class PanelList extends StatelessWidget {
  const PanelList({super.key, this.onPanelTap});

  /// 点某个面板入口：把该入口交给壳层（壳层注入 `buildPanelOpenScript`）。
  ///
  /// **「更多」不触发本回调**（它弹的是菜单）。
  final void Function(SidebarPanelEntry entry)? onPanelTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in kSidebarPanelEntries) ...[
          _PanelRow(
            key: ValueKey<String>('panelRow-${entry.id}'),
            entry: entry,
            icon: sidebarPanelIconFor(entry.id),
            onTap: onPanelTap == null ? null : () => onPanelTap!(entry),
          ),
          const SizedBox(height: kPanelRowGap),
        ],
        _MoreRow(
          label: kSidebarPanelMoreLabel,
          icon: sidebarPanelIconFor(kSidebarPanelMoreId),
        ),
      ],
    );
  }
}

/// 一行工具区入口（`min-height 32`、`padding 5px 9px`、`gap 6`）。
class _PanelRow extends StatelessWidget {
  const _PanelRow({
    super.key,
    required this.entry,
    required this.icon,
    required this.onTap,
  });

  final SidebarPanelEntry entry;
  final DswIconData icon;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    // U2：**所有行**都用主文字色，不再按注册与否置灰。
    // 可点击性由点击时的反馈决定（壳层注入 JS 的返回值）。
    final Color foreground = t.textPrimary;
    return SidebarRow(
      height: kPanelRowHeight,
      semanticLabel: entry.label,
      onTap: onTap,
      child: Row(
        children: [
          SidebarRowGlyph(
            child: DswIcon(icon, size: kPanelIconSize, color: foreground),
          ),
          const SizedBox(width: kSidebarLabelGap),
          Expanded(
            child: SidebarRowTitle(
              entry.label,
              color: foreground,
              // F2（0.1.9 真机反馈）：行文字再细一档 —— w400 → w300 →（0.1.10）**w350**。
              // 只动工具区与会话行的行标题；品牌名 600、账号栏不动。
              weight: kSidebarRowTitleWeight,
            ),
          ),
        ],
      ),
    );
  }
}

/// 「更多」行：点击弹一个菜单（首版空，只有一行说明）。
class _MoreRow extends StatelessWidget {
  const _MoreRow({required this.label, required this.icon});

  final String label;
  final DswIconData icon;

  Future<void> _showMenu(BuildContext context) async {
    final t = DswTokens.of(Theme.of(context).brightness);
    final box = context.findRenderObject() as RenderBox?;
    final Offset anchor = box == null ? Offset.zero : box.localToGlobal(box.size.bottomLeft(Offset.zero));
    await showMenu<void>(
      context: context,
      color: t.bgMenu,
      position: RelativeRect.fromLTRB(
        anchor.dx,
        anchor.dy,
        anchor.dx + 1,
        anchor.dy + 1,
      ),
      items: [
        PopupMenuItem<void>(
          enabled: false,
          height: DswTokens.rowMinHeight,
          child: Text(
            '暂无更多面板',
            style: TextStyle(color: t.textTertiary, fontSize: DswTokens.fontSizeS),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    return SidebarRow(
      key: const ValueKey<String>('panelRow-$kSidebarPanelMoreId'),
      height: kPanelRowHeight,
      semanticLabel: label,
      onTap: () => _showMenu(context),
      child: Row(
        children: [
          SidebarRowGlyph(child: DswIcon(icon, size: kPanelIconSize, color: t.textPrimary)),
          const SizedBox(width: kSidebarLabelGap),
          Expanded(
            child: SidebarRowTitle(label, weight: kSidebarRowTitleWeight),
          ),
        ],
      ),
    );
  }
}
