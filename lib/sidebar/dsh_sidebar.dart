/// 原生侧边栏主体（布局对齐官方 Web 侧边栏参考图2）。
///
/// 结构（垂直顺序，官方参考图2 §1 的结构树）：
/// ```
/// 品牌行      BrandRow            ← logo + `Deepseek` + `HARNESS` 药丸 + 右侧收起面板
/// 新会话按钮  NewSessionButton    ← 官方描边卡片（白底 / 0.5px 描边 / 高 38 / 居中）
/// 滚动区      CustomScrollView
///  ├ 工具区   PanelList           ← 5 行平铺：插件 / 插件市场 / 自动化任务 / 记忆系统 / 更多
///  ├ 标题行   _SectionHeader      ← 搜索框（决策 #3：搜索框移到「工作区」标题行位置）
///  ├ 工作区树 WorkspaceGroup * n  ← 可折叠，标题右侧不显示会话数
///  └ （无下方插件区 —— 决策 #6 删掉了「注意事项」整块）
/// 账号栏      AccountBar          ← 头像 + 用户名 + 右侧三点（点击 = 进设置，F4）
/// ```
///
/// **宽度**：不再自己 `clamp`。A 组的 `ShellScaffold` 传屏宽 78%（用户决策），
/// 本组件只用 [width]，由壳层决定。
///
/// **抽屉收回**：本层不调 `closeDrawer`。壳层 `ref.listen(activeSessionProvider)`
/// 变化时收回（A 组负责）；点会话 / 点新建都会写它，所以两者都能触发。
///
/// **本文不 import `lib/chat/`**：侧边栏只往 [activeSessionProvider] 写选中会话，
/// chat 层监听它自己切 WebView。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api_providers.dart';
import '../api/session_repository.dart';
import '../api/session_search.dart';
import '../api/session_status.dart';
import '../api/sidebar_registry.dart';
import '../shell/dsw_context.dart';
import '../shell/dsw_snackbar.dart';
import '../theme/dsw_tokens.dart';
import 'session_visibility.dart';
import 'sidebar_metrics.dart';
import 'sidebar_providers.dart';
import 'widgets/account_bar.dart';
import 'widgets/brand_row.dart';
import 'widgets/new_session_button.dart';
import 'widgets/panel_list.dart';
import 'widgets/session_row.dart';
import 'widgets/sidebar_search_bar.dart';
import 'widgets/workspace_group.dart';

/// 原生侧边栏。
class DshSidebar extends ConsumerStatefulWidget {
  const DshSidebar({
    super.key,
    this.width = kSidebarDefaultWidth,
    this.radius = DswTokens.radiusPanel,
    this.onSettingsTap,
    this.onPanelTap,
    this.onCloseTap,
    this.onNewSession,
    this.logo,
  });

  /// 品牌行 logo（默认用 `icon_256.png` 位图；集成时注入官方鱼形矢量 `FishLogo`）。
  final Widget? logo;

  /// 侧边栏宽度。**壳层传入什么就是什么，本组件不再 clamp**
  /// （A 组的 `ShellScaffold` 传屏宽 78%）。
  final double width;

  /// 大 R 角（用户 2026-11-27 暂定 28）。
  ///
  /// **只有右侧两个角**（U1）：左侧贴屏幕边，圆了反而露出后面的底色。
  /// 壳层的 `Drawer(shape:)` 必须用同一个形状，否则 [Material] 的圆角会被
  /// `Drawer` 的零圆角 `Clip.hardEdge` 裁成直角（U1 的根因）。
  final double radius;

  /// 底部账号栏点击（= 进设置）。壳层已有 `onSettingsTap` 直接复用。
  final VoidCallback? onSettingsTap;

  /// 工具区面板入口回调（决策 #5）：把入口交给壳层，壳层用
  /// `buildPanelOpenScript(entry.id)` 注入 WebView。
  final void Function(SidebarPanelEntry entry)? onPanelTap;

  /// 品牌行右侧「收起面板」点击（决策 #1）：壳层接到 `_closeDrawer`。
  final VoidCallback? onCloseTap;

  /// **B1 修复的接线点**：新建会话。
  ///
  /// 壳层（持有 WebView 控制器）应传入「点官方侧栏的新会话按钮并等官方切过去」
  /// 的实现，即 `SessionSwitcher.startNewSession()`；返回新会话 id，失败返回
  /// `null`。未提供时本层退回 Host API 的 `session/create`（旧链路，仅作兼容）。
  final Future<String?> Function()? onNewSession;

  @override
  ConsumerState<DshSidebar> createState() => _DshSidebarState();
}

class _DshSidebarState extends ConsumerState<DshSidebar> {
  /// 搜索框控制器（查询串同步写 [sessionQueryProvider]）。
  late final TextEditingController _searchController;

  /// 新建会话进行中标记：防止连点重复创建、重复写 provider。
  bool _creatingSession = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final activeSessionId = ref.watch(activeSessionProvider);
    final query = ref.watch(sessionQueryProvider);
    // F5：blank 会话只显示「当前主视图」那一个（官方 `tree.ts:236` 的
    // `session.blank && session.id !== current → 不可见`）。这里在树上先过滤，
    // 搜索 / 折叠 / 计数都跟着走同一条规则。
    final workspaces = ref.watch(workspacesProvider).whenData(
      (List<WorkspaceSummary> tree) => visibleWorkspaceTree(tree, activeSessionId),
    );
    final notices = ref.watch(sessionStatusProvider).value ?? const <String, SessionNotice>{};

    return SizedBox(
      // 用户决策：宽度直接使用传入值，不 clamp。
      width: widget.width,
      child: Material(
        color: t.bgSidebar,
        // U1：圆角只给右侧两个角（左侧贴屏幕边）。
        borderRadius: BorderRadius.horizontal(right: Radius.circular(widget.radius)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          right: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: kSidebarInlinePadding,
              vertical: kSidebarVerticalPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 品牌行：logo + Deepseek + HARNESS 药丸 + 收起面板（决策 #1 / F3）。
                BrandRow(
                  logo: widget.logo,
                  onToggle: widget.onCloseTap,
                ),
                // 新会话按钮：品牌行正下方的官方描边卡片（决策 #2）。
                NewSessionButton(
                  onPressed: _creatingSession ? null : _createSession,
                ),
                const SizedBox(height: kSidebarLabelGap),
                Expanded(
                  child: CustomScrollView(
                    // 滚轮接力（规格 §8.3 第 3 条）：导航区与工作区树同属一个
                    // 滚动视口，导航先滚出，分组标题吸顶后列表继续滚。
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: kSidebarLabelGap),
                          child: PanelList(onPanelTap: _handlePanelTap),
                        ),
                      ),
                      // 「工作区」标题行 = 搜索框所在行（决策 #3）。它始终在，
                      // 因为搜索框就在这一行里；查询非空时下方换成平铺结果。
                      SliverToBoxAdapter(
                        child: _SearchRow(
                          controller: _searchController,
                          onChanged: (value) =>
                              ref.read(sessionQueryProvider.notifier).state = value,
                        ),
                      ),
                      if (query.trim().isEmpty)
                        ..._workspaceSlivers(t, workspaces, activeSessionId, notices)
                      else
                        ..._searchSlivers(workspaces, activeSessionId, notices, query),
                      const SliverToBoxAdapter(child: SizedBox(height: kSidebarLabelGap)),
                    ],
                  ),
                ),
                // 最底部：账号栏（点击整栏 = 进设置）。
                AccountBar(onSettingsTap: widget.onSettingsTap),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── 工作区树 ────────────────────────────────────────────────────────────

  /// 工作区列表的三态：loading 骨架 / error 文案 / data（含空态）。
  List<Widget> _workspaceSlivers(
    DswTokens t,
    AsyncValue<List<WorkspaceSummary>> workspaces,
    String? activeSessionId,
    Map<String, SessionNotice> notices,
  ) {
    return workspaces.when<List<Widget>>(
      loading: () => [
        SliverToBoxAdapter(
          child: Column(
            children: [
              for (var i = 0; i < kSidebarSkeletonRows; i++) const _SkeletonRow(),
            ],
          ),
        ),
      ],
      error: (error, stackTrace) => [
        SliverToBoxAdapter(
          child: _HintText('会话列表加载失败：$error', color: t.error),
        ),
      ],
      data: (tree) {
        if (tree.isEmpty) {
          return [SliverToBoxAdapter(child: _HintText('暂无会话', color: t.textTertiary))];
        }
        return [
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => WorkspaceGroup(
                workspace: tree[index],
                activeSessionId: activeSessionId,
                notices: notices,
                onSessionTap: _selectSession,
                onSessionMenuAction: _handleSessionMenu,
                onSessionRename: _renameSession,
              ),
              childCount: tree.length,
            ),
          ),
        ];
      },
    );
  }

  // ── 搜索结果（本地标题过滤，照 dsh-Go 的「边打边过滤」） ─────────────────

  List<Widget> _searchSlivers(
    AsyncValue<List<WorkspaceSummary>> workspaces,
    String? activeSessionId,
    Map<String, SessionNotice> notices,
    String query,
  ) {
    final tree = workspaces.value;
    if (tree == null) {
      return [
        const SliverToBoxAdapter(
          child: _HintText('正在加载会话…', color: null),
        ),
      ];
    }
    // 用户决策：只搜标题（C 组 `searchSessions`），空查询本分支不会进来。
    final hits = searchSessions(tree, query);
    if (hits.isEmpty) {
      return [SliverToBoxAdapter(child: _HintText('没有匹配的历史会话', color: context.dsw.textTertiary))];
    }
    return [
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final session = hits[index];
            return SessionRow(
              session: session,
              notice: notices[session.id] ?? SessionNotice.none,
              indent: 0,
              onTap: () => _selectSession(session),
              onMenuAction: _handleSessionMenu,
              onRename: _renameSession,
            );
          },
          childCount: hits.length,
        ),
      ),
    ];
  }

  // ── 行为 ────────────────────────────────────────────────────────────────

  /// 点会话：写选中 id → 清通知态 → 提升 Host 侧优先级。
  ///
  /// 抽屉由壳层 `ref.listen(activeSessionProvider)` 收回（A 组）。
  void _selectSession(SessionSummary session) {
    ref.read(activeSessionProvider.notifier).state = session.id;
    // 从搜索结果里点开的：把查询清掉，下次打开侧栏回到完整会话树。
    if (ref.read(sessionQueryProvider).isNotEmpty) {
      _searchController.clear();
      ref.read(sessionQueryProvider.notifier).state = '';
    }
    // 用户决策：点开后黄/绿点回无（官方 `completionUnread` 同语义）。
    ref.read(sessionStatusRepositoryProvider).clear(session.id);
    // 让 Host 提升该会话的后台优先级（失败不影响打开）。
    unawaited(ref.read(sessionRepositoryProvider).activateSession(session.id));
  }

  /// 新建会话（决策 #2 的按钮 + B1 修复）。
  ///
  /// **B1 修复要点**：不再「走 API 建会话再靠 switchTo 切过去」。官方 web 的
  /// 侧栏（即使在原生端被 CSS 隐藏）里有自己的「新会话」按钮，点它由官方自己
  /// 创建 + 自己切换 + 自己渲染会话行，原生侧只需等 `aria-selected` 变化后同步
  /// [activeSessionProvider]。详见 `lib/chat/session_switcher.dart` 的
  /// `startNewSession` 与 dsh-Go `assets/web/dsh_web_open.js:281-291` 的
  /// `startNewSession`。
  ///
  /// 本层只负责调用 [sessionRepositoryProvider] 暴露的「点官方新会话按钮」通道，
  /// 不去轮询/切换：切换的职责属于 chat 层。
  Future<void> _createSession() async {
    if (_creatingSession) return;
    setState(() => _creatingSession = true);
    try {
      // 首选：壳层给的「点官方新会话按钮」通道（官方自己创建 + 自己切换）。
      final custom = widget.onNewSession;
      if (custom != null) {
        final id = await custom();
        if (!mounted) return;
        if (id == null || id.isEmpty) {
          _toast('新建会话失败：官方页面没有响应');
          return;
        }
        ref.read(activeSessionProvider.notifier).state = id;
        return;
      }
      // 兜底（未接壳层）：旧链路，Host API 建会话。
      final repository = ref.read(sessionRepositoryProvider);
      final id = await repository.createSession();
      if (!mounted) return;
      ref.read(activeSessionProvider.notifier).state = id;
    } on Object catch (error) {
      if (!mounted) return;
      _toast('新建会话失败：$error');
    } finally {
      if (mounted) setState(() => _creatingSession = false);
    }
  }

  Future<void> _renameSession(String title, SessionSummary session) async {
    try {
      await ref.read(sessionRepositoryProvider).renameSession(session.id, title);
    } on Object catch (error) {
      if (!mounted) return;
      _toast('重命名失败：$error');
    }
  }

  Future<void> _handleSessionMenu(SessionMenuAction action, SessionSummary session) async {
    final repository = ref.read(sessionRepositoryProvider);
    try {
      switch (action) {
        case SessionMenuAction.archive:
          await repository.archiveSession(session.id);
        case SessionMenuAction.unarchive:
          await repository.archiveSession(session.id, archived: false);
        case SessionMenuAction.pin:
          await repository.pinSession(session.id);
        case SessionMenuAction.unpin:
          await repository.pinSession(session.id, pinned: false);
        case SessionMenuAction.rename:
          // 由 [SessionRow] 的对话框分支直接走 `_renameSession`。
          break;
      }
    } on Object catch (error) {
      if (!mounted) return;
      _toast('操作失败：$error');
    }
  }

  /// 工具区入口点击（决策 #5 / F2）：**不再记本地高亮**（U6），
  /// **也不再在本地判定「装了没有」** —— 直接交给壳层跳转，失败由壳层提示。
  /// 缘由见 `lib/sidebar/widgets/panel_list.dart` 文件头的 F2 说明。
  void _handlePanelTap(SidebarPanelEntry entry) {
    widget.onPanelTap?.call(entry);
  }

  /// 统一白底黑字提示（U4）。
  void _toast(String message) => showDshSnackBar(context, message);
}

/// 「工作区」标题行 = 官方 `.sectionHeader { height: 36px }` 的搜索框版本。
///
/// 用户决策 #3：这一行就是 `[搜索图标] [输入框 hint] [×清除]`，替代原来的
/// 「工作区」文字行。高度固定 36（[kSearchRowHeight]），搜索框在其中垂直居中。
class _SearchRow extends StatelessWidget {
  const _SearchRow({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: kSearchRowHeight,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: kSidebarPaintInset + DswTokens.strokeWidth,
          end: kSidebarPaintInset + DswTokens.strokeWidth,
        ),
        child: Center(
          child: SidebarSearchBar(controller: controller, onChanged: onChanged),
        ),
      ),
    );
  }
}

/// 一行提示文字（空态 / 错误 / 搜索无结果）。
class _HintText extends StatelessWidget {
  const _HintText(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: kSidebarRowPadding,
        vertical: DswTokens.space8,
      ),
      child: Text(
        text,
        style: TextStyle(color: color ?? t.textTertiary, fontSize: kSidebarHintFontSize),
      ),
    );
  }
}

/// 首屏骨架行（工作区树加载态）。
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: kSidebarRowPadding,
        vertical: DswTokens.space2,
      ),
      child: Row(
        children: [
          Container(
            width: kSidebarIconSize,
            height: kSidebarIconSize,
            decoration: BoxDecoration(
              color: t.bgSkeleton,
              borderRadius: BorderRadius.circular(DswTokens.radiusXs),
            ),
          ),
          const SizedBox(width: kSidebarLabelGap),
          Expanded(
            child: Container(
              height: kSidebarTitleFontSize,
              decoration: BoxDecoration(
                color: t.bgSkeleton,
                borderRadius: BorderRadius.circular(DswTokens.radiusXs),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
