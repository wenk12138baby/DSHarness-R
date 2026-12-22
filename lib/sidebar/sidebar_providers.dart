/// 侧边栏自己的 UI 状态（不改 api 层，也不 import `lib/chat/`）。
///
/// 分层约定：
/// * [activeSessionProvider] —— **本层写、chat 层读**。侧边栏点会话 / 新建会话
///   成功后写它（且**只写一次**）；chat 层（`chatSessionProvider`）监听它切换 WebView。
/// * [collapsedWorkspacesProvider] —— 工作区分组折叠状态，纯本地视图态，
///   不写 Host 配置（官方 `groupBy` / 折叠态同样只存本地 store）。
///
/// **U6（2026-11-29）**：原 `activeSidebarPanelProvider`（工具区选中高亮）已删 ——
/// 用户决策「选中状态全部取消」，侧栏是浮层，不存在「当前页」概念。
/// * [sessionQueryProvider] —— 搜索框里的查询串，纯本地；空串表示「不搜索」。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;

/// 当前选中的会话 id；`null` 表示还没选。
///
/// chat 子智能体的 `chatSessionProvider` listen 它来切 WebView；本层只写。
/// **新建会话成功后只写一次**（不要在同一流程里重复写，否则 chat 层会重复
/// 触发切换，叠加 `onPageReady` 的重放逻辑会表现为「一直刷新」）。
final activeSessionProvider = StateProvider<String?>((ref) => null, name: 'activeSession');

/// 搜索框查询串（[DshSidebar] 的搜索框写入）。
///
/// 空串（trim 后为空）= 不搜索，工作区树照常展示；非空时列表换成
/// `searchSessions()` 的本地标题过滤结果。
final sessionQueryProvider = StateProvider<String>((ref) => '', name: 'sessionQuery');

/// 工作区分组折叠状态：`id ∈ 折叠集合` 即收起。
///
/// 默认全部展开（官方侧栏展开态默认展开当前工作区，首版统一展开）。
final collapsedWorkspacesProvider =
    NotifierProvider<CollapsedWorkspacesNotifier, Set<String>>(
      CollapsedWorkspacesNotifier.new,
      name: 'collapsedWorkspaces',
    );

/// [collapsedWorkspacesProvider] 的实现。
class CollapsedWorkspacesNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const <String>{};

  /// 切换某个工作区的折叠状态。
  void toggle(String workspaceId) {
    state = state.contains(workspaceId)
        ? ({...state}..remove(workspaceId))
        : {...state, workspaceId};
  }

  /// 显式设置。
  void setCollapsed(String workspaceId, bool collapsed) {
    if (collapsed == state.contains(workspaceId)) return;
    toggle(workspaceId);
  }

  bool isCollapsed(String workspaceId) => state.contains(workspaceId);
}
