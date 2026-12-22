/// 「哪些会话行该出现在侧栏树里」——照抄官方 `tree.ts` 的可见性规则。
///
/// ## F5（0.1.5 真机反馈）：空会话切走后仍在侧栏
///
/// 用户实测：新建空会话 → 点历史会话 → 空会话**仍在侧栏**（官方 web 会消失）。
///
/// ## 官方到底怎么做的（只读源码核对）
///
/// 官方**不删、也不 archive** 那个 blank 会话，而是**在派生树时把它过滤掉**：
///
/// * `dsh-client-ui-workspace/src/client/tree.ts:224-243` `sessionVisible()`：
///   ```ts
///   /** Ordinary sessions are visible; among blank sessions, only the current one
///    *  is visible. ... */
///   function sessionVisible(session, current, archived, archivedFilter) {
///     if (session.origin === 'subagent') return false
///     if (session.blank && session.id !== current) return false
///     ...
///   }
///   ```
/// * `current` = `mainSessionId(list)`（同文件 `:47-49`）：`retainedBy.mainView > 0`
///   的那个会话，也就是**中央主视图正在显示的那个**。
/// * 该过滤同时用于分组树（`deriveGroups` → `groupByWorkspace`，同文件
///   `:325-367`）：`if (!sessionVisible(...)) continue`。
/// * blank 会话在 Host 侧一直存在，并且**会被复用**：
///   `navigation.ts:236-251` `createInWorkspace()` 找「同工作区第一个 blank」作为
///   `sessionId` 传给 `sessions.create`，所以点「新会话」是**回到**那个 blank，
///   而不是再造一个。
///
/// 官方全仓（`dsh-client-ui-workspace/src/client/**`、`dsh-client-ui-session/src/client/index.ts`）
/// 没有一处对 blank 调 `session/delete` 或 `workspace/archiveSession`；dsh-Go
/// 也一样，`app/lib/state/sessions_state.dart:335` 的 `_visible()` 直接
/// `!s.blank` 把 blank 全部滤掉（它把新会话放在 composer 里，根本没有空行）。
///
/// 所以本 App 照抄的是**「隐藏」**，不是「删除」：`activeSessionProvider` 就是
/// 我们这边的「当前主视图会话」。
library;

import '../api/session_repository.dart';

/// 按官方 `sessionVisible` 过滤工作区树：blank 会话只保留 [currentSessionId]。
///
/// * [currentSessionId] 为 `null`（还没选会话）→ 所有 blank 行都不显示；
/// * 分组与顺序保持不变（官方也不因为过滤掉唯一成员就删组）；
/// * [SessionSummary.isSubagent] 的过滤已在 `SessionRepository` 层做过，这里不重复。
List<WorkspaceSummary> visibleWorkspaceTree(
  List<WorkspaceSummary> tree,
  String? currentSessionId,
) {
  final current = currentSessionId?.trim();
  return [
    for (final workspace in tree)
      WorkspaceSummary(
        id: workspace.id,
        title: workspace.title,
        path: workspace.path,
        updatedAt: workspace.updatedAt,
        sessions: [
          for (final session in workspace.sessions)
            if (!session.blank || session.id == current) session,
        ],
      ),
  ];
}
