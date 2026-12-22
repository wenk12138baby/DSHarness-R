/// 设置页首页（0.1.7 定版结构 + 设计语言逐条落地）的骨架组件。
///
/// 结构严格按用户定版图（预览站 `app_17jyeghdtbz` 的 DOM/CSS 为 ground truth）：
///
/// ```text
/// ‹ 返回            设置（居中，滚动后渐显）    ← 44 高吸顶顶栏
/// 设置                                ← 24/600 大标题，上滑渐隐
/// [◣◣ deepseek HARNESS ]              ← 官方字标 187×24（原搜索槽位置）
/// ┌───────────────────────────┐
/// │ 账号卡片（已登录 / 未登录）  › │      ← 唯一随登录态变化的区块
/// └───────────────────────────┘
/// 设备与权限                          ← 分组标题 13/400
/// ┌───────────────────────────┐
/// │ 远程主机                  › │
/// │ 系统权限                  › │
/// └───────────────────────────┘
/// 主机设置
/// ┌───────────────────────────┐
/// │ 通用设置 / 模型 / Agent 预设 │
/// │ 内置插件 / 第三方插件       │
/// └───────────────────────────┘
/// ┌───────────────────────────┐
/// │ 关于                      › │      ← 无标题，独立卡片
/// └───────────────────────────┘
/// ┌───────────────────────────┐
/// │ 退出主机登录                │      ← 无标题、无箭头、危险动作（黑色）
/// └───────────────────────────┘
/// ```
///
/// ## 尺寸 / 颜色来源
///
/// 几何全部集中在 [SettingsHomeMetrics]（对应`设计语言.md` §4 与定版图 CSS）。
///
/// 颜色用 [SettingsHomeColors]：**浅色取设计语言 §2 的原始色值**，深色取
/// [DswTokens]（跟随主题，用户 2026-11-28 决策）。令牌里与设计语言不一致的
/// 几个值（主文字 `#0F1115` vs `#18191C`、次文字 `#61666B` vs `#8A8A90`、
/// 卡片描边 `rgba(0,0,0,.16)` vs `#EFF0F3`、分隔线 `rgba(0,0,0,.04)` vs
/// `#EFF0F3`）在浅色下一律**以设计语言为准**，常量放在
/// [SettingsHomeMetrics.light*] 系列里，深色仍走令牌。
library;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/account_repository.dart';
import '../../api/api_providers.dart';
import '../../host/host_providers.dart';
import '../../shell/app_connection.dart';
import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import 'account_subtitle.dart';
import 'harness_wordmark.dart';
import 'scroll_edge_fade.dart';
import 'settings_icons.dart';

/// 大标题的 key（测试用来读它外面那层 [Opacity]）。
const Key kSettingsLargeTitleKey = ValueKey('settings-large-title');

/// 居中页头标题的 key。
const Key kSettingsSmallTitleKey = ValueKey('settings-small-title');

/// 设置首页的滚动骨架（照抄 dsh-Go `session_detail_page.dart` 的结构）：
///
/// ```text
/// CustomScrollView
/// ├─ SliverPersistentHeader(pinned)  ← 44 高顶栏：‹ 返回 + 居中「设置」渐显
/// ├─ SliverToBoxAdapter              ← 大标题「设置」24/600 + 字标（hero，渐隐）
/// └─ SliverList                      ← 账号卡片 + 四组入口
/// ```
///
/// ## 渐显 / 渐隐（dsh-Go 出处）
///
/// 一个 [ScrollController] 监听出 `offset`，喂给两个 `ValueListenableBuilder`：
///
/// - 居中标题（`_pageBar`）：
///   `t = ((offset - heroHeight * 0.4) / 20).clamp(0, 1)`，外加 `6 * (1 - t)` 的
///   下移，从下方 6dp 处"长上来"；
/// - hero 大标题（`SliverToBoxAdapter` 那层 [Opacity]）：
///   `(1 - offset / (heroHeight * 0.6)).clamp(0, 1)`。
///
/// `heroHeight` 用 [GlobalKey] 在布局后量（[SettingsHomeMetrics.largeTitleBlockHeight]
/// 只是量到之前的初值），与 dsh-Go 的 `_measureHero` 一致。
///
/// ## 到顶 / 到底仍可滑
///
/// [BouncingScrollPhysics] + [AlwaysScrollableScrollPhysics]：到顶继续下拉、
/// 到底继续上滑都有橡皮筋回弹（M3）。
class SettingsHomeScrollView extends StatefulWidget {
  const SettingsHomeScrollView({
    super.key,
    required this.title,
    required this.wordmark,
    required this.children,
    this.onBack,
  });

  /// 大标题 / 居中标题的文案（「设置」）。
  final String title;

  /// 字标（放在大标题下方，原搜索框的位置）。
  final Widget wordmark;

  /// 大标题之下的内容（账号卡片 + 各组）。
  final List<Widget> children;

  final VoidCallback? onBack;

  /// 到顶 / 到底继续拖的物理特性（M3）。公开出来供测试断言。
  static const ScrollPhysics physics = BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  State<SettingsHomeScrollView> createState() => _SettingsHomeScrollViewState();
}

class _SettingsHomeScrollViewState extends State<SettingsHomeScrollView> {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);
  final GlobalKey _heroKey = GlobalKey();

  /// 量到之前用的初值（dsh-Go 的 `_heroHeight = 120` 同理）。
  double _heroHeight = SettingsHomeMetrics.largeTitleBlockHeight;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _offset.value = _scroll.hasClients ? _scroll.offset : 0);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureHero());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    super.dispose();
  }

  void _measureHero() {
    if (!mounted) return;
    final box = _heroKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      final next = box.size.height.clamp(40.0, 400.0);
      if (next != _heroHeight) setState(() => _heroHeight = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double gutter = DswTokens.space16;
    return ScrollEdgeFade(
      child: CustomScrollView(
        controller: _scroll,
        physics: SettingsHomeScrollView.physics,
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: _PinnedBar(
              child: SettingsHomeTopBar(
                title: widget.title,
                offset: _offset,
                heroHeight: _heroHeight,
                onBack: widget.onBack,
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            sliver: SliverToBoxAdapter(
              child: ValueListenableBuilder<double>(
                valueListenable: _offset,
                builder: (context, offset, child) => Opacity(
                  // dsh-Go：大标题随内容盖上来而淡出。
                  opacity: (1 - offset / (_heroHeight * 0.6)).clamp(0.0, 1.0),
                  alwaysIncludeSemantics: true,
                  child: child,
                ),
                child: KeyedSubtree(
                  key: _heroKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 预览站 `.page-title{margin:2px 0 18px 2px}`、
                      // `.brand{...padding:8px 0 22px}` 换算到这里的上下间距。
                      const SizedBox(height: SettingsHomeMetrics.largeTitleTopGap),
                      SettingsLargeTitle(title: widget.title),
                      // `.page-title{margin:0 0 18px}` + `.brand{padding-top:8px}`。
                      const SizedBox(height: SettingsHomeMetrics.largeTitleBottomGap),
                      Padding(
                        padding: const EdgeInsets.only(top: SettingsHomeMetrics.wordmarkTopGap),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            // 字标按原件 187:24 等比、**不拉伸**：预览站给的是
                            // 固定高 26（`.brand-logo{height:26px;width:auto}`），
                            // 内容区窄于推导宽度时才缩到可用宽度。
                            //
                            // 水平居中：`.brand{display:flex;flex-direction:column;
                            // align-items:center}`。
                            final double width = constraints.maxWidth < SettingsHomeMetrics.wordmarkWidth
                                ? constraints.maxWidth
                                : SettingsHomeMetrics.wordmarkWidth;
                            return Center(
                              child: SizedBox(
                                width: width,
                                height: SettingsHomeMetrics.wordmarkHeight,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.center,
                                  child: widget.wordmark,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      // 字标下方**不再有任何文字**（预览站 `.brand` 里只有
                      // logo；用户 2026-11-29 明确要求）。这里只留与账号卡的间距。
                      const SizedBox(height: SettingsHomeMetrics.wordmarkBottomGap),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, DswTokens.space24),
            sliver: SliverList.list(children: widget.children),
          ),
        ],
      ),
    );
  }
}

/// 吸顶顶栏的 delegate（固定 44 高，不随滚动伸缩）。
class _PinnedBar extends SliverPersistentHeaderDelegate {
  const _PinnedBar({required this.child});

  final Widget child;

  @override
  double get minExtent => SettingsHomeMetrics.topBarHeight;

  @override
  double get maxExtent => SettingsHomeMetrics.topBarHeight;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      SizedBox(height: SettingsHomeMetrics.topBarHeight, child: child);

  @override
  bool shouldRebuild(_PinnedBar oldDelegate) => oldDelegate.child != child;
}

/// 首页几何常量（对应设计语言 §4 / 定版图 CSS）。
abstract final class SettingsHomeMetrics {
  /// 顶栏高度（定版图 `.topbar{height:44px}`）。
  static const double topBarHeight = 44;

  /// 页头标题字号（设计语言 §3：页头 17/600）。
  static const double titleFontSize = 17;

  /// 页头标题字距（预览站 `.nav-title{letter-spacing:.2px}` /
  /// 关于页 `.title{letter-spacing:.2px}`）。
  static const double titleLetterSpacing = 0.2;

  /// 页内大标题字号（设计语言 §3：大标题 24/600）。
  static const double largeTitleFontSize = 24;

  /// 大标题行高（§3：24 号字配 32 行高）。
  static const double largeTitleLineHeight = 32;

  /// 大标题字距（预览站 `.page-title{letter-spacing:.3px}`）。
  static const double largeTitleLetterSpacing = 0.3;

  /// 字标显示高度（预览站 `.brand-logo{height:26px}`）。
  ///
  /// 宽度按原件 187:24 的宽高比推导 = 202.67。
  static const double wordmarkHeight = 26;

  /// 字标显示宽度（按 [wordmarkHeight] 与原件宽高比推导）。
  static const double wordmarkWidth = wordmarkHeight * kHarnessWordmarkAspectRatio;

  /// 页内大标题的上间距（`.page-title{margin:2px 0 18px 2px}` 的 2）。
  static const double largeTitleTopGap = 2;

  /// 页内大标题与字标的间距（`.page-title` 的下外边距 18）。
  static const double largeTitleBottomGap = 18;

  /// 字标区块的上内边距（`.brand{padding:8px 0 22px}` 的 8）。
  ///
  /// 与大标题的下外边距 18 叠加，标题到字标共 26。
  static const double wordmarkTopGap = 8;

  /// 字标与下方账号卡片的间距（`.brand{padding:8px 0 22px}` 的 22）。
  static const double wordmarkBottomGap = 22;

  /// 大标题区块高度（上间距 + 行高 + 下间距 + 字标 + 收尾间距）。
  ///
  /// 只作为测量到之前的初值 —— 真值由 `SettingsHomeScrollView` 量出来的
  /// `heroHeight` 覆盖（dsh-Go 的 `_heroHeight` 同一套做法）。
  static const double largeTitleBlockHeight =
      largeTitleTopGap +
      largeTitleLineHeight +
      largeTitleBottomGap +
      wordmarkTopGap +
      wordmarkHeight +
      wordmarkBottomGap;

  /// 普通行最小高度（§4 标准行高 56，F4 真机反馈「卡片太挤」后 **+4 → 60**）。
  static const double rowHeight = 60;

  /// 账号行最小高度（§4 账号行 68，F4 同比 **+4 → 72**）。
  ///
  /// 与 [avatarSize] 44 + 上下内边距 [accountRowPaddingY] 14 × 2 = 72 精确对齐。
  static const double accountRowHeight = 72;

  /// 卡片横向内边距（§4 卡片内边距 16，F4 同比 **+2 → 18**）。
  ///
  /// 行内左右内边距、分隔线起始缩进都从这一个值推导。
  static const double cardPaddingX = 18;

  /// 账号卡的纵向内边距（F4：原 12 → 14，与 [avatarSize] 44 合成 [accountRowHeight] 72）。
  static const double accountRowPaddingY = 14;

  /// 头像直径（`.avatar{width:44px}` / §4 头像 44）。
  static const double avatarSize = 44;

  /// 行内图标边长（`.ic{width:16px;height:16px}` / §6 图标 16×16）。
  static const double rowIconSize = 16;

  /// 图标列宽度（§6：图标列固定 16 宽）。
  static const double iconColumnWidth = 16;

  /// 图标列与文字的间距（§6：与文字间距 12）。
  static const double iconGap = 12;

  /// 卡片圆角（§5：12 圆角）。
  static const double cardRadius = 12;

  /// 卡片描边宽度（§5：1px `#EFF0F3` 描边）。
  static const double cardBorderWidth = 1;

  /// 分隔线厚度（§5：1px 亚像素，缩放至 0.5–0.6 硬件像素 → 这里用 0.5dp）。
  static const double dividerThickness = 0.5;

  /// 分隔线左缩进：卡片横向内边距 [cardPaddingX] + 16 图标列 + 12 间距
  /// （§4「向内缩进 16，且避开图标列」；F4 内边距 16 → 18，故 44 → 46）。
  static const double dividerInset = cardPaddingX + iconColumnWidth + iconGap;

  /// 箭头尺寸（§6：8×14、2px 描边）。
  static const double chevronWidth = 8;
  static const double chevronHeight = 14;
  static const double chevronStroke = 2;

  /// 段间留白：带段标题的段 24（`.section-label{margin:24px 0 8px 4px}`）。
  static const double sectionGapWithTitle = 24;

  /// 「设备与权限」那张卡：段标题自带 24 上边距，卡片本身只补 10
  /// （预览站 `.section-plain{margin-top:10px}` + 段标题 `style="margin-top:0"`）。
  static const double sectionGapPlain = 10;

  /// 无段标题的段 32（`.section-plain.last{margin-top:32px}`）。
  static const double sectionGapWithoutTitle = 32;

  /// 末段「退出主机登录」32（`.section-exit{margin-top:32px}`）。
  static const double sectionGapExit = 32;

  /// 账号卡下方「连接状态」半行最小高度（`.conn{min-height:34px}`）。
  static const double connRowHeight = 34;

  /// 连接状态圆点直径（`.conn-dot{width:6px;height:6px}`）。
  static const double connDotSize = 6;

  /// 连接状态圆点距卡片左边的距离（`.conn-dot{left:32px}`）。
  static const double connDotLeft = 32;

  /// 连接状态文字字号（`.conn-text{font-size:12px}`）。
  static const double connTextSize = 12;

  /// 连接状态文字字距（`.conn-text{letter-spacing:.2px}`）。
  static const double connTextLetterSpacing = 0.2;

  /// 连接状态「已连接」绿（预览站 `--ok:#2EA36B`）。
  static const Color lightConnOk = Color(0xFF2EA36B);

  /// 连接状态「未连接」橙（预览站 `--warn:#E8890C`）。
  static const Color lightConnWarn = Color(0xFFE8890C);

  /// 段标题与卡片间距 8（§4）。
  static const double sectionLabelGap = 8;

  // ── 浅色取值：设计语言 §2（令牌值不一致时以此为准） ─────────────────────

  /// 页面 / 吸顶顶栏 / 顶栏羽化底色 `#F1F2F5`（设计语言「浅底 / 占位」值）。
  ///
  /// 演进：`#FFFFFF` →（F3，0.1.9）`#FBFBFC` →（0.1.10 用户选定）`#F1F2F5`。
  /// F3 的教训是「纯白页面 + 纯白卡片 → 卡片边界消失」，但 `#FBFBFC` 与纯白
  /// 只差 3% 明度，真机上（尤其测试机 这类高亮度屏）几乎看不出分层。
  /// 用户直接指定设计语言里的**「浅底 / 占位」**那一档 `#F1F2F5`（与
  /// [lightPlaceholderFill] 同值）作为页面底色：
  ///
  /// * 与白色卡片（[lightCardFill]）的明度差 ≈ 6%，卡片边界一眼可见；
  /// * 仍是很浅的中性灰，不抢内容；
  /// * 与搜索框 / 占位块同色不会打架 —— 那些都画在**卡片内部**，
  ///   卡片底是纯白，局部仍有对比。
  ///
  /// 深色不变，仍取 [DswTokens.bgPrimary]（跟随令牌）。
  static const Color lightPageBackground = Color(0xFFF1F2F5);

  /// 主文字 `#18191C`（令牌 `textPrimary` 是 `#0F1115`）。
  static const Color lightTextPrimary = Color(0xFF18191C);

  /// 次要文字 `#8A8A90`（令牌 `textSecondary` 是 `#61666B`）。
  static const Color lightTextSecondary = Color(0xFF8A8A90);

  /// 卡片 / 分隔线 `#EFF0F3`（令牌 `borderSettingsCard` 是 16% 黑、
  /// `borderL1` 是 4% 黑）。
  static const Color lightCardStroke = Color(0xFFEFF0F3);
  static const Color lightDivider = Color(0xFFEFF0F3);

  /// 箭头 `#C2C3C8`（令牌 `textCaption` 是 `#ADB2B8`）。
  static const Color lightChevron = Color(0xFFC2C3C8);

  /// 浅底 / 搜索框 `#F1F2F5`（令牌 `bgSelector` 是 `#F5F6F7`）。
  static const Color lightPlaceholderFill = Color(0xFFF1F2F5);

  /// 图标 `#17181B`（令牌 `textMenuIcon` 是 `#353638`）。
  static const Color lightRowIcon = Color(0xFF17181B);

  /// 按压整行底 `#F7F7F9`（§9）。
  static const Color lightPressed = Color(0xFFF7F7F9);

  /// 卡片底色 `#FFFFFF`。
  static const Color lightCardFill = Color(0xFFFFFFFF);

  /// 底部弹层遮罩 `rgba(0,0,0,.28)`。
  static const Color sheetMask = Color(0x47000000);

  /// 底部弹层抓手条 `#E0E1E5`（预览站 `.sheet-grip`）。
  static const Color sheetGrip = Color(0xFFE0E1E5);

  /// 次按钮描边 `#E3E4E8`（§7.5）。
  static const Color sheetButtonBorder = Color(0xFFE3E4E8);

  /// 弹层面板圆角（§7.6：20 仅上边）。
  static const double sheetRadius = 20;

  /// 弹层抓手条（§7.6：36×4，下间距 14）。
  static const double sheetGripWidth = 36;
  static const double sheetGripHeight = 4;
  static const double sheetGripBottomGap = 14;

  /// 按钮高 46 / 圆角 10 / 两按钮间距 12（§4、§7.5）。
  static const double buttonHeight = 46;
  static const double buttonRadius = 10;
  static const double buttonGap = 12;

  /// 「已登录」头像渐变起止（定版图 `linear-gradient(135deg,#5C90F0,#2C6BED)`）。
  static const Color memberAvatarFrom = Color(0xFF5C90F0);
  static const Color memberAvatarTo = Color(0xFF2C6BED);
}

/// 首页调色板：浅色走设计语言原值，深色走 [DswTokens]（跟随主题）。
@immutable
class SettingsHomeColors {
  const SettingsHomeColors({
    required this.background,
    required this.cardFill,
    required this.cardStroke,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.rowIcon,
    required this.chevron,
    required this.placeholderFill,
    required this.pressed,
    required this.sheetPanel,
    required this.sheetButtonBorder,
    required this.sheetGrip,
  });

  /// 按当前亮度取一套。
  factory SettingsHomeColors.of(BuildContext context) {
    final DswTokens t = context.dsw;
    if (Theme.of(context).brightness == Brightness.dark) {
      return SettingsHomeColors(
        background: t.bgPrimary,
        cardFill: t.bgSettingsCard,
        cardStroke: t.borderSettingsCard,
        divider: t.borderL1,
        textPrimary: t.textPrimary,
        textSecondary: t.textSecondary,
        rowIcon: t.textMenuIcon,
        chevron: t.textCaption,
        placeholderFill: t.bgSelector,
        pressed: t.bgCardHover,
        sheetPanel: t.bgSettingsCard,
        sheetButtonBorder: t.borderL2,
        sheetGrip: t.borderL3,
      );
    }
    return const SettingsHomeColors(
      background: SettingsHomeMetrics.lightPageBackground,
      cardFill: SettingsHomeMetrics.lightCardFill,
      cardStroke: SettingsHomeMetrics.lightCardStroke,
      divider: SettingsHomeMetrics.lightDivider,
      textPrimary: SettingsHomeMetrics.lightTextPrimary,
      textSecondary: SettingsHomeMetrics.lightTextSecondary,
      rowIcon: SettingsHomeMetrics.lightRowIcon,
      chevron: SettingsHomeMetrics.lightChevron,
      placeholderFill: SettingsHomeMetrics.lightPlaceholderFill,
      pressed: SettingsHomeMetrics.lightPressed,
      sheetPanel: SettingsHomeMetrics.lightCardFill,
      sheetButtonBorder: SettingsHomeMetrics.sheetButtonBorder,
      sheetGrip: SettingsHomeMetrics.sheetGrip,
    );
  }

  /// 页面 / 吸顶顶栏 / 顶栏羽化底色：浅色 [SettingsHomeMetrics.lightPageBackground]
  /// （`#F1F2F5`），深色令牌 `bgPrimary`。三处都走这一个常量，改一处全跟。
  final Color background;
  final Color cardFill;
  final Color cardStroke;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color rowIcon;
  final Color chevron;
  final Color placeholderFill;
  final Color pressed;
  final Color sheetPanel;
  final Color sheetButtonBorder;
  final Color sheetGrip;
}

/// 页面底色：浅色取设计语言「浅底 / 占位」的 `#F1F2F5`，深色跟随 [DswTokens.bgPrimary]。
///
/// F3：**只有页面 / 顶栏 / 顶栏羽化**用这个；卡片始终是纯白
/// （[SettingsHomeColors.cardFill]），两者浅色下必须不同（否则卡片边界消失）。
Color pageBackground(BuildContext context) => Theme.of(context).brightness == Brightness.dark
    ? context.dsw.bgPrimary
    : SettingsHomeMetrics.lightPageBackground;

/// 顶栏（吸顶）：左返回 44×44 + 居中「设置」（17/600）。
///
/// 居中标题的透明度跟随滚动位置：页面顶部时 0（只有下方的大标题），
/// 大标题被内容盖住后渐显到 1。插值照抄 dsh-Go
/// `session_detail_page.dart` 的 `_pageBar`：
///
/// ```dart
/// final t = ((offset - _heroHeight * 0.4) / 20).clamp(0.0, 1.0);
/// Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 6 * (1 - t)), ...))
/// ```
///
/// 顶栏底色（[SettingsHomeColors.bgPrimary] 对应令牌）也按同一个 `t` 渐显，
/// 并在底边带一条 12 高的渐变羽化，内容从下面滚过去时没有硬边。
class SettingsHomeTopBar extends StatelessWidget {
  const SettingsHomeTopBar({
    super.key,
    required this.title,
    required this.offset,
    required this.heroHeight,
    this.onBack,
  });

  final String title;

  /// 当前滚动偏移（0 = 顶部）。
  final ValueListenable<double> offset;

  /// 大标题区块的高度（用来定渐显起点，dsh-Go `_heroHeight`）。
  final double heroHeight;

  final VoidCallback? onBack;

  /// 居中标题的透明度 `t`：大标题过 40% 开始，再走 20dp 到全显。
  static double titleOpacity(double offset, double heroHeight) =>
      ((offset - heroHeight * 0.4) / 20).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SizedBox(
      height: SettingsHomeMetrics.topBarHeight,
      child: ValueListenableBuilder<double>(
        valueListenable: offset,
        builder: (context, value, child) {
          final t = titleOpacity(value, heroHeight);
          return Stack(
            fit: StackFit.expand,
            children: [
              // 底色随标题一起渐显，底边羽化（照抄 dsh-Go 顶栏的 band 做法）。
              IgnorePointer(
                child: Opacity(
                  opacity: t,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          colors.background,
                          colors.background,
                          colors.background.withValues(alpha: 0),
                        ],
                        stops: const [0, 0.7, 1],
                      ),
                    ),
                  ),
                ),
              ),
              child!,
            ],
          );
        },
        child: Row(
          children: [
            SizedBox(
              width: SettingsHomeMetrics.topBarHeight,
              height: SettingsHomeMetrics.topBarHeight,
              child: InkWell(
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                onTap: onBack ?? () => Navigator.of(context).maybePop(),
                child: Semantics(
                  button: true,
                  label: '返回',
                  child: Center(
                    child: DswIcon(DswIcons.chevronLeft, size: 18, color: colors.textPrimary),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: offset,
                builder: (context, value, child) {
                  final t = titleOpacity(value, heroHeight);
                  return Opacity(
                    opacity: t,
                    alwaysIncludeSemantics: true,
                    child: Transform.translate(
                      offset: Offset(0, 6 * (1 - t)),
                      child: child,
                    ),
                  );
                },
                child: SettingsSmallTitle(title: title),
              ),
            ),
            // 与左返回按钮等宽的占位，保证标题真的居中。
            const SizedBox(width: SettingsHomeMetrics.topBarHeight),
          ],
        ),
      ),
    );
  }
}

/// 居中页头标题（17/600，设计语言 §3「页头标题」）。
///
/// 单独一个 widget 是为了让测试能定位它、读它外面那层 [Opacity]。
class SettingsSmallTitle extends StatelessWidget {
  const SettingsSmallTitle({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Text(
      title,
      key: kSettingsSmallTitleKey,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: SettingsHomeMetrics.titleFontSize,
        fontWeight: DswTokens.weightSemiBold,
        letterSpacing: SettingsHomeMetrics.titleLetterSpacing,
        color: colors.textPrimary,
        height: 1.2,
      ),
    );
  }
}

/// 页内大标题（24/600 左对齐，设计语言 §3「大标题」）。
///
/// 放在滚动内容最上面，上滑时被内容盖住、同时淡出；下拉回来淡入。
class SettingsLargeTitle extends StatelessWidget {
  const SettingsLargeTitle({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Text(
      title,
      key: kSettingsLargeTitleKey,
      textAlign: TextAlign.left,
      maxLines: 1,
      style: TextStyle(
        fontSize: SettingsHomeMetrics.largeTitleFontSize,
        fontWeight: DswTokens.weightSemiBold,
        // 预览站 `.page-title{letter-spacing:.3px}`。
        letterSpacing: SettingsHomeMetrics.largeTitleLetterSpacing,
        color: colors.textPrimary,
        height: SettingsHomeMetrics.largeTitleLineHeight / SettingsHomeMetrics.largeTitleFontSize,
        leadingDistribution: TextLeadingDistribution.even,
      ),
    );
  }
}

/// 白色圆角卡片：一组设置行（`.group`：圆角 12、1px 描边、无投影）。
///
/// ## F6（0.1.9 真机反馈）：卡片内**默认不画行间分隔线**
///
/// 用户看了真机后要求「取消卡片内部分隔线，账号卡保留」：普通入口卡里每行之间
/// 那条线在视觉上把一张卡切碎了，靠行距 + 图标列本身就够分层。
/// 只有账号卡那一处「账号行 ↔ 连接状态行」的线保留（预览站 `.conn::before`
/// 本来就有），由调用方显式传 [showDividers] = true。
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({
    super.key,
    required this.children,
    this.margin,
    this.dividerInset = SettingsHomeMetrics.dividerInset,
    this.dividerRightInset = 0,
    this.showDividers = false,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;

  /// 行间分隔线的左缩进。默认是「跳过图标列」的 44；账号卡那种没有图标的
  /// 半行（连接状态）用 16（预览站 `.conn::before{left:16px;right:16px}`）。
  final double dividerInset;

  /// 行间分隔线的右缩进（默认 0 = 顶到卡片右边缘）。
  final double dividerRightInset;

  /// 是否画行间分隔线（F6：默认 `false`；只有账号卡显式传 `true`）。
  final bool showDividers;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.cardFill,
        borderRadius: BorderRadius.circular(SettingsHomeMetrics.cardRadius),
        border: Border.all(
          color: colors.cardStroke,
          width: SettingsHomeMetrics.cardBorderWidth,
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (showDividers && i > 0)
              SettingsHomeDivider(
                color: colors.divider,
                inset: dividerInset,
                rightInset: dividerRightInset,
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// 行间分隔线：内缩 16（再跳过图标列）、右顶到边、0.5dp 亚像素。
class SettingsHomeDivider extends StatelessWidget {
  const SettingsHomeDivider({
    super.key,
    required this.color,
    this.inset = SettingsHomeMetrics.dividerInset,
    this.rightInset = 0,
  });

  final Color color;

  /// 左侧内缩。
  final double inset;

  /// 右侧内缩（默认 0 = 顶到卡片右边）。
  ///
  /// 预览站里两种口径都有：普通行间分隔线只内缩左侧（`right:0`），而账号卡
  /// 下方那条 `.conn::before{left:16px;right:16px}` 两侧都内缩。
  final double rightInset;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: EdgeInsets.only(left: inset, right: rightInset),
        child: Container(
          height: SettingsHomeMetrics.dividerThickness,
          color: color,
        ),
      ),
    );
  }
}

/// 分组标题（`.section-label`：13/400 次级色，左缩进 4，与卡片间距 8）。
class SettingsSectionLabel extends StatelessWidget {
  const SettingsSectionLabel({super.key, required this.title, this.topPadding = SettingsHomeMetrics.sectionGapWithTitle});

  final String title;

  /// 上方留白；定版图第一组用 0（`style="margin-top:0"`）。
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Padding(
      padding: EdgeInsets.only(
        top: topPadding,
        bottom: SettingsHomeMetrics.sectionLabelGap,
        left: DswTokens.space4,
      ),
      child: Text(
        title,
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

/// 可点行的按压反馈：整行底 `#F7F7F9`，**不做缩放、不出水波纹**。
///
/// 用 [InkWell] 的 `overlayColor` 而不是 child 状态：卡片是带底色的
/// `Container`，ink 只有在「和卡片同层」的透明 [Material] 上才看得见，
/// 所以这里自己垫一层 `Material(color: Colors.transparent)`。
class SettingsPressable extends StatelessWidget {
  const SettingsPressable({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
  });

  final VoidCallback? onTap;
  final Widget child;

  /// 长按（远程主机行的「编辑 / 设为默认 / 删除」菜单仍走它）。
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        overlayColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed) ? colors.pressed : Colors.transparent,
        ),
        child: child,
      ),
    );
  }
}

/// 「图标 16 + 标题 16/400 + 箭头 8×14」的二级入口行。
///
/// [icon] 是定版图里那 10 个 [SettingsIconData] 之一；[showChevron] 为 false
/// 时右边留空（「退出主机登录」行就是没有箭头的）。
class SettingsHomeRow extends StatelessWidget {
  const SettingsHomeRow({
    super.key,
    required this.label,
    required this.icon,
    this.onTap,
    this.showChevron = true,
  });

  final String label;
  final SettingsIconData icon;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    // 插件图标原件是 24×28.8（纵向拉伸 1.2 倍），定版图给 15×18；
    // 其余是 16×16。纵向拉伸是原件属性，不能在这里再补偿。
    final bool tall = icon.viewBox.height > icon.viewBox.width;
    final double iconSize = tall ? 15 : SettingsHomeMetrics.rowIconSize;
    return SettingsPressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: SettingsHomeMetrics.cardPaddingX),
          child: Row(
            children: [
              // 图标列固定 16 宽保证文字起始线一致，但图标本身**不被拉伸**：
              // 用 Align 让 16 的列宽变成松约束，插件图标才能保持 15×18。
              SizedBox(
                width: SettingsHomeMetrics.iconColumnWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SettingsIcon(icon, size: iconSize, color: colors.rowIcon),
                ),
              ),
              const SizedBox(width: SettingsHomeMetrics.iconGap),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeM,
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textPrimary,
                    height: 1,
                  ),
                ),
              ),
              if (showChevron) SettingsHomeChevron(color: colors.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// 右侧箭头：8×14、2px 描边（§6）。
///
/// 不用 [DswIcon]：`DswIcon` 是正方形画布（16×16）等比缩放，画不出 8×14。
/// 这里按预览站的 `viewBox="0 0 8 14"`（`M1 1l6 6-6 6`）直接描边。
class SettingsHomeChevron extends StatelessWidget {
  const SettingsHomeChevron({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: SettingsHomeMetrics.chevronWidth,
      height: SettingsHomeMetrics.chevronHeight,
      child: CustomPaint(painter: _SettingsChevronPainter(color: color)),
    );
  }
}

class _SettingsChevronPainter extends CustomPainter {
  const _SettingsChevronPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = SettingsHomeMetrics.chevronStroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path path = Path()
      ..moveTo(w * 0.125, h * 0.0714) // (1,1) / 8×14
      ..lineTo(w * 0.875, h * 0.5) // (7,7)
      ..lineTo(w * 0.125, h * 0.9286); // (1,13)
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SettingsChevronPainter oldDelegate) => oldDelegate.color != color;
}

/// 账号卡下方那半行「远程连接 · 已连接 · 主机名」/「远程连接 · 未连接 · 请连接主机」。
///
/// 预览站 CSS（`app_17k03pk2k5p`）：
///
/// ```css
/// .conn{position:relative;min-height:34px;display:flex;align-items:center;justify-content:center;}
/// .conn::before{content:"";position:absolute;top:0;left:16px;right:16px;height:1px;
///   background:var(--line);transform:scaleY(.6);transform-origin:top;}
/// .conn-dot{position:absolute;left:32px;top:50%;transform:translateY(-50%);
///   width:6px;height:6px;border-radius:50%;}
/// .conn-dot.ok{background:var(--ok);} .conn-dot.warn{background:var(--warn);}
/// .conn-text{font-size:12px;color:var(--sub);letter-spacing:.2px;line-height:1;}
/// ```
///
/// 结构照抄：顶部一条与卡片同宽的亚像素分隔线（左右各内缩 16，跟账号行
/// 内容对齐）、**居中的** 12 号灰字、以及靠左 32 处的 6 号状态圆点。
///
/// 圆点颜色只有「绿 = 已连接」「橙 = 未连接」两种（设计语言 §2 只允许
/// 「余额偏低时的警示橙」这一种彩色，这里是第二处允许的彩色）。
class SettingsConnectionStatusRow extends StatelessWidget {
  const SettingsConnectionStatusRow({
    super.key,
    required this.connected,
    required this.hostName,
    this.dividerColor,
    this.showTopDivider = true,
  });

  /// 是否已连接（读 `connectionStateProvider` 的 `Connected` 分支）。
  final bool connected;

  /// 已连接时显示的主机名（来自 `activeHostProvider`）。
  final String? hostName;

  /// 分隔线颜色；为空时取 [SettingsHomeColors.divider]。
  final Color? dividerColor;

  /// 是否自己画顶部那条分隔线。
  ///
  /// 放进 [SettingsGroupCard] 时传 `false`，让卡片用
  /// `dividerInset: SettingsHomeMetrics.cardPaddingX` 画，避免同一条线画两遍。
  final bool showTopDivider;

  /// 已连接时的文案：`远程连接 · 已连接 · <主机名>`。
  static String connectedText(String hostName) => '远程连接 · 已连接 · $hostName';

  /// 未连接时的文案（预览站原文）。
  static const String disconnectedText = '远程连接 · 未连接 · 请连接主机';

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final String text = connected && hostName != null && hostName!.isNotEmpty
        ? connectedText(hostName!)
        : disconnectedText;
    final Color dotColor = connected
        ? _connColor(context, SettingsHomeMetrics.lightConnOk, (t) => t.success)
        : _connColor(context, SettingsHomeMetrics.lightConnWarn, (t) => t.warning);
    return SizedBox(
      height: SettingsHomeMetrics.connRowHeight,
      child: Stack(
        children: [
          // 顶部分隔线：与账号行内容对齐（左右内缩 16）、0.5dp 亚像素。
          if (showTopDivider)
            Positioned(
              left: SettingsHomeMetrics.cardPaddingX,
              right: SettingsHomeMetrics.cardPaddingX,
              top: 0,
              child: Container(
                height: SettingsHomeMetrics.dividerThickness,
                color: dividerColor ?? colors.divider,
              ),
            ),
          Center(
            child: Padding(
              // 给左侧圆点留位置，避免文字压到圆点上。
              padding: const EdgeInsets.symmetric(horizontal: SettingsHomeMetrics.connDotLeft),
              child: Text(
                text,
                key: kSettingsConnTextKey,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: SettingsHomeMetrics.connTextSize,
                  fontWeight: DswTokens.weightRegular,
                  color: colors.textSecondary,
                  letterSpacing: SettingsHomeMetrics.connTextLetterSpacing,
                  height: 1,
                ),
              ),
            ),
          ),
          // 状态圆点：靠左 32、垂直居中（`.conn-dot{left:32px;top:50%}`）。
          Positioned(
            left: SettingsHomeMetrics.connDotLeft,
            top: (SettingsHomeMetrics.connRowHeight - SettingsHomeMetrics.connDotSize) / 2,
            child: Container(
              width: SettingsHomeMetrics.connDotSize,
              height: SettingsHomeMetrics.connDotSize,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
          ),
        ],
      ),
    );
  }

  /// 浅色取预览站原值 `--ok` / `--warn`，深色跟令牌（跟随主题）。
  static Color _connColor(BuildContext context, Color light, Color Function(DswTokens) dark) {
    return Theme.of(context).brightness == Brightness.dark ? dark(context.dsw) : light;
  }
}

/// 账号卡下方连接状态文字的 key（测试读文案用）。
const Key kSettingsConnTextKey = ValueKey('settings-conn-text');

/// 连接状态行的数据入口：读 `connectionStateProvider`（只读，不写）
/// 与 `activeHostProvider` 的主机名。
///
/// - `Connected` → 绿点 + `远程连接 · 已连接 · <主机名>`；
/// - 其余（`NoHost` / `Connecting` / `ConnectionFailed`）→ 橙点 +
///   `远程连接 · 未连接 · 请连接主机`。
///
/// 主机名优先取 `Connected.host.name`，拿不到时回退 `activeHostProvider` 的
/// 名字（`Connecting` / `Failed` 时也有主机名，但那时状态是「未连接」，所以
/// 仍走未连接文案 —— 预览站两态只有这两句）。
class SettingsConnectionSection extends ConsumerWidget {
  const SettingsConnectionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(connectionStateProvider);
    final connected = state is Connected;
    final hostName = switch (state) {
      Connected(:final host) => host.name,
      Connecting(:final host) => host.name,
      ConnectionFailed(:final host) => host.name,
      NoHost() => ref.watch(activeHostProvider)?.name,
    };
    // 卡片已经用 `dividerInset: 16` 画了那条线，这里不再自己画。
    return SettingsConnectionStatusRow(
      connected: connected,
      hostName: hostName,
      showTopDivider: false,
    );
  }
}

/// 账号卡片：**首页唯一随登录态变化的区块**。
///
/// - 已登录：`avatarUrl` 圆头像（`Image.network` + 失败回退首字母）；主行
///   [AccountProfile.displayName] 17/600。
/// - 未登录：灰底圆 + `account.svg` 用户轮廓；主行「登录 Deepseek 账号」
///   **16/600 主文字黑**（行动号召不能灰），副行「或填写 API Key」12 灰。
///
/// ## 副行：余额优先、账号回退（用户 2026-11-29 补充决策）
///
/// 副行文案来自 [AccountSubtitle] 的双槽（见 `account_subtitle.dart`）：
/// `subtitle.balanceText` **优先**（真实余额接口填充，这里不编造金额），
/// 拿不到时回退 `subtitle.accountText`（掩码账号），两者都空才显示「已登录」。
class SettingsAccountCard extends StatelessWidget {
  const SettingsAccountCard({
    super.key,
    required this.profile,
    this.subtitle = AccountSubtitle.empty,
    this.onTap,
  });

  final AccountProfile? profile;

  /// 副行双槽（余额优先 / 账号回退）。
  final AccountSubtitle subtitle;

  final VoidCallback? onTap;

  bool get _loggedIn => profile?.loggedIn ?? false;

  /// 头像回退首字母：取展示名第一个字符，缺失时用定版图的 `W`。
  String get _initial {
    final name = profile?.displayName?.trim();
    if (name == null || name.isEmpty) return 'W';
    return name.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final bool loggedIn = _loggedIn;
    return SettingsPressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.accountRowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SettingsHomeMetrics.cardPaddingX,
            vertical: SettingsHomeMetrics.accountRowPaddingY,
          ),
          child: Row(
            children: [
              _avatar(context, colors, loggedIn),
              const SizedBox(width: SettingsHomeMetrics.iconGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      loggedIn
                          ? (profile?.displayName?.trim().isNotEmpty == true
                              ? profile!.displayName!.trim()
                              : '已登录')
                          : '登录 Deepseek 账号',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: loggedIn ? SettingsHomeMetrics.titleFontSize : DswTokens.fontSizeM,
                        fontWeight: DswTokens.weightSemiBold,
                        color: colors.textPrimary,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: DswTokens.space4),
                    Text(
                      loggedIn ? (subtitle.preferred ?? '已登录') : '或填写 API Key',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: DswTokens.fontSizeXxs,
                        fontWeight: DswTokens.weightRegular,
                        color: colors.textSecondary,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              SettingsHomeChevron(color: colors.chevron),
            ],
          ),
        ),
      ),
    );
  }

  Widget _avatar(BuildContext context, SettingsHomeColors colors, bool loggedIn) {
    if (!loggedIn) {
      return Container(
        width: SettingsHomeMetrics.avatarSize,
        height: SettingsHomeMetrics.avatarSize,
        decoration: BoxDecoration(color: colors.placeholderFill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: SettingsIcon(SettingsIcons.account, size: 24, color: colors.textSecondary),
      );
    }
    final url = profile?.avatarUrl;
    final fallback = _letterAvatar(context);
    return ClipOval(
      child: SizedBox(
        width: SettingsHomeMetrics.avatarSize,
        height: SettingsHomeMetrics.avatarSize,
        // 头像加载失败（或没有 URL）只保留占位，**不回落成未登录态**。
        child: url == null
            ? fallback
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback,
                loadingBuilder: (context, child, progress) => progress == null ? child : fallback,
              ),
      ),
    );
  }

  /// 首字母圆头像（已登录但没头像 / 头像加载失败时的回退）。
  Widget _letterAvatar(BuildContext context) => Container(
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [SettingsHomeMetrics.memberAvatarFrom, SettingsHomeMetrics.memberAvatarTo],
      ),
    ),
    alignment: Alignment.center,
    child: Text(
      _initial,
      style: TextStyle(
        fontSize: SettingsHomeMetrics.titleFontSize,
        fontWeight: DswTokens.weightSemiBold,
        color: context.dsw.textOnColor,
        height: 1,
      ),
    ),
  );
}

/// 账号卡片的数据入口：读 `accountProvider`（`AccountProfile?`，未连接 / 未登录
/// / 旧 Host 都是 `null` 或 `loggedIn == false`）。
///
/// 加载中按「未登录」渲染（与最终态同构，不会先闪一版别的布局）；出错同样
/// 退回未登录——首页不该因为账号接口挂掉而白屏。
class SettingsAccountSection extends ConsumerWidget {
  const SettingsAccountSection({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(accountProvider).value;
    // 副行双槽：余额优先、账号回退。余额接口接好后这里自动生效，无需改卡片。
    final subtitle = ref.watch(accountSubtitleProvider);
    return SettingsAccountCard(profile: profile, subtitle: subtitle, onTap: onTap);
  }
}
