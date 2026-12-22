/// 一个工作区分组：标题行 + 该组会话列表（可折叠）。
///
/// 官方结构（`dsh-client-ui-workspace/src/client/rows/WorkspaceBrowser.tsx` +
/// `Rows.module.css:112-116`）：
/// ```
/// section
/// ├─ button.projectRow      ← height 32, radius-md；chevron + 工作区名
/// └─ (展开时) 会话行 * n    ← 缩进 calc(16px + 6px)
/// ```
///
/// ## 用户决策
///
/// * **标题右侧不显示会话数量**（旧实现有 `'${workspace.sessions.length}'`，已删）。
/// * 不属于任何工作区的会话归到「未分组工作区」
///   （[WorkspaceSummary.ungroupedWorkspaceId]）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/session_repository.dart';
import '../../api/session_status.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';
import '../sidebar_providers.dart';
import 'session_row.dart';
import 'sidebar_row.dart';

/// 未归属任何工作区的会话所在分组的标题。
const String kUngroupedWorkspaceTitle = '未分组工作区';

/// 一个工作区分组。
class WorkspaceGroup extends ConsumerWidget {
  const WorkspaceGroup({
    super.key,
    required this.workspace,
    this.activeSessionId,
    this.notices = const <String, SessionNotice>{},
    this.onSessionTap,
    this.onSessionMenuAction,
    this.onSessionRename,
    this.onToggle,
  });

  final WorkspaceSummary workspace;

  /// 当前选中会话 id（由 [DshSidebar] 从 `activeSessionProvider` 读取后传入）。
  final String? activeSessionId;

  /// 会话 id → 通知态（由 [DshSidebar] 从 `sessionStatusProvider` 取）。
  final Map<String, SessionNotice> notices;

  final void Function(SessionSummary session)? onSessionTap;
  final void Function(SessionMenuAction action, SessionSummary session)? onSessionMenuAction;
  final void Function(String title, SessionSummary session)? onSessionRename;

  /// 折叠态切换；为 null 时读 [collapsedWorkspacesProvider] 自己处理。
  final VoidCallback? onToggle;

  /// 分组标题：未分组组用「未分组工作区」。
  String get title => workspace.isUngrouped ? kUngroupedWorkspaceTitle : workspace.title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = DswTokens.of(Theme.of(context).brightness);
    final collapsed = ref.watch(collapsedWorkspacesProvider).contains(workspace.id);
    final toggle = onToggle ?? () => ref.read(collapsedWorkspacesProvider.notifier).toggle(workspace.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SidebarRow(
          height: kWorkspaceRowHeight,
          semanticLabel: title,
          onTap: toggle,
          child: Row(
            children: [
              // 官方 `Rows.tsx:314-316`：`row.expanded ? IconFolderOpenRegular : IconFolderCloseRegular`。
              SidebarRowGlyph(
                child: DswIcon(
                  collapsed ? DswIcons.folderCloseRegular : DswIcons.folderOpenRegular,
                  size: kSidebarIconSize,
                  color: t.textSecondary,
                ),
              ),
              const SizedBox(width: DswTokens.space2),
              // 官方 `Rows.tsx:317-319`：`IconTriangleRightFillRegular`，展开时旋转 90°。
              SidebarRowGlyph(
                child: AnimatedRotation(
                  turns: collapsed ? 0 : 0.25,
                  duration: DswTokens.durationFast,
                  curve: DswTokens.easing,
                  child: DswIcon(
                    DswIcons.triangleRightFillRegular,
                    size: kSidebarIconSize,
                    color: t.textTertiary,
                  ),
                ),
              ),
              const SizedBox(width: kSidebarLabelGap - DswTokens.space2),
              // 标题右侧**不**放会话数量（用户决策）。
              Expanded(
                child: SidebarRowTitle(
                  title,
                  color: t.textSecondary,
                  weight: DswTokens.weightMedium,
                ),
              ),
            ],
          ),
        ),
        if (!collapsed)
          for (final session in workspace.sessions)
            SessionRow(
              session: session,
              notice: notices[session.id] ?? SessionNotice.none,
              onTap: onSessionTap == null ? null : () => onSessionTap!(session),
              onMenuAction: onSessionMenuAction,
              onRename: onSessionRename,
            ),
      ],
    );
  }
}
