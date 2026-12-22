/// 侧边栏通用行：导航行 / 会话行 / 设置行共用同一套几何与交互底色。
///
/// 官方三处行样式的共同点（`SidebarRoot.module.css` `.panelRow`、
/// `Rows.module.css` `.sessionRow`）：
/// * `min-height: 32px`（会话行固定 `height: 32px`）
/// * `border-radius: --dsw-radius-md`
/// * `border-inline: 3px solid transparent`，即底色左右各内缩 3
/// * 悬停底色 `--dsw-alias-interactive-bg-hover`（= [DswTokens.hover]）
///
/// 本组件把「左右 3px 内缩 + 圆角 + 底色」收在一处，子组件只负责内容。
///
/// ## U6（用户 2026-11-29 决策）：**没有选中态**
///
/// 官方 `.panelEntryActive` / `[aria-selected]` 的选中底色整块删掉 —— 用户反馈
/// 「点了自动化任务再回来侧栏还高亮」（侧栏是浮层，不存在「当前页」概念）。
/// 只剩 `_hovered`（鼠标/触摸悬停反馈），通知态圆点是另一个东西，保留。
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';

/// 一行侧边栏条目。
class SidebarRow extends StatefulWidget {
  const SidebarRow({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.height = kSidebarRowHeight,
    this.minHeight = false,
    this.paddingStart = kSidebarRowPadding - kSidebarPaintInset,
    this.paddingEnd = kSidebarRowPadding - kSidebarPaintInset,
    this.semanticLabel,
  });

  /// 行内容（已按 [Row] / [Flex] 排好）。
  final Widget child;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 行高；[minHeight] 为 true 时作为下限。
  final double height;
  final bool minHeight;

  /// 左右内边距（默认 = 12 - 3，与官方 `calc(row-padding - paint-inset)` 一致）。
  final double paddingStart;
  final double paddingEnd;

  final String? semanticLabel;

  @override
  State<SidebarRow> createState() => _SidebarRowState();
}

class _SidebarRowState extends State<SidebarRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    // U6：只有悬停态，没有选中态。
    final painted = _hovered;

    final row = AnimatedContainer(
      duration: DswTokens.durationFast,
      curve: DswTokens.easing,
      height: widget.minHeight ? null : widget.height,
      constraints: widget.minHeight ? BoxConstraints(minHeight: widget.height) : null,
      padding: EdgeInsetsDirectional.only(
        start: widget.paddingStart,
        end: widget.paddingEnd,
      ),
      decoration: BoxDecoration(
        // 官方 border-inline: 3px solid transparent + background-clip: padding-box：
        // 即底色左右各内缩 3，等价于在背景上再缩进 paint inset。
        borderRadius: BorderRadius.circular(DswTokens.radiusMd),
        color: painted ? t.hover : Colors.transparent,
      ),
      child: widget.child,
    );

    final inset = Padding(
      padding: const EdgeInsets.symmetric(horizontal: kSidebarPaintInset),
      child: row,
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: Semantics(
        label: widget.semanticLabel,
        button: widget.onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: inset,
        ),
      ),
    );
  }
}

/// 行内图标槽：18×22.5（官方 `.slot { width:16px; height:20px }` × [kSidebarScale]）。
class SidebarRowGlyph extends StatelessWidget {
  const SidebarRowGlyph({super.key, required this.child, this.width});

  final Widget child;

  /// 槽宽；会话行 16、导航行按图标本身宽度。
  final double? width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width ?? kSidebarIconSize,
    height: kSidebarGlyphHeight,
    child: Center(child: child),
  );
}

/// 侧边栏行标题的字重（F2，0.1.9 真机反馈；0.1.10 再调）。
///
/// 用户连着两轮说「侧边栏字体还是粗」：w400 → w300（light）→ **w350**。
/// 只作用于工具区与会话行的**行标题**（[SidebarRowTitle] 的两个调用点）；
/// 品牌名仍是 600、账号栏 / 设置入口 / 底部入口这轮都不动。
///
/// 为什么从 w300 收到 w350：真机（测试机）深色下 w300 发虚 ——
/// 笔画边缘偏灰、小字号（16）下辨识度下降；350 仍属常规骨架，不会细到断笔，
/// 但比 300 实一点。
///
/// 写法说明：Flutter 的 `FontWeight` 只有 `w100`…`w900` 九个**命名**常量，
/// 没有 `w350`；设计规格里的 350 是可变字重轴上的一个取值，SDK 的官方用法是
/// `const FontWeight(350)`（`FontWeight` 的常量构造器，见 `dart:ui` 的
/// `text.dart`：「Some modern fonts allow the weight to be adjusted in
/// arbitrary increments … will set the value of the `wght` axis」）。
/// 所以这里写 `FontWeight(350)`，与规格里的 w350 完全等价。
const FontWeight kSidebarRowTitleWeight = FontWeight(350);

/// 行标题文字（16px / 28 行高，主文字色；P3 由 14/22 上一档）。
class SidebarRowTitle extends StatelessWidget {
  const SidebarRowTitle(this.text, {super.key, this.color, this.weight});

  final String text;
  final Color? color;
  final FontWeight? weight;

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color ?? t.textPrimary,
        fontSize: kSidebarTitleFontSize,
        fontWeight: weight ?? DswTokens.weightRegular,
        height: kSidebarTitleLineHeight / kSidebarTitleFontSize,
      ),
    );
  }
}
