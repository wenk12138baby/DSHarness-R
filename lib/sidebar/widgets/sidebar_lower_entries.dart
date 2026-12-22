/// 侧边栏**下方**（工作区列表之后、账号栏之上）的插件入口区。
///
/// 数据：`sidebarLowerEntriesProvider` → [SidebarLowerEntry] 列表
/// （槽位 `sidebar.footer.action`，官方 `SidebarRoot.tsx:468-471`）。
///
/// 本机（fnOS）上能解析到的典型条目是 `dsh-fnos-panel` 注册的
/// 「注意事项」（`id: 'dsh-fnos-panel-access'`，见
/// `lib/api/sidebar_registry.dart` 的 `_lowerByPackage`）。
///
/// **这些入口没有原生页面**：官方它们是插件自己的按钮 / 弹层，WebView 里才有
/// 对应 UI。所以点击只把 [SidebarLowerEntry] 交给壳层的 [onLowerEntryTap]，
/// 由 A 组用 `buildPanelOpenScript(panelId)` 注入 WebView（entry.panelId 为空时
/// 说明它没有中央面板，壳层可退化为「先打开宿主页面再点按钮」）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_providers.dart';
import '../../api/sidebar_registry.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';
import 'sidebar_row.dart';

/// 侧边栏下方插件入口区。
class SidebarLowerEntries extends ConsumerWidget {
  const SidebarLowerEntries({super.key, this.onLowerEntryTap});

  /// 点某个入口；壳层负责开 WebView 面板。
  final void Function(SidebarLowerEntry entry)? onLowerEntryTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DswTokens.of(Theme.of(context).brightness);
    final entries = ref.watch(sidebarLowerEntriesProvider);

    return entries.when(
      // 加载中不占位：这一区在列表末尾，晚了出现也不会跳高（比骨架屏更安静）。
      loading: () => const SizedBox.shrink(),
      error: (error, stackTrace) => const SizedBox.shrink(),
      data: (items) {
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final entry in items)
              SidebarRow(
                height: kSettingsRowHeight,
                semanticLabel: entry.label,
                onTap: onLowerEntryTap == null ? null : () => onLowerEntryTap!(entry),
                child: Row(
                  children: [
                    SidebarRowGlyph(
                      width: kSidebarIconSlotWidth,
                      child: DswIcon(DswIcons.info, size: kSidebarIconSize, color: t.textSecondary),
                    ),
                    const SizedBox(width: kSidebarLabelGap),
                    Expanded(child: SidebarRowTitle(entry.label, color: t.textSecondary)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
