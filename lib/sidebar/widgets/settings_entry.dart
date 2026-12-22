/// 底部「设置」入口。
///
/// 官方：`sidebar.settings` 槽（由 `dsh-client-ui-settings-general` 注册），
/// 行高 **42px**（规格 §1.2：设置触发器行），图标 + 文案，位于 `.footArea`。
///
/// 首版只做「回调 + 高亮」，具体设置页由 `lib/settings/` 提供，本层不 import 它。
/// **改版后备注（13 条决策）**：底部换成账号栏（`AccountBar`），整栏点击即
/// 进设置，不再有独立的「设置」行；本组件保留作为无账号数据时的替代实现。

library;

import 'package:material_ui/material_ui.dart';

import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';
import 'sidebar_row.dart';

/// 设置入口行。
class SettingsEntry extends StatelessWidget {
  const SettingsEntry({
    super.key,
    this.onTap,
    this.label = '设置',
  });

  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    return SidebarRow(
      height: kSettingsRowHeight,
      semanticLabel: label,
      onTap: onTap,
      child: Row(
        children: [
          SidebarRowGlyph(
            width: kSidebarIconSlotWidth,
            child: DswIcon(DswIcons.settings, size: kSidebarIconSize, color: t.textPrimary),
          ),
          const SizedBox(width: kSidebarLabelGap),
          Expanded(child: SidebarRowTitle(label)),
        ],
      ),
    );
  }
}
