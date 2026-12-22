/// 「第三方插件」二级页：从官方面板动态读分区清单，生成插件入口。
///
/// ## 为什么要「取最新插件列表」
///
/// 第三方插件在官方设置面板里注册自己的 `settings.section`
/// （规格 §7.2 的 `ctx.configForms.whileServed([NS, ...])`），它们的 id 与
/// label **只有官方 web 运行时才知道**（App 侧没有对应 RPC，见
/// `lib/settings/namespaces.dart` 的文件头）。所以这一页的第一行固定是
/// 「获取最新插件列表」：点一次 → 后台把官方面板挂起来（`visibility:hidden`）
/// → 读 navCell → `postMessage` 回 Dart → 过滤掉官方固定分区 → 生成插件行。
///
/// ## 为什么不缓存到磁盘
///
/// 插件是**主机侧**的事实，换主机就完全变了。所以 [thirdPartySectionsProvider]
/// `ref.watch(chatControllerProvider)`：换主机 / 重连时自动重建、自动回到
/// 「还没获取」的空态。
///
/// ## 点某个插件之后
///
/// ## F8（0.1.9 真机反馈）：结构改为「远程主机页」那一套
///
/// 原来标题 / 副标题塞在 `SettingsScaffold` 的页头里，而且「获取」与插件行
/// 混在同一个滚动流里、没有分区概念。用户要求按远程主机页重排：
///
/// ```text
/// ‹ 返回                              ← 60 高页头，只有返回键
/// 第三方插件                          ← 大标题 24/600 左对齐（页头下方）
/// 从当前主机的官方设置面板读取          ← 副标题 12 灰
/// ┌ 获取最新插件列表（转圈态）┐          ← 一张卡（固定首行）
/// 插件列表                            ← 卡片**下方**的段标题（13/400 次要色）
/// ┌ 插件 1 › ┐                       ← 插件行另一张卡，一卡无分隔线（F6）
/// └ 插件 2 › ┘
/// ```
///
/// 空态规则：**没获取过** → 只显示获取卡，不出现「插件列表」分区；
/// **获取了但为空** → 显示「插件列表」分区 + 空态文案。
///
/// 走与一级页「通用设置 / 模型 / …」完全同一条路：写
/// [officialSettingsOpenRequestProvider]，由壳层 `app_shell.dart` 执行
/// 「pop 本页 → 打开面板 → 显示 → select(分区) → 盖原生页头」，并把
/// `returnTo` 标成 [OfficialSettingsReturnTo.thirdParty]，于是返回时**回本页**
/// 而不是一级页。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../chat/chat_page.dart' show chatControllerProvider;
import '../../shell/dsw_context.dart';
import '../../shell/official_settings_bridge.dart'
    show
        OfficialSectionEntry,
        OfficialSettingsException,
        OfficialSettingsOpenRequest,
        OfficialSettingsReturnTo,
        kOfficialSettingsNotReadyMessage,
        officialSettingsOpenRequestProvider;
import '../../shell/official_settings_providers.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../host/host_style.dart';
import '../host/hosts_page.dart' show HostPageHeader;
import '../widgets/settings_home.dart';
import '../widgets/settings_icons.dart';
import '../widgets/settings_ui.dart';

/// 首行文案（固定第一行，测试断言）。
const String kFetchPluginsLabel = '获取最新插件列表';

/// 空态文案。
const String kThirdPartyEmptyMessage = '还没有第三方插件注册设置页';

/// 本页大标题的 key（F8：断言它在页头下方）。
const Key kThirdPartyLargeTitleKey = ValueKey<String>('third-party-large-title');

/// 分区标题「插件列表」的 key（F8：断言它在获取卡之后）。
const Key kThirdPartySectionTitleKey = ValueKey<String>('third-party-section-title');

/// 本页标题。
const String kThirdPartyPageTitle = '第三方插件';

/// 副标题（`.page-sub` 12 灰）。
const String kThirdPartyPageSubtitle = '从当前主机的官方设置面板读取';

/// 插件列表的分区标题（在「获取」卡**下方**，13/400 次要色）。
const String kThirdPartySectionTitle = '插件列表';

// ───────────────────────────────────────────────────────────────────────────
// Provider
// ───────────────────────────────────────────────────────────────────────────

/// 第三方分区清单。
///
/// - `AsyncValue.loading`：正在取（首行转圈）；
/// - `data([])`：取到了但没有第三方分区（空态）；
/// - `data([...])`：插件行；
/// - `error`：取失败了（首行下面给提示，可重点一次）。
final thirdPartySectionsProvider =
    AsyncNotifierProvider<ThirdPartySectionsNotifier, List<OfficialSectionEntry>>(
      ThirdPartySectionsNotifier.new,
      name: 'thirdPartySections',
    );

/// [thirdPartySectionsProvider] 的实现。
class ThirdPartySectionsNotifier extends AsyncNotifier<List<OfficialSectionEntry>> {
  /// 用户已经点过「获取最新插件列表」吗。
  ///
  /// `state` 只有 `AsyncValue<List>` 一个维度，没法表达「还没取过」与
  /// 「取了但是空的」—— 但页面上这两者要显示不同的东西（前者什么都不显示，
  /// 后者显示 [`kThirdPartyEmptyMessage`]）。所以额外用这个普通字段区分；
  /// 它在 [build] 里归零，于是换主机时一起复位。
  bool fetched = false;

  @override
  Future<List<OfficialSectionEntry>> build() async {
    // 换主机 / 重连 → 重建 → 回到「还没获取」的空态（不自动重拉：
    // 取清单要临时打开官方面板，不该在用户没点的时候发生）。
    ref.watch(chatControllerProvider);
    fetched = false;
    return const <OfficialSectionEntry>[];
  }

  /// 取一次最新清单（首行点击）。
  ///
  /// 失败时把错抛给 `state`（页面据此提示），但**不抛出方法外** —— 调用方是
  /// 一个 `onTap`，异常无处可去。
  Future<void> fetch() async {
    final bridge = ref.read(officialSettingsBridgeProvider);
    if (bridge == null) {
      state = AsyncError<List<OfficialSectionEntry>>(
        const OfficialSettingsException(kOfficialSettingsNotReadyMessage),
        StackTrace.current,
      );
      return;
    }
    state = const AsyncLoading<List<OfficialSectionEntry>>();
    try {
      final List<OfficialSectionEntry> sections = await bridge.fetchSections();
      fetched = true;
      state = AsyncData<List<OfficialSectionEntry>>(sections);
    } on Object catch (error, stack) {
      fetched = true;
      state = AsyncError<List<OfficialSectionEntry>>(error, stack);
    }
  }
}

// ───────────────────────────────────────────────────────────────────────────
// 页面
// ───────────────────────────────────────────────────────────────────────────

/// 「第三方插件」二级页。
class ThirdPartyPluginsPage extends ConsumerWidget {
  const ThirdPartyPluginsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    final AsyncValue<List<OfficialSectionEntry>> sections = ref.watch(thirdPartySectionsProvider);
    // 「还没取过」时不显示空态（否则一进页面就说「没有第三方插件」，误导）。
    final bool fetched = ref.watch(thirdPartySectionsProvider.notifier).fetched;
    final bool busy = sections.isLoading;
    final List<OfficialSectionEntry> plugins = sections.value ?? const <OfficialSectionEntry>[];

    // F8：什么时候出现「插件列表」分区 —— 取过（成功或失败）或者正在取。
    final bool showListSection = fetched || busy;

    return Scaffold(
      backgroundColor: SettingsHomeColors.of(context).background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // 页头 60 高、只有返回键（与远程主机页同一个组件）。
            const HostPageHeader(),
            // 大标题 + 副标题移到页头**下方**（F8）。
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: HostPageMetrics.pagePaddingX),
              child: _ThirdPartyPageTitle(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  HostPageMetrics.pagePaddingX,
                  0,
                  HostPageMetrics.pagePaddingX,
                  HostPageMetrics.pagePaddingBottom,
                ),
                children: <Widget>[
                  // 获取卡：固定首行，单独一张卡。
                  SettingsGroupCard(
                    children: <Widget>[
                      _FetchRow(
                        busy: busy,
                        onTap: busy
                            ? null
                            : () => ref.read(thirdPartySectionsProvider.notifier).fetch(),
                      ),
                    ],
                  ),
                  if (sections.hasError) ...<Widget>[
                    const SizedBox(height: DswTokens.space12),
                    SettingsEmptyState(
                      message: _errorText(sections.error!),
                      icon: DswIcon(DswIcons.warning, size: 24, color: t.textCaption),
                    ),
                  ],
                  // 分区标题在获取卡**下方**（F8），与「DSH 主机」同规格。
                  if (showListSection) ...<Widget>[
                    const _SectionLabel(kThirdPartySectionTitle),
                    if (plugins.isNotEmpty)
                      // 一卡无分隔线（F6）。
                      SettingsGroupCard(
                        children: <Widget>[
                          for (final OfficialSectionEntry entry in plugins)
                            _PluginRow(
                              entry: entry,
                              onTap: () => _openSection(context, ref, entry),
                            ),
                        ],
                      )
                    else if (!busy && !sections.hasError)
                      SettingsEmptyState(
                        icon: DswIcon(DswIcons.plugins, size: 24, color: t.textCaption),
                        message: kThirdPartyEmptyMessage,
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 点某个插件 → 交给壳层同一条「官方设置场景」通道（返回时回本页）。
  void _openSection(BuildContext context, WidgetRef ref, OfficialSectionEntry entry) {
    ref.read(officialSettingsOpenRequestProvider.notifier).request(
      OfficialSettingsOpenRequest(
        sectionId: entry.id,
        sectionLabel: entry.label,
        returnTo: OfficialSettingsReturnTo.thirdParty,
      ),
    );
  }

  /// 错误文案：桥自己抛的都已经是给人看的短句，其余兜一层。
  static String _errorText(Object error) {
    if (error is OfficialSettingsException) return error.message;
    return '读取插件列表失败：$error';
  }
}

/// 大标题 + 副标题（与远程主机页 `.page-title` / `.page-sub` 同规格）。
class _ThirdPartyPageTitle extends StatelessWidget {
  const _ThirdPartyPageTitle();

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: HostPageMetrics.titleTopGap),
            child: Text(
              kThirdPartyPageTitle,
              key: kThirdPartyLargeTitleKey,
              style: TextStyle(
                fontSize: HostPageMetrics.titleSize,
                fontWeight: DswTokens.weightSemiBold,
                letterSpacing: HostPageMetrics.titleLetterSpacing,
                color: colors.textPrimary,
                height: 1.2,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              top: HostPageMetrics.titleBottomGap,
              bottom: HostPageMetrics.subtitleBottomGap,
            ),
            child: Text(
              kThirdPartyPageSubtitle,
              style: TextStyle(
                fontSize: HostPageMetrics.subtitleSize,
                fontWeight: DswTokens.weightRegular,
                color: colors.textSecondary,
                height: HostPageMetrics.subtitleLineHeight,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 段标题（13/400 次要色，左缩进 4，与卡片间距 8）—— 与一级页 / 远程主机页同源。
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(
        top: SettingsHomeMetrics.sectionGapWithTitle,
        bottom: SettingsHomeMetrics.sectionLabelGap,
        left: DswTokens.space4,
      ),
      child: Text(
        text,
        key: kThirdPartySectionTitleKey,
        style: TextStyle(
          fontSize: DswTokens.fontSizeXs,
          fontWeight: DswTokens.weightRegular,
          color: colors.textSecondary,
          height: 1,
        ),
      ),
    );
  }
}

/// 首行「获取最新插件列表」（固定第一行，有转圈态）。
///
/// F8：改用与一级页 `SettingsHomeRow` 同一套几何（行高 60 / 图标 16 / 次要色
/// 箭头），不再用 `DswTokens.rowMinHeight` 那套旧值。
class _FetchRow extends StatelessWidget {
  const _FetchRow({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return SettingsPressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: SettingsHomeMetrics.cardPaddingX),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: SettingsHomeMetrics.iconColumnWidth,
                height: SettingsHomeMetrics.iconColumnWidth,
                child: Center(
                  child: busy
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : DswIcon(DswIcons.refresh, size: SettingsHomeMetrics.rowIconSize, color: colors.rowIcon),
                ),
              ),
              const SizedBox(width: SettingsHomeMetrics.iconGap),
              Expanded(
                child: Text(
                  kFetchPluginsLabel,
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeM,
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textPrimary,
                    height: 1,
                  ),
                ),
              ),
              if (!busy) SettingsHomeChevron(color: colors.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一个第三方插件行（F6：卡内不画分隔线）。
class _PluginRow extends StatelessWidget {
  const _PluginRow({required this.entry, required this.onTap});

  final OfficialSectionEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return SettingsPressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: SettingsHomeMetrics.cardPaddingX),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: SettingsHomeMetrics.iconColumnWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SettingsIcon(
                    SettingsIcons.pluginThirdParty,
                    size: SettingsHomeMetrics.rowIconSize,
                    color: colors.rowIcon,
                  ),
                ),
              ),
              const SizedBox(width: SettingsHomeMetrics.iconGap),
              Expanded(
                child: Text(
                  entry.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeM,
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textPrimary,
                    height: 1,
                  ),
                ),
              ),
              SettingsHomeChevron(color: colors.chevron),
            ],
          ),
        ),
      ),
    );
  }
}
