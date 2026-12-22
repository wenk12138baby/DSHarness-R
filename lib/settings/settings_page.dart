/// 设置页首页（0.1.7 按用户定版图重做）。
///
/// 结构 = 吸顶顶栏 + 页内大标题「设置」+ 官方字标 + 账号卡片 + 三组入口
/// （「设备与权限」「主机设置」两组带标题，关于 / 退出主机登录各占一张无标题
/// 卡片）。**首页两态（已登录 / 未登录）的差异只有账号卡片**，其余完全一致。
///
/// ## 与旧首页的差别（用户决策）
///
/// 1. 旧的「主题三态」`ThemeModeSelector` 从首页**移除**（定版图里没有它）。
///    组件文件保留不动，等「通用设置」二级页接（见 `remote_settings_page.dart`
///    里已在用）。
/// 2. **0.1.9 起 10 行全部接线**（用户真机反馈「所有选项二级页打不开都提示
///    制作中」）：
///    - 原生二级页：账号卡片 → `AccountPage`、远程主机 → `HostsPage`、
///      系统权限 → `PermissionsPage`（占位页）、关于 → `AboutPage`、
///      第三方插件 → `ThirdPartyPluginsPage`；
///    - 视觉欺骗：通用设置 / 模型 / Agent 预设 / 内置插件 4 行借官方设置面板
///      （见 `lib/shell/official_settings_bridge.dart`），一级页只发一个
///      「打开某分区」的请求，导航状态机在 `lib/shell/app_shell.dart`；
///    - 退出主机登录：底部弹层（未变）。
/// 3. 搜索槽已按用户决策**取消**（M1），原位改为官方字标
///    `HarnessWordmark`（`assets/branding/harness_wordmark.svg` 转 Dart Path，
///    见 `widgets/harness_wordmark.dart`）；深色下自动换浅色字。
/// 4. 页内加 24/600 大标题「设置」，上滑时居中 17/600 标题渐显、大标题渐隐；
///    到顶 / 到底仍可拖（`BouncingScrollPhysics`）。
///
/// ## 顺序的唯一来源
///
/// [kSettingsSections]（每项 = 一行）与 [kSettingsGroups]（每组 = 一张卡片）
/// 是首页渲染与测试断言的唯一数据源，改顺序只改这两个表。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../host/host_providers.dart';
import '../shell/dsw_context.dart';
import '../shell/official_settings_bridge.dart'
    show
        OfficialSettingsOpenRequest,
        OfficialSettingsReturnTo,
        kOfficialSettingsNotReadySheetMessage,
        kOfficialSettingsNotReadyTitle,
        officialSettingsOpenRequestProvider;
import '../shell/official_settings_providers.dart'
    show officialSettingsAvailableProvider, waitForOfficialSettingsReady;
import '../theme/dsw_tokens.dart';
import 'about/about_page.dart';
import 'account/account_page.dart';
import 'host/hosts_page.dart';
import 'permissions/permissions_page.dart';
import 'plugins/third_party_plugins_page.dart';
import 'widgets/dsh_bottom_sheet.dart';
import 'widgets/harness_wordmark.dart';
import 'widgets/settings_home.dart';
import 'widgets/settings_footer_note.dart';
import 'widgets/settings_version_line.dart';
import 'widgets/settings_icons.dart';

/// 首页上的一个入口行。
///
/// `builder`/`onTap` 都不再持有二级页跳转：定版阶段全部留空，等用户把二级页
/// 做好后在这里接 `Navigator.push` 即可（[SettingsSectionEntry.id] 就是稳定的
/// 接线点）。
@immutable
class SettingsSectionEntry {
  const SettingsSectionEntry({
    required this.id,
    required this.label,
    required this.icon,
    required this.order,
    required this.groupId,
  });

  /// 稳定 id（测试与将来接二级页都用它）。
  final String id;

  /// 行文案。
  final String label;

  /// 行首图标（`assets/settings-icons/` 转出来的 Dart Path）。
  final SettingsIconData icon;

  /// 组内排序（升序）。
  final int order;

  /// 所属分组 id，见 [kSettingsGroups]。
  final String groupId;
}

/// 首页的一张卡片 / 一个分组。
@immutable
class SettingsGroupEntry {
  const SettingsGroupEntry({
    required this.id,
    required this.title,
    required this.showChevron,
    required this.gapBefore,
  });

  final String id;

  /// 分组标题；空串表示这张卡片**没有标题**（关于 / 退出主机登录）。
  final String title;

  /// 组内行是否显示右侧箭头（退出主机登录没有箭头）。
  final bool showChevron;

  /// 与上一张卡片的间距。设计语言 §4：段间留白 **有段标题 24 / 无段标题 32**。
  final double gapBefore;
}

/// 分组表（顺序 = 定版图自上而下）。
///
/// `gapBefore` 逐项对照预览站 `app_17k03pk2k5p` 的外层包裹：
///
/// | 组 | 预览站包裹 | 间距 |
/// | --- | --- | --- |
/// | 设备与权限 | `.section-plain{margin-top:10px}` + 段标题 `margin-top:0` | 10 |
/// | 主机设置 | 无包裹 class（段标题自带 `margin:24px 0 8px 4px`） | 24 |
/// | 关于 | `.section-plain.last{margin-top:32px}` | 32 |
/// | 退出主机登录 | `.section-exit{margin-top:32px}` | 32 |
const List<SettingsGroupEntry> kSettingsGroups = [
  SettingsGroupEntry(
    id: 'device-permission',
    title: '设备与权限',
    showChevron: true,
    gapBefore: SettingsHomeMetrics.sectionGapPlain,
  ),
  SettingsGroupEntry(
    id: 'host-settings',
    title: '主机设置',
    showChevron: true,
    gapBefore: SettingsHomeMetrics.sectionGapWithTitle,
  ),
  SettingsGroupEntry(
    id: 'about',
    title: '',
    showChevron: true,
    gapBefore: SettingsHomeMetrics.sectionGapWithoutTitle,
  ),
  SettingsGroupEntry(
    id: 'exit',
    title: '',
    showChevron: false,
    gapBefore: SettingsHomeMetrics.sectionGapExit,
  ),
];

/// 入口表（**唯一顺序来源**）：9 行，顺序即定版图。
const List<SettingsSectionEntry> kSettingsSections = [
  SettingsSectionEntry(
    id: 'remote-host',
    label: '远程主机',
    icon: SettingsIcons.remoteHost,
    order: 10,
    groupId: 'device-permission',
  ),
  SettingsSectionEntry(
    id: 'system-permission',
    label: '系统权限',
    icon: SettingsIcons.systemPermission,
    order: 20,
    groupId: 'device-permission',
  ),
  SettingsSectionEntry(
    id: 'general',
    label: '通用设置',
    icon: SettingsIcons.generalSettings,
    order: 30,
    groupId: 'host-settings',
  ),
  SettingsSectionEntry(
    id: 'models',
    label: '模型',
    icon: SettingsIcons.model,
    order: 40,
    groupId: 'host-settings',
  ),
  SettingsSectionEntry(
    id: 'agent-presets',
    label: 'Agent 预设',
    icon: SettingsIcons.agentPreset,
    order: 50,
    groupId: 'host-settings',
  ),
  SettingsSectionEntry(
    id: 'builtin-plugins',
    label: '内置插件',
    icon: SettingsIcons.pluginBuiltin,
    order: 60,
    groupId: 'host-settings',
  ),
  SettingsSectionEntry(
    id: 'third-party-plugins',
    label: '第三方插件',
    icon: SettingsIcons.pluginThirdParty,
    order: 70,
    groupId: 'host-settings',
  ),
  SettingsSectionEntry(
    id: 'about',
    label: '关于',
    icon: SettingsIcons.about,
    order: 80,
    groupId: 'about',
  ),
  SettingsSectionEntry(
    id: 'logout',
    label: '退出主机登录',
    icon: SettingsIcons.logout,
    order: 90,
    groupId: 'exit',
  ),
];

/// 表里新增但还没接线的行用的兜底提示（当前 10 行全部已接线）。
///
/// F5：提示统一走底部弹层（[showDshNoticeSheet]），标题 / 说明分开写。
const String kSettingsComingSoonMessage = '该页面制作中';
const String kSettingsComingSoonTitle = '暂不可用';

/// 一级页行 id → 官方 `settings.section` 分区 id。
///
/// 出处见 `lib/shell/official_settings_bridge.dart` 的
/// [kOfficialSettingsSections]：官方 id 是 `general` / `models` / `plugins` /
/// `agent-presets` / `account`（`dsh-client-ui-settings-*/src/client/index.ts`），
/// 与一级页文案（通用设置 / 模型 / 内置插件 / Agent 预设）不是一一同名，
/// 所以这里显式映射一次。`builtin-plugins` → `plugins` 是唯一一个**名字真的
/// 不一样**的（官方把「内置插件」这个分区叫 `plugins`）。
const Map<String, String> kOfficialSectionIdByRowId = <String, String>{
  'general': 'general',
  'models': 'models',
  'agent-presets': 'agent-presets',
  'builtin-plugins': 'plugins',
};

/// 退出登录确认对话框的标题 / 确认按钮文案。
const String kLogoutDialogTitle = '退出主机登录';
const String kLogoutDialogMessage = '将断开与当前主机的连接并回到引导页。主机配置与令牌会保留，随时可以重新连接。';
const String kLogoutConfirmLabel = '退出';
const String kLogoutCancelLabel = '取消';

/// 设置页首页。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    return Scaffold(
      // 0.1.10：浅色页面底色改用设计语言「浅底 / 占位」的 `#F1F2F5`（纯白留给
      // 卡片），深色仍跟随 `buildDswTheme` 的 `scaffoldBackgroundColor`
      // （= 令牌 bgPrimary）。
      backgroundColor: pageBackground(context),
      body: SafeArea(
        // 顶部大标题「设置」24/600 + 官方字标；搜索框已按用户决策移除（M1）。
        // 滚动骨架（吸顶顶栏渐显 / 到顶到底回弹 / 底边渐隐）全在
        // `SettingsHomeScrollView` 里，见 `widgets/settings_home.dart`。
        child: SettingsHomeScrollView(
          title: '设置',
          // 预览站 `.brand-logo{height:26px;width:auto}`：按原件 187:24 等比，
          // 高固定 26 → 宽 202.67（仍远小于 390 屏的内容区 358）。
          wordmark: const HarnessWordmark(width: SettingsHomeMetrics.wordmarkWidth),
          children: [
            // 账号卡 + 下方半行连接状态，**同一张卡**（预览站在同一个
            // `.group` 里）。连接状态用 16 的分隔线内缩（无图标列）。
            SettingsGroupCard(
              // F6：账号卡是**唯一**保留行间分隔线的卡片
              // （预览站 `.conn::before{left:16px;right:16px}`，两侧都内缩）。
              showDividers: true,
              dividerInset: SettingsHomeMetrics.cardPaddingX,
              dividerRightInset: SettingsHomeMetrics.cardPaddingX,
              children: [
                SettingsAccountSection(onTap: () => _push(context, const AccountPage())),
                const SettingsConnectionSection(),
              ],
            ),
            for (final group in kSettingsGroups) _group(context, ref, group, t),
            // 0.2.0：底部居中小字两行（应用名 + 版本号，运行时读，不写死）。
            const SettingsFooterNote(
              line1: kAppName,
              line2: '',
              line2Widget: SettingsVersionLine(),
            ),
          ],
        ),
      ),
    );
  }

  /// 渲染一个分组：可选标题 + 一张白卡（行按 order 升序）。
  Widget _group(BuildContext context, WidgetRef ref, SettingsGroupEntry group, DswTokens t) {
    final rows = [...kSettingsSections.where((s) => s.groupId == group.id)]
      ..sort((a, b) => a.order.compareTo(b.order));
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: group.gapBefore),
        if (group.title.isNotEmpty) SettingsSectionLabel(title: group.title, topPadding: 0),
        SettingsGroupCard(
          children: [
            for (final row in rows)
              SettingsHomeRow(
                label: row.label,
                icon: row.icon,
                showChevron: group.showChevron,
                onTap: () => _onRowTap(context, ref, row),
              ),
          ],
        ),
      ],
    );
  }

  /// 一级页 10 行的**唯一接线点**。
  ///
  /// 顺序 / 分组 / 样式都不在这里改：`kSettingsSections` 仍是唯一顺序来源，
  /// 本方法只按 [SettingsSectionEntry.id] 决定点了去哪。
  void _onRowTap(BuildContext context, WidgetRef ref, SettingsSectionEntry row) {
    switch (row.id) {
      // ── 原生二级页 ──────────────────────────────────────────────────────
      case 'remote-host':
        _push(context, const HostsPage());
      case 'system-permission':
        _push(context, const PermissionsPage());
      case 'about':
        _push(context, const AboutPage());
      case 'third-party-plugins':
        _push(context, const ThirdPartyPluginsPage());
      case 'logout':
        unawaited(_confirmLogout(context, ref));

      // ── 视觉欺骗：借官方面板 ────────────────────────────────────────────
      // 5 个官方分区（通用设置 / 模型 / Agent 预设 / 内置插件 / 账号）都在官方面板
      // 里已经做好，这里只发一个「请壳层打开某个分区」的请求。
      case 'general':
      case 'models':
      case 'agent-presets':
      case 'builtin-plugins':
        unawaited(_openOfficialSection(context, ref, row));
      default:
        // 表里新增但还没接线的行：明确提示，而不是静默（F5：走底部弹层）。
        unawaited(
          showDshNoticeSheet(
            context,
            title: kSettingsComingSoonTitle,
            description: '${row.label}：$kSettingsComingSoonMessage',
          ),
        );
    }
  }

  /// 原生二级页跳转。
  void _push(BuildContext context, Widget page) => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => page),
  );

  /// 「视觉欺骗」入口：让壳层打开官方面板的对应分区。
  ///
  /// ## F5（0.1.9 真机反馈）：就绪判定不再「一下就否」
  ///
  /// 旧逻辑：`officialSettingsAvailableProvider` 为 false 立刻提示打不开。
  /// 真机上用户往往在 `onPageFinished` 之前就点了，于是「点了打不开」。
  ///
  /// 现在：
  /// 1. 已就绪 → 立刻发请求；
  /// 2. 未就绪 → **等最多 3s**（[waitForOfficialSettingsReady]），期间一旦
  ///    `webViewReadyProvider` 置 true 就继续发请求；
  /// 3. 3s 后仍未就绪 → 底部弹层「聊天页尚未就绪，请稍后重试」。
  ///
  /// 失败原因（面板没打开 vs 分区不存在）由壳层分类，见
  /// `OfficialSettingsBridge.enter` 的返回码。
  Future<void> _openOfficialSection(
    BuildContext context,
    WidgetRef ref,
    SettingsSectionEntry row,
  ) async {
    final bool ready =
        ref.read(officialSettingsAvailableProvider) ||
        await waitForOfficialSettingsReady(ref.container);
    if (!ready) {
      if (!context.mounted) return;
      await showDshNoticeSheet(
        context,
        title: kOfficialSettingsNotReadyTitle,
        description: kOfficialSettingsNotReadySheetMessage,
      );
      return;
    }
    if (!context.mounted) return;
    // 一级页这 5 行都来自官方面板，label 与官方文案一致（见
    // `kOfficialSettingsSections`）；点 navCell 用的就是它。
    ref.read(officialSettingsOpenRequestProvider.notifier).request(
      OfficialSettingsOpenRequest(
        sectionId: kOfficialSectionIdByRowId[row.id] ?? row.id,
        sectionLabel: row.label,
        returnTo: OfficialSettingsReturnTo.first,
      ),
    );
  }

  /// 「退出主机登录」：确认 → 断开当前主机 → 回引导页。
  ///
  /// 只清 `activeHostProvider`（`clear()` 会顺手清掉「上次激活」记录），
  /// **不删** `HostRepository` 里的主机配置与令牌，所以随时能重新连接。
  /// `connectionStateProvider` 监听 `activeHostProvider`，state 归 null 时自己
  /// 回落 `NoHost`；`connectedClientProvider` 随之销毁并 close 客户端。
  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    // 统一底部弹层（S3）：确认类弹窗一律走 `showDshBottomSheet`，不再用 AlertDialog。
    final confirmed = await showDshBottomSheet(
      context,
      title: kLogoutDialogTitle,
      description: kLogoutDialogMessage,
      barrierLabel: '关闭$kLogoutDialogTitle确认',
      actions: const [
        DshSheetAction(label: kLogoutCancelLabel, value: false),
        DshSheetAction(label: kLogoutConfirmLabel, value: true, isConfirm: true),
      ],
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(activeHostProvider.notifier).clear();
    if (!context.mounted) return;
    // 关掉设置页，露出下面的 `AppShell`（此时已因 NoHost 切回引导页）。
    Navigator.of(context).maybePop();
  }
}
