/// 一条会话行（含通知态圆点与长按菜单）。
///
/// 官方结构（`dsh-client-ui-workspace/src/client/rows/Rows.tsx` +
/// `Rows.module.css:123-130`）：
/// ```
/// div.sessionRow (height:32, radius-md)
/// ├─ span.slot        ← 状态位（运行中圆点 / 图钉镜像），16×20
/// ├─ span.title       ← 标题，margin: 0 6px 0 label-gap
/// └─ div.rowQuickActions ← 图钉 + 溢出菜单（首版用长按菜单代替）
/// ```
///
/// ## 用户决策
///
/// **只显示标题**（无时间、无副标题）。标题前的圆点是**通知态**，不是运行中：
/// * `SessionNotice.none`（默认）→ **不画点**（保留占位槽，标题不抖动）；
/// * `SessionNotice.pending`（待审批 / 待提问）→ 黄点（[DswTokens.warning]）；
/// * `SessionNotice.done`（跑完了还没看）→ 绿点（[DswTokens.success]）。
/// 用户点开该会话后由调用方 `sessionStatusRepository.clear(sid)`，圆点回到无。
///
/// 长按菜单项（官方 `locales.ts` 的 `rename` / `menu.archiveSession` /
/// `menu.unarchiveSession` / `menu.pinSession` / `menu.unpinSession`）：
/// 重命名、归档/取消归档、置顶/取消置顶。
/// **不做「永久删除」**：stock Host 没有 `/dsh-go/v1/sessions/delete` 路由
/// （见 `lib/api/session_repository.dart` 的 `deleteSession` 文档与 api 层报告）。
library;

import 'package:material_ui/material_ui.dart';

import '../../api/session_repository.dart';
import '../../api/session_status.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../sidebar_metrics.dart';
import 'sidebar_row.dart';

/// 会话行的菜单动作（长按弹出）。
enum SessionMenuAction { rename, archive, unarchive, pin, unpin }

/// 一条会话行。
class SessionRow extends StatelessWidget {
  const SessionRow({
    super.key,
    required this.session,
    this.notice = SessionNotice.none,
    this.onTap,
    this.onMenuAction,
    this.onRename,
    this.indent = kWorkspaceSessionIndent,
  });

  final SessionSummary session;

  /// 通知态（决定标题前圆点：无 / 黄 / 绿）。
  final SessionNotice notice;

  /// 点行（写 `activeSessionProvider` + 清通知态）。
  final VoidCallback? onTap;

  /// 菜单动作回调（未提供时该行不弹菜单）。
  final void Function(SessionMenuAction action, SessionSummary session)? onMenuAction;

  /// 重命名提交回调；未提供时用内置对话框收集新标题后交给 [onRename]。
  final void Function(String title, SessionSummary session)? onRename;

  /// 相对工作区标题的缩进。
  final double indent;

  /// 展示用标题：`blank` 会话统一显示「新会话」。
  String get displayTitle => session.blank ? '新会话' : session.title;

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    final titleColor = session.archived ? t.textCaption : t.textPrimary;

    return SidebarRow(
      paddingStart: kSidebarRowPadding - kSidebarPaintInset + indent,
      semanticLabel: displayTitle,
      onTap: onTap,
      onLongPress: onMenuAction == null ? null : () => _showMenu(context),
      child: Row(
        children: [
          SidebarRowGlyph(child: NoticeDot(notice: notice)),
          const SizedBox(width: kSidebarLabelGap),
          Expanded(
            child: SidebarRowTitle(
              displayTitle,
              color: titleColor,
              // U6：不因为「当前打开」加粗 —— 选中态整体取消。
              // F2（0.1.9）：行文字再细一档，w400 → w300；0.1.10 再收到 350
              // （见 panel_list.dart 同处）。
              weight: kSidebarRowTitleWeight,
            ),
          ),
          if (session.pinned) ...[
            const SizedBox(width: kSidebarLabelGap),
            // 官方 `Rows.tsx:453` 的 PinnedIndicator：`IconPinFillRegular size={14}`。
            DswIcon(DswIcons.pinFillRegular, size: kSidebarPinSize, color: t.textTertiary),
          ],
        ],
      ),
    );
  }

  Future<void> _showMenu(BuildContext context) async {
    final t = DswTokens.of(Theme.of(context).brightness);
    final actions = <SessionMenuAction, String>{
      SessionMenuAction.rename: '重命名',
      if (session.archived)
        SessionMenuAction.unarchive: '取消归档'
      else
        SessionMenuAction.archive: '归档会话',
      if (session.pinned)
        SessionMenuAction.unpin: '取消置顶'
      else
        SessionMenuAction.pin: '置顶会话',
    };

    final action = await showModalBottomSheet<SessionMenuAction>(
      context: context,
      backgroundColor: t.bgLayer2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(DswTokens.radiusXl)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DswTokens.pagePadding,
                DswTokens.space12,
                DswTokens.pagePadding,
                DswTokens.space8,
              ),
              child: Text(
                displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.textTertiary,
                  fontSize: DswTokens.fontSizeXxs,
                ),
              ),
            ),
            for (final entry in actions.entries)
              InkWell(
                onTap: () => Navigator.of(sheetContext).pop(entry.key),
                child: SizedBox(
                  height: DswTokens.rowMinHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: DswTokens.pagePadding),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        entry.value,
                        style: TextStyle(color: t.textPrimary, fontSize: DswTokens.fontSizeS),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: DswTokens.space8),
          ],
        ),
      ),
    );

    if (action == null || !context.mounted) return;
    if (action == SessionMenuAction.rename) {
      final newTitle = await _promptRename(context);
      if (newTitle == null || !context.mounted) return;
      onRename?.call(newTitle, session);
      return;
    }
    onMenuAction?.call(action, session);
  }

  Future<String?> _promptRename(BuildContext context) async {
    final t = DswTokens.of(Theme.of(context).brightness);
    final controller = TextEditingController(text: session.blank ? '' : session.title);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: t.bgLayer2,
        title: Text('重命名会话', style: TextStyle(color: t.textPrimary, fontSize: DswTokens.fontSizeM)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(color: t.textPrimary, fontSize: DswTokens.fontSizeS),
          decoration: InputDecoration(hintText: '会话名称', hintStyle: TextStyle(color: t.textDimmed)),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text('取消', style: TextStyle(color: t.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.isEmpty) return null;
    return result;
  }
}

/// 会话行标题前的**通知态圆点**。
///
/// 三态：
/// * [SessionNotice.none] → 不画点（但**保留同宽空槽**，避免同组行标题左右跳动）；
/// * [SessionNotice.pending] → 黄点；
/// * [SessionNotice.done] → 绿点。
///
/// 用 [AnimatedSwitcher] 让态与态之间淡入，避免刷新时闪烁（dsh-Go
/// `session_tile.dart:140-147` 的同一手法）。
class NoticeDot extends StatelessWidget {
  const NoticeDot({super.key, required this.notice, this.diameter = kNoticeDotSize});

  final SessionNotice notice;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final t = DswTokens.of(Theme.of(context).brightness);
    final color = switch (notice) {
      SessionNotice.pending => t.warning,
      SessionNotice.done => t.success,
      SessionNotice.none => null,
    };
    return AnimatedSwitcher(
      duration: DswTokens.durationFast,
      child: color == null
          ? SizedBox.square(key: const ValueKey('notice-none'), dimension: diameter)
          : Container(
              key: ValueKey('notice-${notice.name}'),
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
    );
  }
}
