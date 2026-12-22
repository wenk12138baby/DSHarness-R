/// 主框架：按连接状态分叉的壳。
///
/// - `NoHost`           → [OnboardingPlaceholder] → 点「添加主机」进 `HostsPage`
/// - `Connecting`       → 连接中
/// - `Connected`        → [ShellScaffold]：原生侧边栏 `DshSidebar` + 聊天 `ChatPage`
/// - `ConnectionFailed` → 失败页 + 重试
///
/// 集成职责（只有本文件做）：
///   1. 把侧边栏的 `activeSessionProvider` 桥到聊天层的 `chatSessionProvider`
///   2. 侧边栏「设置」→ 推 `SettingsPage`；「面板」→ 注入 JS 点官方入口（失败才提示）
///   3. 品牌行注入官方鱼形矢量 `FishLogo`
///
/// # 抽屉为什么不用 `Scaffold.drawer`
///
/// 两条硬需求 `Scaffold` 都做不到：
///
/// 1. **关闭必须正好 250ms**。`Scaffold` 的 `DrawerController` 关闭走的是
///    `_controller.fling(velocity: -1)`，即一条**弹簧仿真**（`SpringSimulation`），
///    时长由速度与弹簧参数决定；`_kBaseSettleDuration = 246ms` 只是控制器
///    `duration` 的占位，开合都没走 `animateTo`。想要确定时长只能自己拿
///    [AnimationController]。
/// 2. **左滑只认 40% 屏宽，且不能让 WebView 的纵向滚动陪葬**。`Scaffold` 的
///    `drawerEdgeDragWidth` 是一层覆盖在 body 上的**命中带**，带内横向 drag
///    识别器一旦先表态，`WebView`（Android 平台视图）的纵向滚动一起被吞。
///    而它的横向识别器我们无从定制判定顺序 —— 只能换成自写识别器。
///
/// 于是抽屉改成 dsh-Go 那套：一个 [AnimationController] + 自写
/// [DrawerDragRecognizer]（`drawer_drag.dart`，照抄 dsh-Go）+ `Transform.translate`
/// 浮层。相比 dsh-Go 只多一条：关着时**只在左侧 40%**（[kDrawerEdgeDragRatio]）
/// 起手，右侧聊天区完全不参与 Flutter 手势。
///
/// 视觉与行为上仍与 `Scaffold.drawer` 时代一致：圆角 28、点遮罩关闭、打开态
/// 左滑推回、返回键先收抽屉。`Drawer` 这个 widget 仍用来做抽屉容器（它只是
/// `ConstrainedBox` + `Material` + 语义角色），所以 `find.byType(Drawer)` 仍然可用。
library;

import 'dart:async';

import 'package:flutter/gestures.dart' show kMinFlingVelocity;
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart' show WebViewController;

import '../api/api_providers.dart'
    show sessionRepositoryProvider, workspacesProvider;
import '../api/session_repository.dart' show WorkspaceSummary;
import '../api/sidebar_registry.dart' show SidebarPanelEntry, buildPanelOpenScript;
import '../chat/chat_page.dart' show ChatPage, chatControllerProvider, chatSessionProvider, newSessionStarterProvider;
import '../host/host_profile.dart';
import '../notify/chat_alert_host.dart' show ChatAlertHost;
import '../notify/notify_lifecycle.dart' show appForegroundProvider;
import '../settings/host/hosts_page.dart';
import '../settings/plugins/third_party_plugins_page.dart';
import '../settings/settings_page.dart';
import '../settings/widgets/dsh_bottom_sheet.dart'
    show DshSheetAction, showDshBottomSheet, showDshNoticeSheet;
import '../sidebar/dsh_sidebar.dart';
import '../sidebar/sidebar_metrics.dart' show kBrandMarkHeight;
import '../sidebar/sidebar_providers.dart';
import '../theme/dsw_tokens.dart';
import 'app_connection.dart';
import 'diag.dart';
import 'drawer_drag.dart';
import 'dsw_context.dart';
import 'dsw_snackbar.dart' show kDswSnackBarTheme;
import 'fish_logo.dart';
import 'official_settings_bridge.dart'
    show
        OfficialSettingsOpenRequest,
        OfficialSettingsReturnTo,
        OfficialSettingsScene,
        officialSettingsExitRequestProvider,
        officialSettingsOpenRequestProvider,
        officialSettingsSceneProvider;
import 'official_settings_host_page.dart' show officialSettingsHostRoute;
import 'official_settings_providers.dart' show officialSettingsBridgeProvider;
import 'panel_scripts.dart';

/// 侧边栏大 R 角（用户 2026-11-27 暂定 28，看效果再改）。
const double kDrawerRadius = 28;

/// F5：工具区面板打不开时的弹层标题（说明里带面板名，见 `_openPanel`）。
const String kPanelOpenNotReadyTitle = '未能打开面板';
const String kPanelOpenFailedTitle = '未能打开面板';

/// 0.2.2：返回手势退桌面前的确认弹层（用户 2026-12-06 确认文案）。
const String kExitAppTitle = '退出应用？';
const String kExitAppMessage = '将返回桌面，后台连接可能断开。';
const String kExitAppCancel = '取消';
const String kExitAppConfirm = '退出';

/// P1：引导页「添加主机」按钮的最小高度（用户要求 48–52，取中间值 50）。
///
/// Flutter 的 `FilledButton` 不给 `minimumSize` 时只有 40dp 高，真机上偏小。
const double kOnboardingCtaMinHeight = 50;

/// P1：引导页「添加主机」按钮的最小宽度（长文案留余量，避免按钮看起来局促）。
const double kOnboardingCtaMinWidth = 200;

/// P1：引导页按钮左右内边距（`space24 + space8` = 32）。
const double kOnboardingCtaPaddingX = DswTokens.space24 + DswTokens.space8;

/// P1：引导页按钮上下内边距（`space12 + space2` = 14）。
const double kOnboardingCtaPaddingY = DswTokens.space12 + DswTokens.space2;

/// 抽屉宽度占屏宽的比例（用户 2026-11-28 决策：**78%**）。
///
/// 旧实现是 `(屏宽 - 48).clamp(264, 420)`，400dp 屏上得 352（88%），且
/// `DshSidebar` 内部又固定 280 → 抽屉 352、内容 280，右侧空出 72dp 错位。
/// 现在抽屉宽度与内容宽度**同源**：都用 [drawerWidthFor]，`DshSidebar` 的
/// `width` 由本文件传入，不再让它自己决定。
const double kDrawerWidthRatio = 0.78;

/// 抽屉左滑触发区占屏宽的比例（0.1.2 起保持 40%，用户 2026-11-28 明确「保持」）。
///
/// 40% 是权衡结果：
/// - 太小打不开（0.1.1 的实测反馈，默认 20dp）；
/// - 太大则聊天区左半边横向滑动都会被抢走。
///
/// 与 0.1.2 的区别：不再把这条带子交给 `Scaffold` 的横向识别器（那会让带内
/// 纵向滚动也失效），而是只作为自写识别器的起手范围 —— 带内先判方向，
/// 竖向位移超过 `kTouchSlop` 立刻让给聊天区。
const double kDrawerEdgeDragRatio = 0.4;

/// 抽屉开合的动画时长（用户 2026-11-28 决策：关闭 250ms）。
///
/// 打开也取同一值：同一根手指拖出来的进度，收回和弹出的节奏一致更自然。
const Duration kDrawerMotion = Duration(milliseconds: 250);

/// 抽屉开合曲线。`easeOutCubic` 与 dsh-Go 的 `glide`（`Cubic(0.32, 0.72, 0, 1)`）
/// 同族，收尾一样「先快后慢」；这里用框架内置曲线，少一份自定义常量。
const Curve kDrawerCurve = Curves.easeOutCubic;

/// 抽屉遮罩的 key（测试断言「明暗线跟随抽屉」用）。
///
/// 遮罩是 `Positioned(left: width * progress)` 里那个 [ColoredBox]；
/// 测试读它的全局左边界 = 抽屉右缘。
const Key kDrawerMaskKey = ValueKey<String>('drawerMask');

/// 抽屉宽度（逻辑像素）。
///
/// 换算规则：屏宽 × [kDrawerWidthRatio]。
///
/// 屏宽很小时（折叠屏外屏）不设下限：宁可窄一点，也不让 78% 的决策失真。
double drawerWidthFor(BuildContext context) =>
    MediaQuery.sizeOf(context).width * kDrawerWidthRatio;

/// 抽屉左滑触发区宽度（逻辑像素）。
///
/// 换算规则：屏宽 × [kDrawerEdgeDragRatio]。
///
/// **系统返回手势边界（应用层无法消除）**：Android 10+ 手势导航在屏幕左右边缘
/// 各约 20dp 的条带内优先响应系统返回，这部分触摸事件根本不会下发给 App。
/// 本值远大于 20dp，所以从边缘 20dp 之外起滑一定能打开抽屉；再从 20dp 内起滑
/// 是否打开取决于系统手势配置，属系统行为，**不要**用 `PopScope` /
/// `SystemChrome.setSystemUIOverlayStyle` 之类去抢。
double drawerEdgeDragWidthFor(BuildContext context) =>
    MediaQuery.sizeOf(context).width * kDrawerEdgeDragRatio;

/// 壳层统一底色的 key（P2 测试断言「每个连接状态分叉都在 [DswTokens.bgPrimary]
/// 底上」用）。
const Key kShellBackdropKey = ValueKey<String>('shellBackdrop');

/// P2（真机反馈「配置好主机 → 进聊天页中间闪一次黑屏」）：给任意一帧兜一层底色。
///
/// 用户决策是**直接统一铺背景盖住，不查根因**。铺法见 [AppShell.build]：
/// 状态机的每个分叉外面都套这一层，于是
/// `NoHost → Connecting → Connected` 之间**无论中间多出一帧**（Navigator 换页、
/// WebView 平台视图首帧、平台侧 window 未清）露出来的都是 [DswTokens.bgPrimary]，
/// 而不是 `MaterialApp` / `Scaffold` 的默认黑。
Widget dswBackdrop(BuildContext context, Widget child) => ColoredBox(
  key: kShellBackdropKey,
  color: context.dsw.bgPrimary,
  child: child,
);

/// 壳的根。
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(connectionStateProvider);
    // P2：**每个分叉**都自己铺一层 bgPrimary（不是只在根上包一层）。
    // 这样状态机切换时新旧两个分支各自都有不透明底色，中间不会漏出黑；
    // 同时每层的颜色都能单独断言（见 `test/shell/app_shell_test.dart`）。
    return switch (state) {
      NoHost() => dswBackdrop(context, const OnboardingPlaceholder()),
      Connecting() => dswBackdrop(context, const _CenteredMessage(text: '正在连接…')),
      ConnectionFailed(:final host, :final error) =>
        dswBackdrop(context, _ConnectionFailedView(host: host, error: error)),
      Connected() => dswBackdrop(
            context,
            // 0.2.4：通知宿主（保持 tracker 存活 + 点击跳会话 + 保活联动）。
            const ChatAlertHost(child: ShellScaffold()),
          ),
    };
  }
}

/// 带侧边栏的主界面：原生侧边栏 + 聊天 WebView。
///
/// 抽屉是一层浮在聊天区上的自绘浮层（见文件头），由 [_drawer] 这一个
/// [AnimationController] 驱动：同一根手指拖动时进度连续变化，松手后按
/// 0.5 阈值或甩动速度落到全开 / 全关。
class ShellScaffold extends ConsumerStatefulWidget {
  const ShellScaffold({super.key});

  @override
  ConsumerState<ShellScaffold> createState() => _ShellScaffoldState();
}

class _ShellScaffoldState extends ConsumerState<ShellScaffold>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// 抽屉进度：0 = 全关，1 = 全开。
  late final AnimationController _drawer = AnimationController(
    vsync: this,
    duration: kDrawerMotion,
  );

  /// 「抽屉至少开了一点」。只在 0 ↔ >0 的边沿触发重建（与 dsh-Go 一致），
  /// 拖动过程中的每帧重建交给 [AnimatedBuilder] 完成。
  bool _open = false;

  /// 当前 WebView 是不是停在某个**官方面板**（非聊天）上；`null` = 聊天态。
  ///
  /// B5 的第二层返回：面板打开时返回 = 关面板回聊天，而不是退出应用。
  ///
  /// 为什么用 App 自己记而不是每次读 DOM：`PopScope.canPop` 是**同步**的，
  /// 而「面板开没开」要 `runJavaScriptReturningResult` 才知道。DOM 侧的
  /// `[data-global-panel]`（`AppFrame.tsx:48`）仍然是权威来源 —— 见
  /// [_probePanelOpen]，只在面板打开成功、以及每次收抽屉时用它校正本地标记。
  String? _openPanelId;

  /// 「当前有没有一个官方设置宿主页在栈上」。
  ///
  /// 关键竞态：`_enterOfficialSettings` 用 `pushAndRemoveUntil` 把设置路由弹掉；
  /// 被摘掉的路由 future 会立刻完成，`_runSettingsFlow` 于是继续往下跑 —— 那时
  /// 宿主页还在 `loading`（场景还没置位），若照旧判断「不在场景里」就会去
  /// `close()` 官方面板，把 `activeId` 清掉，随后 `enter` 全乱。
  ///
  /// 所以用这个在**推路由之前**就置位的标记：设置流程的收尾看到它为 true 就
  /// 什么都不做（真正退出流程由宿主页返回后重新推回来的设置页负责）。
  bool _officialHostActive = false;

  /// 设置路由栈的世代号。
  ///
  /// 官方分区返回时会重推一遍「一级页（→ 第三方插件页）」，也就又起了一次
  /// [_runSettingsFlow]；旧的 flow 若因路由被 `pushAndRemoveUntil` 摘除而晚一点
  /// 收尾，绝不能拿旧结论去 `close()` 官方面板（那会清 `activeId`）。所以每次
  /// 起新 flow 就把世代号 +1，旧 flow 醒来发现不是自己那一代就直接退出。
  int _settingsFlowGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _drawer.addListener(() {
      final bool open = _drawer.value > 0;
      if (open != _open) setState(() => _open = open);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _drawer.dispose();
    super.dispose();
  }

  /// 0.2.4 阶段 A：喂前后台状态给通知投递决策。
  /// 前台（resumed/inactive）不弹系统通知，后台（paused/hidden）才弹。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bool foreground = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (ref.read(appForegroundProvider) != foreground) {
      ref.read(appForegroundProvider.notifier).state = foreground;
    }
  }

  /// 当前抽屉宽度。拖动手势的回调里现算，避免闭包捕获到旋转前的旧值。
  double get _width => drawerWidthFor(context);

  /// 把一段「改 provider / 推路由 / setState」的副作用**推迟到本轮构建之后**。
  ///
  /// ## 为什么监听回调里不能直接改 provider
  ///
  /// `ref.listen` 的回调在 Riverpod **flush** 时同步执行，而 flush 可能落在
  /// Flutter 的 `SchedulerPhase.persistentCallbacks`（= widget 树构建 / 布局）里。
  /// 那时改 provider 会被 `ProviderScope._debugCanModifyProviders` 抛
  /// 「Tried to modify a provider while the widget tree was building」：
  /// debug 包硬中断，release 包断言被编掉但时序已错。
  ///
  /// 0.1.11 真机就是被这条断言打断的（先命中的是 `ConnectionStateNotifier`，
  /// 修在 `app_connection.dart` 的 `_apply`；本文件同一类调用点一并改掉）。
  /// 推路由同理 —— 构建期 `Navigator.push` 会抛
  /// 「setState() or markNeedsBuild() called during build」。
  ///
  /// `Future.microtask` 在当前事件循环末尾、下一帧之前执行，所以用户感知的
  /// 时机基本不变（不会多等一帧）。
  void _defer(VoidCallback action) {
    Future<void>.microtask(() {
      if (!mounted) return;
      action();
    });
  }

  void _openDrawer() {
    FocusManager.instance.primaryFocus?.unfocus();
    _drawer.animateTo(1, duration: kDrawerMotion, curve: kDrawerCurve);
  }

  /// 收回抽屉。**250ms**（[kDrawerMotion]），已关时是空操作。
  ///
  /// 侧边栏里所有「跳转类」点击最终都走到这里：
  /// - 点会话 / 新建会话 → `activeSessionProvider` 变化 → [build] 里的 `ref.listen`；
  /// - 点设置 → [onSettingsTap]；
  /// - 点工具区面板 → [onPanelTap]。
  void _closeDrawer() {
    if (_drawer.value == 0) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _drawer.animateBack(0, duration: kDrawerMotion, curve: kDrawerCurve);
  }

  void _onDragStart() {
    _drawer.stop();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// [opening]：朝「全开」方向移动的像素数。
  void _onDragDelta(double opening) {
    final double width = _width;
    if (width <= 0) return;
    _drawer.value = (_drawer.value + opening / width).clamp(0.0, 1.0);
  }

  /// [velocity]：朝「全开」方向的速度（像素/秒）。
  void _onDragEnd(double velocity) {
    if (_drawer.isDismissed && velocity <= 0) return;
    if (velocity.abs() >= kMinFlingVelocity) {
      if (velocity > 0) {
        _openDrawer();
      } else {
        _closeDrawer();
      }
      return;
    }
    // 半程阈值 0.5，与 dsh-Go 一致。
    if (_drawer.value >= 0.5) {
      _openDrawer();
    } else {
      _closeDrawer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final double width = _width;

    // 侧边栏点会话 → 聊天层切会话。listen 必须在 build 顶层无条件调用（Riverpod 契约）。
    // 同一条监听兼「选完即关」：跳转类点击一定会改 activeSessionProvider，抽屉跟着收。
    ref.listen<String?>(activeSessionProvider, (String? previous, String? next) {
      // 值就地捕获：microtask 里不再 `ref.read`（那时 provider 可能已重建）。
      final bool changed = next != previous;
      // 0.2.2：从某会话切走时，本地先把它标记为「已投入使用」（清 blank），
      // 照官方 manager.ts:85 的 engaged 语义——否则「新会话发消息→回复期间
      // 切走→Host 还没推 blank=false」时，会话会被 blank 规则从侧栏抹掉。
      final String? leaving = changed ? previous : null;
      if (leaving != null && leaving.isNotEmpty) {
        ref.read(sessionRepositoryProvider).markEngaged(leaving);
      }
      _defer(() {
        ref.read(chatSessionProvider.notifier).state = next;
        if (changed) {
          // 点了会话 = 回聊天；面板标记随之作废（B5）。
          if (_openPanelId != null) setState(() => _openPanelId = null);
          _closeDrawer();
        }
      });
    });

    // B4：空会话离开即丢弃（官方行为）。`api-session/removed` 会让
    // `watchWorkspaces()` 把会话从树里摘掉；此时必须把 `activeSessionProvider`
    // 置 null，否则后续 `switchTo` 会指向一个不存在的 id（永远切不过去）。
    ref.listen<AsyncValue<List<WorkspaceSummary>>>(workspacesProvider, (
      AsyncValue<List<WorkspaceSummary>>? previous,
      AsyncValue<List<WorkspaceSummary>> next,
    ) {
      final tree = next.value;
      if (tree == null) return;
      final String? active = ref.read(activeSessionProvider);
      if (active == null || active.isEmpty) return;
      final bool exists = tree.any(
        (WorkspaceSummary workspace) =>
            workspace.sessions.any((session) => session.id == active),
      );
      if (!exists) {
        // 这里要写两个 provider（+ setState）：同样推迟到 build 之后。
        _defer(() {
          ref.read(activeSessionProvider.notifier).state = null;
          ref.read(chatSessionProvider.notifier).state = null;
          if (_openPanelId != null) setState(() => _openPanelId = null);
        });
      }
    });

    // 一级页 / 第三方插件页点某个官方分区 → 这里统一执行「关路由 → 开面板 → 盖页头」。
    // 请求走 provider（单向、只增），页头与设置页都不需要拿到壳层实例。
    ref.listen<OfficialSettingsOpenRequest?>(officialSettingsOpenRequestProvider, (
      OfficialSettingsOpenRequest? previous,
      OfficialSettingsOpenRequest? next,
    ) {
      if (next == null) return;
      // `_enterOfficialSettings` 的第一件事就是
      // `officialSettingsOpenRequestProvider.notifier.clear()`（改 provider）
      // 外加 `Navigator.pushAndRemoveUntil`（推路由）——两者都不能在构建期做。
      _defer(() => unawaited(_enterOfficialSettings(next)));
    });

    // 切主机 / 重连：controller 一换，旧 WebView 连同官方面板一起消失，
    // 场景与本地面板标记就地作废（新桥的 `panelMounted` 本来就是 false，
    // 真正退出流程时 `close()` 会安全地空跑）。
    ref.listen<WebViewController?>(chatControllerProvider, (
      WebViewController? previous,
      WebViewController? next,
    ) {
      if (identical(previous, next)) return;
      final bridge = ref.read(officialSettingsBridgeProvider);
      _defer(() {
        ref.read(officialSettingsSceneProvider.notifier).leave();
        bridge?.resetLocalState();
        if (_openPanelId != null) setState(() => _openPanelId = null);
      });
    });

    // 原生页头「‹ 返回」不改导航，只发一个请求计数（与系统返回同一出口）。
    //
    // 0.1.11 起官方设置场景的原生页头由宿主页自己的 [OfficialSettingsHostHeader]
    // 提供（盖在 [ChatPage] 那条同规格页头之上），返回由宿主页接管；这里保留
    // 老通道只是为了万一还有入口在用，宿主页在栈上时直接跳过，避免重复重推。
    ref.listen<int>(officialSettingsExitRequestProvider, (int? previous, int next) {
      if (_officialHostActive) {
        diag('shell.back', 'exit request ignored (host page owns back)');
        return;
      }
      // `_leaveOfficialSettings` 会 `scene.leave()`（改 provider）并重推路由。
      _defer(() => unawaited(_leaveOfficialSettings()));
    });

    // ── B5 三层返回（0.1.9 起变四层）─────────────────────────────────────
    // ① 抽屉开着            → 收抽屉（不退出）；
    // ② 官方设置场景        → 隐藏官方面板 + 撤原生页头 + 回上一级（不退出）；
    // ③ WebView 在面板态     → 关面板回聊天（不退出）；
    // ④ 都不是              → 放行，退出应用。
    //
    // `canPop` 必须同步，所以用本地标记而不是现读 DOM：
    // `_openPanelId` / `_officialSettingsContext` 都由「动作成功时写入、
    // DOM 校正 / 场景变化时清掉」。
    final bool drawerOpen = _open;
    // 场景 provider 是同步状态：`ref.watch` 进来即可直接喂给 `canPop`。
    final OfficialSettingsScene? officialScene = ref.watch(officialSettingsSceneProvider);
    final bool official = officialScene != null;
    final bool panelOpen = _openPanelId != null;
    return PopScope(
      // 0.2.2：始终拦截系统返回——前三照旧处理，第④层改弹确认，不再直接退桌面。
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (didPop) return;
        // D1：四层返回每次命中都打出来（真机「返回键退错层」全靠这条定位）。
        if (drawerOpen) {
          diag('shell.back', 'layer 1: close drawer');
          _closeDrawer();
          return;
        }
        if (official) {
          // 第②层：**隐藏而非关闭**（close() 会清 activeId，见桥的文件头）。
          diag('shell.back', 'layer 2: leave official settings');
          unawaited(_leaveOfficialSettings());
          return;
        }
        if (panelOpen) {
          diag('shell.back', 'layer 3: close web panel', _openPanelId);
          unawaited(_closePanel());
          return;
        }
        // 第④层：抽屉 / 官方设置 / 面板都没开 → 用户想退桌面，先弹确认。
        diag('shell.back', 'layer 4: confirm exit');
        unawaited(_confirmExit());
      },
      child: SnackBarTheme(
        // U4：全 App 白底黑字（本壳层覆盖到的所有 SnackBar）。
        data: kDswSnackBarTheme,
        // P2：`Scaffold` 之上、`Scaffold` 之下（= WebView 平台视图首帧前、
        // 抽屉浮层之外的空白）再兜一层 bgPrimary。`Scaffold.backgroundColor`
        // 保持令牌色不变，这里只是把「body 之外」也铺满。
        child: ColoredBox(
          color: t.bgPrimary,
          child: Scaffold(
            backgroundColor: t.bgPrimary,
            body: RawGestureDetector(
              // translucent：只加入命中链，不吃掉本该给聊天页的点击。
              // 包住整列聊天区，空白处也能拖；真正的范围筛选在识别器里按 40% 判定。
              behavior: HitTestBehavior.translucent,
              gestures: <Type, GestureRecognizerFactory>{
                DrawerDragRecognizer:
                    GestureRecognizerFactoryWithHandlers<DrawerDragRecognizer>(
                      () => DrawerDragRecognizer(
                        isOpen: () => _drawer.value > 0,
                        openZoneWidth: drawerEdgeDragWidthFor(context),
                        onStart: _onDragStart,
                        onDelta: _onDragDelta,
                        onEnd: _onDragEnd,
                        debugOwner: this,
                      ),
                      (DrawerDragRecognizer recognizer) {
                        // 识别器在 RawGestureDetector 里跨帧复用，只有这里能更新旋转后的触发区。
                        recognizer.openZoneWidth = drawerEdgeDragWidthFor(context);
                      },
                    ),
              },
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  const ChatPage(),
                  _buildDrawerLayer(context, t, width),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 抽屉浮层：遮罩 + 抽屉本体。
  ///
  /// 布局只改 [Transform]（paint-only）：每帧改 `Positioned.left` 会让 Stack 和
  /// 整块抽屉重新布局，拖动时白白多一层成本（dsh-Go 的同一取舍）。
  ///
  /// ## B2 修复：遮罩必须跟着抽屉走
  ///
  /// 旧实现把遮罩 `Positioned(left: width)` 固定成「抽屉终态右缘」，抽屉在
  /// `progress < 1` 时还被 `Transform.translate` 往左推了 `(1-progress) * width`，
  /// 于是遮罩的左边界停在抽屉最终会到达的位置 → 视觉上就是「明暗线固定在侧边栏
  /// 最后打开的位置，不跟随抽屉」。而且遮罩的 `alpha` 用的是 `progress`，
  /// 明暗交界始终不动，只有整体深浅在变。
  ///
  /// 修法：遮罩左边界改成 `width * progress`，与抽屉右缘 `width * progress` 同源
  /// ── 抽屉右缘 = `left(0) + translateX((progress-1)*width) + width = width*progress`。
  /// 遮罩同时用同一个 progress 做透明度，于是拖动时明暗线严丝合缝贴着抽屉边缘。
  ///
  /// 遮罩宽度不需要显式给：`right: 0` + `left` 已经让它随边界变化而伸缩，
  /// 且始终只覆盖抽屉右侧（决策：可见聊天区保持能看见、能点）。
  ///
  /// ## U1：左边界再让出 [kDrawerRadius]（明暗线适配 R 角）
  ///
  /// 抽屉右缘是**圆角**，遮罩是**直边**。右缘的圆角由抽屉自己的 `Material` 裁掉，
  /// 圆角外侧（右上/右下那两块 28×28 的方角区域）是透明的 —— 那里露出的是
  /// **抽屉下面一层**。若遮罩左边界严格等于 `width * progress`，这些方角就会
  /// 露出未压暗的聊天页，视觉上像「明暗线在圆角处漏了一个直角」。
  ///
  /// 修法（照 dsh-Go 的结论：`home_shell.dart` 的 `_DrawerOverlay` 用
  /// `Positioned.fill` 的全屏 scrim + 上层圆角面板，让圆角区域**露出 scrim**
  /// 而不是露出页面）：遮罩左边界左移 [kDrawerRadius]，从圆角起始处开始铺。
  /// 多出来的 28dp 落在抽屉本体下面 —— 抽屉在 Stack 里排在遮罩之后（后绘制
  /// 在上），所以那一段被抽屉完全盖住，只有透明圆角区真正吃到遮罩。
  ///
  /// 命中测试同理：那块重叠区由后绘制的抽屉先接住，点它仍然是「点抽屉内容」，
  /// 不会被遮罩的 `onTap` 误当成「点遮罩 = 收抽屉」。
  Widget _buildDrawerLayer(BuildContext context, DswTokens t, double width) {
    return AnimatedBuilder(
      animation: _drawer,
      builder: (BuildContext context, Widget? _) {
        final double progress = _drawer.value;
        final Color scrim = Theme.of(context).colorScheme.scrim;
        // 抽屉右缘 = width × progress（见上方推导）。遮罩左边界与它同源，
        // 再往左让出圆角半径，让圆角处露出的是遮罩而不是未压暗的聊天页（U1）。
        final double edge = width * progress - kDrawerRadius;
        return IgnorePointer(
          ignoring: progress == 0,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // 遮罩只铺**抽屉右侧**（随抽屉移动的那条明暗线）。
              Positioned(
                left: edge,
                top: 0,
                right: 0,
                bottom: 0,
                child: GestureDetector(
                  // 点击遮罩 = 收抽屉；`behavior: opaque` 让整块区域可点。
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeDrawer,
                  child: ColoredBox(
                    key: kDrawerMaskKey,
                    color: scrim.withValues(alpha: scrim.a * progress),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: width,
                child: Transform.translate(
                  offset: Offset((progress - 1) * width, 0),
                  child: Visibility(
                    visible: progress > 0,
                    // 收起时保留侧栏状态（滚动位置），拖动过程中也不会重建。
                    maintainState: true,
                    child: Drawer(
                      width: width,
                      backgroundColor: Colors.transparent,
                      // ── U1 根因 ───────────────────────────────────────────────
                      // 旧值 `RoundedRectangleBorder()` 是**半径 0** 的显式 shape，
                      // 不是「无 shape」。`Drawer.build`（flutter/lib/src/material/
                      // drawer.dart:265 `effectiveShape`、`:283` `shape: effectiveShape`）
                      // 把它原样交给 `Material(shape: …)`；而 `Material.build`
                      // （material.dart:498-500）在 `borderRadius` 与 `shape` 之间
                      // 二选一，然后 `_MaterialInterior` → `PhysicalShape(clipBehavior:)`
                      // 按该 shape 硬裁。于是 `DshSidebar` 那层半径为 28 的
                      // `Material(borderRadius:)` 被外层这一圈**零圆角**裁平，
                      // 大 R 角整块消失。
                      //
                      // 这里必须传与 `DshSidebar` **同一个形状**：右侧两个角 28，
                      // 左侧直角（贴屏幕边）。
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.horizontal(
                          right: Radius.circular(kDrawerRadius),
                        ),
                      ),
                      child: DshSidebar(
                        // 宽度与抽屉同源（78% 屏宽），不再让侧栏自己 clamp 出 280。
                        width: width,
                        radius: kDrawerRadius,
                        logo: FishLogo(height: kBrandMarkHeight, color: t.textPrimary),
                        onSettingsTap: () => _openSettings(context),
                        // 决策 #1：品牌行右侧「收起面板」= 关抽屉。
                        onCloseTap: _closeDrawer,
                        // 决策 #5：工具区 5 个入口 → 注入 WebView 打开官方面板。
                        onPanelTap: _openPanel,
                        // B1：新建会话 = 点官方侧栏的「新会话」按钮，官方自己切。
                        onNewSession: _startNewSession,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 打开设置（一级页）。
  ///
  /// 若当前正停在官方设置场景（用户从一级页点了分区、又从抽屉点回「设置」），
  /// 先把场景收掉：**隐藏**面板 + 清场景，再推一级页。否则会出现
  /// 「原生页头还盖着、面板却是隐藏的」这种半截状态。
  Future<void> _openSettings(BuildContext context) async {
    await _dropOfficialSceneIfAny();
    if (!mounted) return;
    _closeDrawer(); // 先收抽屉（250ms），再推设置页
    await _runSettingsFlow();
  }

  /// 收掉官方设置场景（不推任何路由）：清场景 + 隐藏面板。
  Future<void> _dropOfficialSceneIfAny() async {
    if (ref.read(officialSettingsSceneProvider) == null) return;
    final bridge = ref.read(officialSettingsBridgeProvider);
    ref.read(officialSettingsSceneProvider.notifier).leave();
    if (bridge != null) {
      await bridge.hide();
      // F5 补充：工具区面板切换前也清一遍残留浮层。
      await bridge.cleanupOverlays();
    }
  }

  /// 把「设置路由栈」推上去并等它整栈退干净，再决定要不要 `close()` 官方面板。
  ///
  /// 两条进入路径共用（侧栏「设置」/ 从官方分区返回一级页），返回判断只有一份：
  ///
  /// - `_officialHostActive`：这栈是被「点某个官方分区」换成宿主页的 ——
  ///   那是**进场景**，不是退流程，什么都别关（宿主页自己会接管面板）；
  /// - 场景还活着：同理；
  /// - 其余情况 = 用户真的退出了设置流程 → `close()` 官方面板
  ///   （`shell-store.ts:21` 会清 `activeId`，这是唯一该清的地方）。
  ///
  /// [withThirdParty] 为 true 时，一级页上面再压一层「第三方插件」页
  /// （从某个插件分区返回时恢复到「一级页 → 第三方插件页」的栈）。
  Future<void> _runSettingsFlow({bool withThirdParty = false}) async {
    final int generation = ++_settingsFlowGeneration;
    final NavigatorState navigator = Navigator.of(context);
    final Future<void> pushed = navigator.push<void>(
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    );
    if (withThirdParty) {
      await navigator.push<void>(
        MaterialPageRoute<void>(builder: (_) => const ThirdPartyPluginsPage()),
      );
    }
    await pushed;
    if (!mounted) return;
    if (generation != _settingsFlowGeneration) {
      diag('shell.settingsFlow', 'stale generation', '$generation -> $_settingsFlowGeneration');
      return;
    }
    if (_officialHostActive) {
      // 设置路由被 `_enterOfficialSettings` 换成了宿主页：这里不是退出流程。
      diag('shell.settingsFlow', 'replaced by host page (not an exit)');
      return;
    }
    if (ref.read(officialSettingsSceneProvider) != null) return;
    await _closeOfficialSettings();
  }

  // ── 官方设置场景（视觉欺骗）─────────────────────────────────────────────

  /// 进入某个官方分区：**先推原生宿主页，再由它把设置路由换掉、打开面板**。
  ///
  /// 方案 C（0.1.11）的时序：
  /// 1. 清掉请求（同一个分区要能再触发一次）；
  /// 2. `pushAndRemoveUntil(officialSettingsHostRoute(request), (r) => r.isFirst)`：
  ///    宿主页是**透明**路由（`opaque: false`），被摘掉的设置页 / 第三方插件页
  ///    在转场结束（0ms）后 dispose —— 于是 WebView 重新成为可见的下层，
  ///    Chromium 的可见性节流解除；
  /// 3. 宿主页自己等几帧后 `bridge.enter(label)`，期间内容区铺不透明底色 + 转圈；
  /// 4. 成功 → 内容区透明露出面板 + 写场景；失败 → 页内提示 + 重试。
  ///
  /// 旧实现（0.1.10 及以前）是「设置页还盖着就 `enter()`」，在真机上被 WebView
  /// 节流（fps 1.28 / 单帧 2.8s）拖到 `panelNotMounted`。详见
  /// `lib/shell/official_settings_host_page.dart` 文件头。
  Future<void> _enterOfficialSettings(OfficialSettingsOpenRequest request) async {
    ref.read(officialSettingsOpenRequestProvider.notifier).clear();
    // D1：请求进来的第一手证据（哪个分区、回哪一层）。
    diag(
      'shell.enterOfficial',
      'request',
      'label=${request.sectionLabel} id=${request.sectionId} '
          'returnTo=${request.returnTo.name} bridge=${ref.read(officialSettingsBridgeProvider) != null}',
    );
    final NavigatorState? navigator = Navigator.maybeOf(context);
    if (navigator == null) return;

    _officialHostActive = true;
    // 宿主页 pop 出来的 `true` = 「回到设置流程」；`false` = 「整个流程作废」
    // （换主机 / 重连把 controller 换掉了），此时不重推任何设置页。
    final bool? backToSettings = await navigator.pushAndRemoveUntil<bool>(
      officialSettingsHostRoute(request),
      (Route<Object?> route) => route.isFirst,
    );
    _officialHostActive = false;
    if (!mounted) return;
    diag('shell.enterOfficial', 'host page popped', 'backToSettings=$backToSettings');
    if (backToSettings != true) return;
    // 返回：按 returnTo 把设置路由推回来（一级页 / 一级页 + 第三方插件页）。
    switch (request.returnTo) {
      case OfficialSettingsReturnTo.first:
        await _runSettingsFlow();
      case OfficialSettingsReturnTo.thirdParty:
        await _runSettingsFlow(withThirdParty: true);
    }
  }

  /// F5：统一提示入口（底部弹层，单按钮「确认」）。
  ///
  /// 全壳层的「打不开」类提示都走这里 —— 与「退出主机登录」同一个弹层样式，
  /// 且受 `dsh_bottom_sheet.dart` 的单例守卫保护（同一时刻只弹一个）。
  Future<void> _notice(String title, String message) async {
    if (!mounted) return;
    await showDshNoticeSheet(context, title: title, description: message);
  }

  /// 0.2.2：系统返回手势想退桌面时，先弹底部弹层确认（取消 / 退出）。
  /// 走统一的 [showDshBottomSheet] 单例守卫，同一时刻只弹一个；用户取消则
  /// 什么都不做（PopScope.canPop=false 已挡住退出），确认才调 SystemNavigator.pop()。
  Future<void> _confirmExit() async {
    if (!mounted) return;
    final bool? confirmed = await showDshBottomSheet(
      context,
      title: kExitAppTitle,
      description: kExitAppMessage,
      barrierLabel: '关闭$kExitAppTitle确认',
      actions: const [
        DshSheetAction(label: kExitAppCancel, value: false),
        DshSheetAction(label: kExitAppConfirm, value: true, isConfirm: true),
      ],
    );
    if (confirmed != true) return;
    diag('shell.back', 'exit confirmed');
    await SystemNavigator.pop();
  }

  /// 离开官方设置场景（系统返回 / 原生页头返回）。
  ///
  /// **隐藏而非关闭**：只 `visibility:hidden`，保留官方 store 的 `open` /
  /// `activeId`（`close()` 会把 `activeId` 清成 undefined，见
  /// `shell-store.ts:21`），所以再点别的分区只 `select(id)`，零重载。
  ///
  /// 然后按 `returnTo` 把设置路由推回去：
  /// - [OfficialSettingsReturnTo.first] → 一级页 [SettingsPage]；
  /// - [OfficialSettingsReturnTo.thirdParty] → 第三方插件二级页。
  Future<void> _leaveOfficialSettings() async {
    final OfficialSettingsScene? scene = ref.read(officialSettingsSceneProvider);
    diag('shell.leaveOfficial', 'returnTo', scene?.returnTo.name ?? 'null(scene is null)');
    if (scene == null) return;
    final bridge = ref.read(officialSettingsBridgeProvider);
    ref.read(officialSettingsSceneProvider.notifier).leave();
    if (bridge != null) {
      await bridge.hide();
      // F5 补充：离开官方设置场景后，WebView 里不能残留任何官方浮层
      // （历史上误点出来的子智能体列表会一直跟着聊天页）。独立兜底，
      // 与选择器修复是两件事。
      await bridge.cleanupOverlays();
    }
    if (!mounted) return;
    diag('shell.leaveOfficial', 're-push settings routes', scene.returnTo.name);
    switch (scene.returnTo) {
      case OfficialSettingsReturnTo.first:
        await _runSettingsFlow();
      case OfficialSettingsReturnTo.thirdParty:
        // 一级页垫在下面、第三方插件页压在上面：返回时自然回到一级页，
        // 与「一级页 → 第三方插件页」正常点击路径的返回栈一致。
        await _runSettingsFlow(withThirdParty: true);
    }
  }

  /// 真正退出设置流程（从一级页再返回 / 切主机）：关闭面板，恢复官方聊天态。
  ///
  /// 只有这里和 [_closePanel] 会调 `close()`。
  Future<void> _closeOfficialSettings() async {
    final bridge = ref.read(officialSettingsBridgeProvider);
    ref.read(officialSettingsSceneProvider.notifier).leave();
    if (bridge != null) {
      await bridge.close();
      // F5 补充：真正退出设置流程时同样清一遍浮层（幂等）。
      await bridge.cleanupOverlays();
    }
  }

  /// 工具区面板入口（决策 #5 / B3 / F2）：直接注入 JS 点官方面板按钮。
  ///
  /// ## F2（0.1.5 真机反馈）：不再先查注册表
  ///
  /// U3 曾用 `sidebarPanelsProvider` 判断「装了没有」，真机上「装了却提示未安装」
  /// —— 因为该表只从 `session/list` + boot 图 / 桥接推，读不到可选插件注册的
  /// `sidebar.panellist`（dshmarket 的侧栏行还是**用户 opt-in**，默认根本不在
  /// DOM 里）。用户决策：**不判定，直接跳转，失败再提示**。
  ///
  /// 于是这里只做一件事：把 [buildPanelOpenScript] 的执行结果当成「点到了吗」，
  /// `false` 才提示失败。**无论成功与否都收抽屉**（它是跳转类点击）。
  Future<void> _openPanel(SidebarPanelEntry entry) async {
    _closeDrawer();
    // 工具区面板与官方设置面板是两个不同的浮层：进工具区前先把设置场景收掉，
    // 避免「页头还盖着、后面开着别的面板」的错位。
    await _dropOfficialSceneIfAny();
    if (!mounted) return;
    final controller = ref.read(chatControllerProvider);
    if (controller == null) {
      await _notice(kPanelOpenNotReadyTitle, '聊天页还没准备好，无法打开「${entry.label}」');
      return;
    }
    try {
      final Object result = await controller.runJavaScriptReturningResult(
        buildPanelOpenScript(entry.id, label: entry.label),
      );
      if (!mounted) return;
      if (!_jsTruthy(result)) {
        await _notice(kPanelOpenFailedTitle, '「${entry.label}」未能打开，请确认已在 DSH 中安装并启用该插件');
        return;
      }
      // B5：记下「现在在面板态」，返回键的第二层才有得判。
      setState(() => _openPanelId = entry.id);
      // DOM 侧校正：官方 `data-global-panel` 是权威（AppFrame.tsx:48）。
      unawaited(_syncPanelStateFromDom());
    } on Object {
      if (!mounted) return;
      await _notice(kPanelOpenFailedTitle, '「${entry.label}」未能打开，请确认已在 DSH 中安装并启用该插件');
    }
  }

  /// B5 第二层：关面板回聊天。
  ///
  /// 官方没有「关面板」按钮（见 `lib/shell/panel_scripts.dart` 的出处说明），
  /// 但点一下会话行会走 `openSession()` → `replaceMain(..., 'reveal')` →
  /// `selectPanel(null)`，等价于关闭面板。
  Future<void> _closePanel() async {
    final controller = ref.read(chatControllerProvider);
    if (controller != null) {
      try {
        await controller.runJavaScriptReturningResult(kClosePanelJs);
      } on Object {
        // 页面还没就绪：本地标记照样清掉，别把返回键卡死。
      }
    }
    if (!mounted) return;
    if (_openPanelId != null) setState(() => _openPanelId = null);
  }

  /// 用官方 DOM 校正「面板是否打开」（`[data-global-panel]`）。
  Future<void> _syncPanelStateFromDom() async {
    final controller = ref.read(chatControllerProvider);
    if (controller == null) return;
    bool open;
    try {
      open = _jsTruthy(await controller.runJavaScriptReturningResult(kPanelOpenProbeJs));
    } on Object {
      return;
    }
    if (!mounted) return;
    if (!open && _openPanelId != null) {
      setState(() => _openPanelId = null);
    }
  }

  /// 新建会话（B1）：交给 [newSessionStarterProvider] 点官方「新会话」按钮。
  ///
  /// 不在这里收抽屉：成功时 `activeSessionProvider` 会变，`ref.listen` 统一收。
  Future<String?> _startNewSession() async {
    final starter = ref.read(newSessionStarterProvider);
    if (starter == null) return null;
    return starter();
  }
}

/// 无主机时的引导页。
class OnboardingPlaceholder extends ConsumerWidget {
  const OnboardingPlaceholder({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    return Scaffold(
      backgroundColor: t.bgPrimary,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FishLogo(height: 48, color: t.textPrimary),
            const SizedBox(height: 16),
            Text('DS Harness R', style: TextStyle(color: t.textPrimary, fontSize: 20)),
            const SizedBox(height: 8),
            Text('添加一台远程主机开始使用', style: TextStyle(color: t.textSecondary)),
            const SizedBox(height: 24),
            FilledButton(
              // P1（真机反馈「按钮太小」）：默认 40dp 的 FilledButton 放到
              // 50dp 高、左右 32 的内边距，字也上一档到 fontSizeM。
              // 尺寸集中在下面三个常量里，测试直接断言渲染高度 ≥ 48。
              style: FilledButton.styleFrom(
                minimumSize: const Size(kOnboardingCtaMinWidth, kOnboardingCtaMinHeight),
                padding: const EdgeInsets.symmetric(
                  horizontal: kOnboardingCtaPaddingX,
                  vertical: kOnboardingCtaPaddingY,
                ),
                textStyle: const TextStyle(
                  fontSize: DswTokens.fontSizeM,
                  fontWeight: DswTokens.weightMedium,
                ),
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HostsPage()),
              ),
              child: const Text('添加主机'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Scaffold(
      backgroundColor: t.bgPrimary,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(text, style: TextStyle(color: t.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _ConnectionFailedView extends ConsumerWidget {
  const _ConnectionFailedView({required this.host, required this.error});
  final HostProfile host;
  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.dsw;
    return Scaffold(
      backgroundColor: t.bgPrimary,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('无法连接到 ${host.name}', style: TextStyle(color: t.textPrimary, fontSize: 16)),
              const SizedBox(height: 8),
              Text(
                error.toString(),
                style: TextStyle(color: t.textSecondary, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const HostsPage()),
                    ),
                    child: const Text('更换主机'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () => ref.read(connectionStateProvider.notifier).reconnect(),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 把 `runJavaScriptReturningResult` 的返回值归一成「脚本返回了 true 吗」。
///
/// 安卓走 `evaluateJavascript`：bool 给 bool、字符串给带引号的字符串、
/// 其余给 num。`_asInt` 在 `session_switcher.dart` 里是私有的，这里只判真假。
bool _jsTruthy(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final String trimmed = value.trim().replaceAll('"', '');
    return trimmed == 'true' || trimmed == '1';
  }
  return false;
}
