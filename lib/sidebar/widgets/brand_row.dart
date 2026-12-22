/// 品牌行：官方字标 [HarnessWordmark] + 右侧「收起面板」。
///
/// ## M2（2026-11-30）：品牌区收成**一枚官方字标**
///
/// 之前这里是把三个独立元素拼起来的：鱼形 logo + 文字 `Deepseek` + 黑底白字
/// `HARNESS` 药丸。用户要求侧边栏与设置页首页用**同一个官方字标**（
/// `assets/branding/harness_wordmark.svg`，187×24，墨层/反白层双色跟随主题），
/// 于是整块换成单个 [HarnessWordmark]：
///
/// ```
/// Row
/// ├─ Expanded → FittedBox(scaleDown) → HarnessWordmark(width = 187:24 等比)
/// ├─ SizedBox(gap 8 × kSidebarScale)
/// └─ BrandToggleButton（28×28，IconPanelLeftOutlineRegular）
/// ```
///
/// **不加 R**（用户明确决策）：字标就是原件本身，右侧 HARNNESS 胶囊的反白字是
/// 原件里自带的 path，不额外补字母。
///
/// 尺寸：高度固定 [kBrandMarkHeight]（24 × [kSidebarScale] = 27），宽度按原件
/// 187:24 等比推出 [kBrandWordmarkWidth]（≈210.4）；可用宽度不足时由
/// `FittedBox(fit: scaleDown)` 等比缩小兜底（与设置页首页同一套做法），
/// **不拉伸**、不横向压扁。品牌行高度仍是 [kSidebarBrandRowHeight]。
///
/// 深浅色由 [HarnessWordmark] 内置处理（浅色墨黑 / 深色 textPrimary），这里
/// **不传颜色**。
///
/// 右侧「收起面板」按钮保持原样（点击 = 关闭抽屉）。
library;

import 'package:material_ui/material_ui.dart';

import '../../shell/harness_wordmark.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';

/// 品牌行。
class BrandRow extends StatelessWidget {
  const BrandRow({
    super.key,
    this.logo,
    this.onToggle,
    this.toggleTooltip = '收起面板',
  });

  /// **已废弃（M2）**：品牌行固定使用官方字标 [HarnessWordmark]，不再接受外部
  /// logo 注入。
  ///
  /// 参数保留纯粹是为了不断掉 `DshSidebar` 的透传（`lib/sidebar/dsh_sidebar.dart`
  /// 仍在把 `logo` 往下传，壳层 `app_shell.dart` 也仍在注入 `FishLogo`）；那两
  /// 个文件不在本轮改动范围内，等它们清掉注入后这里一并删除。传了也不参与渲染。
  final Widget? logo;

  /// 右侧「收起面板」按钮：点击 = 关闭抽屉。
  final VoidCallback? onToggle;

  final String toggleTooltip;

  /// 品牌字标的 key（测试断言用）。
  static const ValueKey<String> wordmarkKey = ValueKey<String>('brandWordmark');

  /// 右侧「收起面板」按钮的 key（测试断言用）。
  static const ValueKey<String> toggleKey = ValueKey<String>('brandToggle');

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    // 品牌组与收起按钮之间的间距（官方 `.logoRow { gap: 8px }`）。
    final double toggleGap = DswTokens.space8 * kSidebarScale;
    return SizedBox(
      height: kSidebarBrandRowHeight,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: kSidebarInlinePadding,
          top: DswTokens.space8,
          bottom: DswTokens.space8,
        ),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                key: wordmarkKey,
                height: kBrandMarkHeight,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  // 可用宽度窄于原件等比宽度时**等比缩小**，绝不拉伸 / 压扁。
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: HarnessWordmark(width: kBrandWordmarkWidth),
                  ),
                ),
              ),
            ),
            // 官方 `.logoRow { gap: 8px }`：品牌组与收起按钮之间。
            SizedBox(width: toggleGap),
            BrandToggleButton(
              key: toggleKey,
              onTap: onToggle,
              tooltip: toggleTooltip,
              color: t.textPrimary,
              hoverColor: t.hover,
            ),
          ],
        ),
      ),
    );
  }
}

/// 品牌行右侧的「收起面板」按钮（28×28，官方 `IconPanelLeftOutlineRegular`）。
class BrandToggleButton extends StatefulWidget {
  const BrandToggleButton({
    super.key,
    this.onTap,
    this.tooltip = '收起面板',
    required this.color,
    required this.hoverColor,
    this.size = kBrandToggleButtonSize,
  });

  final VoidCallback? onTap;
  final String tooltip;
  final Color color;
  final Color hoverColor;
  final double size;

  @override
  State<BrandToggleButton> createState() => _BrandToggleButtonState();
}

class _BrandToggleButtonState extends State<BrandToggleButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: DswTokens.durationFast,
            curve: DswTokens.easing,
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: _hovered && enabled ? widget.hoverColor : Colors.transparent,
              borderRadius: BorderRadius.circular(DswTokens.radiusSm),
            ),
            child: Center(
              child: DswIcon(
                DswIcons.panelLeftOutlineRegular,
                size: kBrandToggleIconSize,
                color: enabled ? widget.color : widget.color.withValues(alpha: 0.4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
