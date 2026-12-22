/// 「新会话」按钮：品牌行正下方的**官方描边卡片**。
///
/// 官方结构（`SidebarRoot.tsx:383-404` + `.newSession`）：
/// ```
/// div.newSessionRow                       ← margin: 0 calc(paint-inset + 1px)
/// └─ button.newSession                    ← height 38 / radius-md / 0.5px border-l3
///    └─ span.newSessionContent            ← flex; gap 6; centered
///       ├─ IconNewChatOutlineMedium(14)
///       └─ span.newSessionLabel「新会话」
/// ```
/// 底色 `--dsw-alias-button-elevated-fill`，悬停 `--dsw-alias-button-floating-hover`，
/// 描边 `--dsw-alias-border-l3`，字 14/500。
///
/// **本轮用户决策 #2**：品牌行正下方，官方描边卡片样式（白底 + 0.5px 描边 +
/// radiusMd、高 38、内容居中「圆圈加号 + 『新会话』」），图标
/// [DswIcons.newChatOutlineMedium]。上轮做好但未挂载，本轮修好样式后挂回
/// `DshSidebar`。
///
/// 行为：调用方传入 [onPressed]（返回 Future）；本组件只负责 loading 期间禁用，
/// 不直接依赖 Riverpod，方便单测。
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';

/// 新建会话按钮。
class NewSessionButton extends StatefulWidget {
  const NewSessionButton({
    super.key,
    required this.onPressed,
    this.label = '新会话',
    this.enabled = true,
  });

  /// 点击回调（异步；未完成前按钮显示加载态并禁用）。
  final Future<void> Function()? onPressed;

  final String label;
  final bool enabled;

  /// 卡片容器 key（测试断言描边 / 高度 / 圆角用）。
  static const ValueKey<String> cardKey = ValueKey<String>('newSessionCard');

  /// 图标 key（测试断言用的是 `newChatOutlineMedium`）。
  static const ValueKey<String> iconKey = ValueKey<String>('newSessionIcon');

  @override
  State<NewSessionButton> createState() => _NewSessionButtonState();
}

class _NewSessionButtonState extends State<NewSessionButton> {
  bool _busy = false;
  bool _hovered = false;

  bool get _active => widget.enabled && !_busy && widget.onPressed != null;

  Future<void> _handleTap() async {
    final handler = widget.onPressed;
    if (handler == null || _busy) return;
    setState(() => _busy = true);
    try {
      await handler();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    // 官方 `.newSession`：默认 elevated-fill（白），hover 换成 floating-hover。
    final background = _hovered && _active ? t.buttonFloatingHover : t.buttonElevatedFill;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kSidebarPaintInset + DswTokens.strokeWidth),
      child: MouseRegion(
        cursor: _active ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Semantics(
          button: true,
          label: widget.label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _active ? _handleTap : null,
            child: AnimatedContainer(
              key: NewSessionButton.cardKey,
              duration: DswTokens.durationFast,
              curve: DswTokens.easing,
              height: kNewSessionHeight,
              padding: const EdgeInsets.symmetric(
                horizontal: DswTokens.space12,
                vertical: DswTokens.space8,
              ),
              decoration: BoxDecoration(
                // 官方 `.newSession` 白底（button-elevated-fill），不是透明。
                color: background,
                borderRadius: BorderRadius.circular(DswTokens.radiusMd),
                border: Border.all(
                  // 官方 0.5px；用令牌的半份表达发丝描边。
                  color: t.borderL3,
                  width: DswTokens.strokeWidth / 2,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_busy)
                    SizedBox(
                      width: kNewSessionIconSize,
                      height: kNewSessionIconSize,
                      child: CircularProgressIndicator(
                        strokeWidth: DswTokens.strokeWidth,
                        color: t.textSecondary,
                      ),
                    )
                  else
                    DswIcon(
                      // 官方展开态 `IconNewChatOutlineMedium size={14}`。
                      DswIcons.newChatOutlineMedium,
                      key: NewSessionButton.iconKey,
                      size: kNewSessionIconSize,
                      strokeWidth: DswIcons.strokeMedium,
                      color: _active ? t.textPrimary : t.textTertiary,
                    ),
                  const SizedBox(width: kSidebarLabelGap),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _active ? t.textPrimary : t.textTertiary,
                        fontSize: kSidebarTitleFontSize,
                        fontWeight: DswTokens.weightMedium,
                        height: kSidebarTitleLineHeight / kSidebarTitleFontSize,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
