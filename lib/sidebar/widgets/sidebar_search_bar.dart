/// 工作区标题行的搜索框（决策 #3：搜索框移到「工作区」标题行位置）。
///
/// 官方 `.sectionHeader` 结构（`dsh-client-ui-workspace/src/client/WorkspaceBrowser.module.css:66-79`
/// + `WorkspaceBrowser.tsx:190-215`）：
/// ```
/// div.sectionHeader                     ← height 36, gap 4
/// ├─ span.sectionLabel                  ← "工作区"（灰）
/// └─ div.searchSlot > div.search[.searchExpanded]
///    ├─ button.searchButton            ← 放大镜
///    ├─ input.searchInput              ← placeholder「搜索会话名称」
///    └─ button.clearButton             ← 仅展开态
/// ```
///
/// **用户决策 #3**：官方是「放大镜图标按钮」，但本轮保留**输入框**放在这个位置，
/// 一行内是 `[搜索图标] [输入框 hint「搜索历史会话」] [×清除]`。
///
/// **修 bug：hint 文字垂直不居中。** 原因是旧的 `InputDecoration(isCollapsed: true)`
/// 把内容压到行顶，再被外层 `SizedBox(height: …)` 居中，视觉上偏上。修法三件套：
/// `isDense: true` + **上下对称**的 `contentPadding` +
/// `alignLabelWithHint: true`（配合 `textAlignVertical: TextAlignVertical.center`），
/// 让输入文本与 hint 在同一个 32 高的盒子里垂直居中。
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';

/// 工作区标题行的搜索框。
///
/// 是输入框而不是按钮（用户决策：就地本地过滤），所以直接持有
/// [TextEditingController]；查询串由外部（`sessionQueryProvider`）驱动。
class SidebarSearchBar extends StatefulWidget {
  const SidebarSearchBar({
    super.key,
    required this.controller,
    required this.onChanged,
    this.hint = '搜索历史会话',
    this.autofocus = false,
  });

  final TextEditingController controller;

  /// 查询串变化（已 trim 之外原样传出，过滤侧自己 trim）。
  final ValueChanged<String> onChanged;

  final String hint;
  final bool autofocus;

  /// 输入框 key（测试断言 contentPadding 对称 / 高度用）。
  static const ValueKey<String> fieldKey = ValueKey<String>('sidebarSearchField');

  /// 清除按钮 key。
  static const ValueKey<String> clearKey = ValueKey<String>('sidebarSearchClear');

  @override
  State<SidebarSearchBar> createState() => _SidebarSearchBarState();
}

class _SidebarSearchBarState extends State<SidebarSearchBar> {
  @override
  void initState() {
    super.initState();
    // 清除按钮的显隐依赖文本是否为空（dsh-Go 用 ValueListenableBuilder）。
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged('');
  }

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    final hasText = widget.controller.text.isNotEmpty;

    // 官方 `.searchExpanded { height: 32px; padding: 0 4px 0 0 }` 的等价盒。
    return SizedBox(
      height: kSearchFieldHeight,
      child: Row(
        children: [
          SizedBox(
            width: DswTokens.space24 * kSidebarScale,
            child: Center(
              child: DswIcon(
                DswIcons.search,
                size: kSidebarIconSize,
                color: t.textTertiary,
              ),
            ),
          ),
          const SizedBox(width: kSearchBarIconGap),
          Expanded(
            child: TextField(
              key: SidebarSearchBar.fieldKey,
              controller: widget.controller,
              autofocus: widget.autofocus,
              textInputAction: TextInputAction.search,
              onChanged: widget.onChanged,
              // 搜索键收起键盘，让结果露出来（dsh-Go `_SearchField.onSubmitted`）。
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
              style: TextStyle(
                color: t.textPrimary,
                fontSize: kSidebarTitleFontSize,
                height: kSidebarTitleLineHeight / kSidebarTitleFontSize,
              ),
              // ── hint 垂直居中的三件套（bug 修复）────────────────────────
              // 1) 内容区垂直居中；
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                filled: false,
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                // 2) 上下**对称**的 contentPadding：32 高的盒子、22 行高的文字，
                //    上下各 5，正好居中。旧实现用 isCollapsed:true（上下 0）再靠
                //    外层 SizedBox 居中，hint 会贴在行顶。
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 0,
                  vertical: kSearchFieldContentPadding,
                ),
                // 3) hint 与输入内容同基线（isDense 下必须显式打开）。
                alignLabelWithHint: true,
                hintText: widget.hint,
                hintStyle: TextStyle(
                  color: t.textTertiary,
                  fontSize: kSidebarTitleFontSize,
                  height: kSidebarTitleLineHeight / kSidebarTitleFontSize,
                ),
              ),
            ),
          ),
          // 清除按钮只在有文字时出现（dsh-Go 同款行为）。
          if (hasText)
            Semantics(
              button: true,
              label: '清空搜索',
              child: GestureDetector(
                key: SidebarSearchBar.clearKey,
                behavior: HitTestBehavior.opaque,
                onTap: _clear,
                child: SizedBox(
                  width: kSearchClearButtonSize,
                  height: kSearchClearButtonSize,
                  child: Center(
                    child: DswIcon(
                      DswIcons.closeFillRegular,
                      size: kSidebarIconSize,
                      color: t.textTertiary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
