/// 官方设置面板的**原生宿主二级页**（方案 C：先进页转圈，面板就绪后展示）。
///
/// ## 为什么不再「设置页还盖着时就 enter」
///
/// 0.1.10 真机：点「通用设置」→ JS 返回 1（按钮点到了）→ 3 秒内面板没出现 →
/// `panelNotMounted`。adb logcat 同期显示 WebView 的 SurfaceView **fps 1.28、
/// 单帧 2.8s**：
///
/// > Flutter 的**不透明**路由（设置一级页 `SettingsPage`）盖住 WebView 时，
/// > Chromium 会判定平台视图不可见、把渲染 / `requestAnimationFrame` 节流到几乎静止；
/// > 官方面板的 React 重渲染因此排不上队，`_pollUntil` 3s 内等不到
/// > `[data-shortcut-modal="settings"]` 挂上 DOM。
///
/// 旧实现（`app_shell.dart` 0.1.10 之前）正是「设置页还没弹掉就 `bridge.enter()`」，
/// 必然撞上这层节流。
///
/// ## 方案 C 的时序
///
/// ```text
/// 点一级页某分区
///   → app_shell: pushAndRemoveUntil(HostPage, (r) => r.isFirst)
///        （栈从 [Shell, SettingsPage, (ThirdPartyPage)] 变成 [Shell, HostPage]；
///          HostPage 是 opaque:false 的透明路由，Shell 里的 WebView 重新可见）
///   → HostPage 等若干帧（让 WebView 恢复出帧、节流解除）
///   → bridge.enter(label)（3s 轮询由桥内部控制，外层再兜 8s）
///        loading：内容区铺满 [DswTokens.bgLayer2] + 居中转圈（**不透明**，
///                 用户绝不会看到底下的聊天页）
///   → 成功：内容区变透明（`SizedBox.shrink`），露出下层 WebView 里的官方面板
///   → 失败 / 超时：**页内**给「设置面板没有打开」+「重试」（不弹层）
/// ```
///
/// ## 为什么是 `pushAndRemoveUntil` 而不是 `popUntil`
///
/// 需求写的是「`popUntil(route == 自己的 route)`」，但 [Navigator.popUntil] 是
/// **从栈顶往下弹**：自己的路由就是栈顶，predicate 第一下就命中，什么都不会弹。
/// 「保留自己、摘掉自己下面那些」在 Flutter 里只有两个 API：`removeRouteBelow`
/// （一次一层，且要求锚点自己已在栈里，无法判断「下面是 Shell 了」）与
/// `pushAndRemoveUntil`（推入 + 摘掉 predicate 为 false 的下层路由）。
/// 后者语义正好是 [Shell, HostPage]，所以摘除动作放在 `app_shell.dart` 推路由那一处。
///
/// ## 返回链路
///
/// 返回 = **隐藏面板（不 close）+ 清场 + pop 自己**，再由 `app_shell.dart` 按
/// `returnTo` 把一级页 / 第三方插件页重新推回来。`close()` 会清官方 store 的
/// `activeId`（`shell-store.ts:21`），只有「真的退出设置流程」才做。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart' show WebViewController;

import '../chat/chat_page.dart' show chatControllerProvider;
import '../theme/dsw_icons.dart';
import '../theme/dsw_tokens.dart';
import 'diag.dart';
import 'dsw_context.dart';
import 'official_settings_bridge.dart'
    show
        OfficialSettingsBridge,
        OfficialSettingsEnterResult,
        OfficialSettingsOpenFailure,
        OfficialSettingsOpenRequest,
        kOfficialSettingsHeaderHeight,
        kOfficialSettingsTitleSize,
        officialSettingsExitRequestProvider,
        officialSettingsFailureNotice,
        officialSettingsSceneProvider;
import 'official_settings_providers.dart' show officialSettingsBridgeProvider;

// ───────────────────────────────────────────────────────────────────────────
// 常量（测试与调用方共用）
// ───────────────────────────────────────────────────────────────────────────

/// 宿主页内容区的三种状态。
enum OfficialSettingsHostPhase {
  /// 正在打开官方面板（内容区不透明，用户看不到聊天页）。
  loading,

  /// 面板已就绪（内容区透明，露出下层 WebView 里的官方面板）。
  ready,

  /// 打开失败 / 超时（页内给提示 + 重试，不弹层）。
  failed,
}

/// 整个 `enter` 的总超时兜底（桥内部已有 3s 轮询；这里防它整体卡死）。
const Duration kOfficialSettingsHostEnterTimeout = Duration(seconds: 8);

/// 摘掉下层路由后，先等几帧再 `enter`。
///
/// 依据：`pushAndRemoveUntil` 把被摘除的路由**在转场结束后**才 dispose；我们这条
/// 路由的转场是 0ms，所以「下一帧起下层就换成 Shell 的 WebView」。等 3 帧
/// （真机上约 48ms）足以让 Chromium 重新出帧、节流解除，同时用户几乎无感。
const int kOfficialSettingsHostWarmupFrames = 3;

/// 失败态标题（用户指定：页内显示，不弹层）。
const String kOfficialSettingsHostFailedTitle = '设置面板没有打开';

/// 失败态重试按钮文案。
const String kOfficialSettingsHostRetryLabel = '重试';

/// 加载层（不透明）的 key：测试断言底色 / 覆盖范围用。
const Key kOfficialSettingsHostLoadingKey = ValueKey<String>('officialSettingsHostLoading');

/// 就绪态（透明占位）的 key。
const Key kOfficialSettingsHostReadyKey = ValueKey<String>('officialSettingsHostReady');

/// 失败态的 key。
const Key kOfficialSettingsHostFailedKey = ValueKey<String>('officialSettingsHostFailed');

/// 失败态「重试」按钮的 key。
const Key kOfficialSettingsHostRetryKey = ValueKey<String>('officialSettingsHostRetry');

/// 失败态说明文字的字号（13 / textSecondary）。
const double kOfficialSettingsHostNoticeSize = DswTokens.fontSizeXs;

/// 失败态标题字号（16 / textPrimary）。
const double kOfficialSettingsHostTitleSize = DswTokens.fontSizeM;

/// 宿主页路由：**透明**（`opaque: false`）+ 零转场。
///
/// 为什么不用 `MaterialPageRoute`：它的构造函数里 `assert(opaque)`，且
/// `opaque` 是 `PageRoute` 的 `=> true` 常量，**没有** 构造参数可以关掉
/// （`material/page.dart:48`）。透明路由只能用 `PageRouteBuilder`。
///
/// 为什么零转场：需求是「点选项 → **立刻**进二级页」。0ms 还顺带保证被摘除的
/// 下层路由（`app_shell.dart` 的 `pushAndRemoveUntil`）在第一帧就进入移除流程，
/// WebView 尽早恢复出帧。
Route<bool> officialSettingsHostRoute(OfficialSettingsOpenRequest request) =>
    _OfficialSettingsHostRoute(request);

/// 宿主页路由本体（`opaque: false` + 零转场 + **不放遮罩**）。
///
/// ## 为什么必须自己写路由类
///
/// [ModalRoute] 会给每条路由铺一层 [ModalBarrier]，而它的手势层是
/// `RawGestureDetector(behavior: HitTestBehavior.opaque)`
/// （`modal_barrier.dart:437` 的 `_ModalBarrierGestureDetector`）——**就算
/// `barrierColor` 是 null、屏幕上看不见，它也照样吃掉所有触摸**。
///
/// 于是光把路由设成 `opaque: false` 还不够：就绪后我们这页内容区是透明的，
/// 用户以为在摸官方面板，实际每一下都被这层隐形遮罩吞了（面板滚不动、点不动）。
/// 需求里「就绪后内容区变透明露出 WebView 面板」隐含「面板必须可交互」，所以
/// 这里把遮罩换成零尺寸占位：不接收指针 = 触摸直接落到下层的 WebView 上。
///
/// 加载 / 失败态的触摸拦截由内容层自己负责（[ColoredBox] 的 render object 就是
/// `HitTestBehavior.opaque`，见 `basic.dart:8394`），不依赖路由遮罩。
class _OfficialSettingsHostRoute extends PageRouteBuilder<bool> {
  _OfficialSettingsHostRoute(this.request)
    : super(
        settings: const RouteSettings(name: 'official-settings-host'),
        opaque: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondary) =>
            OfficialSettingsHostPage(request: request),
      );

  final OfficialSettingsOpenRequest request;

  /// 零接收区域：不挡下层 WebView 的触摸（见类注释）。
  @override
  Widget buildModalBarrier() => const SizedBox.shrink();
}

// ───────────────────────────────────────────────────────────────────────────
// 页面
// ───────────────────────────────────────────────────────────────────────────

/// 官方设置分区（5 个「主机设置」入口 / 第三方插件）的原生宿主页。
///
/// 页面本身不铺任何底色（没有 `Scaffold`，见 [build] 里的注释）；只有**页头**与
/// **加载 / 失败态内容区**是不透明的 [DswTokens.bgLayer2]（= 官方面板背景
/// `--dsw-alias-bg-layer-2`，浅 `#FFFFFF` / 深 `#2C2C2E`）。就绪后内容区留空
/// 且不接收触摸，露出并放行下层 WebView 里的官方面板。
class OfficialSettingsHostPage extends ConsumerStatefulWidget {
  const OfficialSettingsHostPage({super.key, required this.request});

  /// 要打开的分区 + 返回时回哪一层（由一级页 / 第三方插件页发出）。
  final OfficialSettingsOpenRequest request;

  @override
  ConsumerState<OfficialSettingsHostPage> createState() => _OfficialSettingsHostPageState();
}

class _OfficialSettingsHostPageState extends ConsumerState<OfficialSettingsHostPage> {
  OfficialSettingsHostPhase _phase = OfficialSettingsHostPhase.loading;

  /// 失败原因（`_phase == failed` 时非空）。
  OfficialSettingsOpenFailure? _failure;

  /// 「已经在离开」：保证 hide / cleanup / pop 只跑一次，并丢弃迟到的 enter 结果。
  bool _left = false;

  /// 总超时兜底的定时器（离开 / 销毁时**必须**取消，否则 `enter` 永不返回时
  /// 会留下一个挂着的 Timer —— 真机无感，widget 测试会判「Timer 泄漏」）。
  Timer? _enterTimeoutTimer;

  @override
  void initState() {
    super.initState();
    // initState 里拿不到 `ModalRoute` / 不保证 provider 已 attach，推一帧再开始。
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    _enterTimeoutTimer?.cancel();
    _enterTimeoutTimer = null;
    super.dispose();
  }

  // ── 加载流程 ────────────────────────────────────────────────────────────

  /// ① 等下层路由被摘掉、WebView 恢复出帧；② `enter` 官方面板；③ 切 phase。
  Future<void> _start() async {
    diag(
      'officialHost',
      'start',
      'label=${widget.request.sectionLabel} id=${widget.request.sectionId} '
          'returnTo=${widget.request.returnTo.name}',
    );
    await _waitForUnderlayFrames();
    if (!mounted) return;
    diag('officialHost', 'underlay ready', 'frames=$kOfficialSettingsHostWarmupFrames');
    await _enter();
  }

  /// 等若干帧。
  ///
  /// `pushAndRemoveUntil` 把下层（设置一级页 / 第三方插件页）路由的 dispose 排在
  /// 转场结束之后；本页转场是 0ms，所以下面这几帧正好覆盖「下层真的换回 Shell」。
  /// 之后 WebView 不再被不透明路由盖住，Chromium 的可见性节流解除。
  Future<void> _waitForUnderlayFrames() async {
    for (var i = 0; i < kOfficialSettingsHostWarmupFrames; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _left) return;
    }
  }

  /// 调桥打开面板并选到分区，按结果切 phase。
  Future<void> _enter() async {
    if (!mounted || _left) return;
    final bridge = ref.read(officialSettingsBridgeProvider);
    diag('officialHost', 'enter begin', 'bridge=${bridge != null}');
    if (bridge == null) {
      // 没有 controller = 聊天页还没准备好；页内失败态（不再弹层）。
      _fail(OfficialSettingsOpenFailure.noTriggerButton);
      return;
    }

    // 桥内部已有 3s 轮询；这里给整条 enter 再加一道总超时，防止它整体卡死。
    //
    // 用**可取消**的 [Timer] 而不是 `Future.timeout`：后者在 `enter` 永不返回
    // （本页已 pop / 页面销毁）时会留下一个挂着的定时器，真机上不会有事，
    // 但 widget 测试里 `pumpWidget(SizedBox())` 后会被判「Timer 泄漏」。
    final OfficialSettingsEnterResult? result = await _enterWithTimeout(bridge);
    if (!mounted) return;
    diag('officialHost', 'enter result', result ?? 'timeout');

    if (_left) {
      // 加载途中用户已经返回：把可能已打开的面板收回隐藏态（不 close）。
      await bridge.hide();
      await bridge.cleanupOverlays();
      return;
    }

    if (result == null || !result.ok) {
      final OfficialSettingsOpenFailure failure = result?.failure ?? OfficialSettingsOpenFailure.panelNotMounted;
      diag('officialHost', 'enter failed', failure.name);
      _fail(failure);
      return;
    }

    // 成功：场景置位（`ChatPage` 的原生页头 / 壳层的返回判定都读它）。
    ref
        .read(officialSettingsSceneProvider.notifier)
        .enter(
          sectionId: widget.request.sectionId,
          sectionLabel: widget.request.sectionLabel,
          returnTo: widget.request.returnTo,
        );
    setState(() {
      _phase = OfficialSettingsHostPhase.ready;
      _failure = null;
    });
    diag('officialHost', 'phase', _phase.name);
  }

  /// 「`enter` + 总超时」：超时返回 `null`，定时器一定被取消。
  Future<OfficialSettingsEnterResult?> _enterWithTimeout(OfficialSettingsBridge bridge) async {
    final Completer<OfficialSettingsEnterResult?> guard = Completer<OfficialSettingsEnterResult?>();
    _enterTimeoutTimer = Timer(kOfficialSettingsHostEnterTimeout, () {
      if (guard.isCompleted) return;
      diag('officialHost', 'enter timeout', '${kOfficialSettingsHostEnterTimeout.inSeconds}s');
      guard.complete(null);
    });
    try {
      // `Future.any`：先到者胜（enter 正常返回 / 总超时）。
      final Object? first = await Future.any<Object?>(<Future<Object?>>[
        bridge.enter(label: widget.request.sectionLabel),
        guard.future,
      ]);
      return first is OfficialSettingsEnterResult ? first : null;
    } finally {
      _enterTimeoutTimer?.cancel();
      _enterTimeoutTimer = null;
    }
  }

  /// 失败态 + 日志。
  void _fail(OfficialSettingsOpenFailure failure) {
    if (!mounted) return;
    setState(() {
      _phase = OfficialSettingsHostPhase.failed;
      _failure = failure;
    });
    diag('officialHost', 'phase', 'failed(${failure.name})');
  }

  /// 失败态「重试」：**页内**重来一次，不动路由栈。
  Future<void> _retry() async {
    if (_left || _phase == OfficialSettingsHostPhase.loading) return;
    setState(() {
      _phase = OfficialSettingsHostPhase.loading;
      _failure = null;
    });
    diag('officialHost', 'phase', 'retry → loading');
    await _enter();
  }

  // ── 返回 ────────────────────────────────────────────────────────────────

  /// 返回上层：隐藏面板（不 close）+ 清场 + pop 自己。
  ///
  /// [returnToSettings] 为 false 时 pop 出去的结果是 `false`，壳层据此**不再**
  /// 重推设置路由（例如换主机 / 重连把 controller 换掉了，这时整个设置流程都作废）。
  Future<void> _leave({bool returnToSettings = true}) async {
    if (_left) return;
    _left = true;
    _enterTimeoutTimer?.cancel();
    _enterTimeoutTimer = null;
    diag('officialHost', 'leave', 'phase=${_phase.name} returnToSettings=$returnToSettings');
    ref.read(officialSettingsSceneProvider.notifier).leave();
    final bridge = ref.read(officialSettingsBridgeProvider);
    if (bridge != null) {
      // 隐藏而非关闭：保留官方 store 的 open / activeId，下次进来零重载。
      await bridge.hide();
      // F5 补充：离开后 WebView 里不能残留任何官方浮层。
      await bridge.cleanupOverlays();
    }
    diag('officialHost', 'hidden + cleaned');
    if (!mounted) return;
    Navigator.of(context).pop(returnToSettings);
  }

  // ── 渲染 ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final DswTokens t = context.dsw;

    // 换主机 / 重连：controller 一换，官方面板连同 WebView 一起作废，本页直接退场。
    ref.listen<WebViewController?>(chatControllerProvider, (
      WebViewController? previous,
      WebViewController? next,
    ) {
      if (identical(previous, next)) return;
      diag('officialHost', 'controller changed', 'leave (no re-push)');
      unawaited(_leave(returnToSettings: false));
    });

    // 原生页头「‹ 返回」：与系统返回同一条链路。
    //
    // 0.1.11 起页头由本页提供（`OfficialSettingsHostHeader`），所以退出请求也
    // 由本页消费；壳层侧同名监听在宿主页在栈上时会跳过，不会重复走一遍
    // hide / 重推设置页。
    ref.listen<int>(officialSettingsExitRequestProvider, (int? previous, int next) {
      diag('officialHost', 'exit request', 'phase=${_phase.name}');
      unawaited(_leave());
    });

    return PopScope(
      // 返回键由本页自己管：hide + cleanup + pop + 壳层重推 returnTo 页。
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        diag('officialHost', 'back', 'phase=${_phase.name}');
        unawaited(_leave());
      },
      // ## 为什么**没有** `Scaffold`
      //
      // `Scaffold` 的根是一个 `Material`（`scaffold.dart` 的 `Material(color:
      // backgroundColor, …)`），它的 render 层 `_RenderInkFeatures` 参与命中
      // 测试（`material.dart:563`）——**就算背景色是 `Colors.transparent`，
      // 它照样把整屏触摸吃掉**。就绪后我们这页只剩「透明 + 页头」，套着
      // Scaffold 就会变成一块看不见的玻璃板：用户以为在摸官方面板，实际每一下
      // 都被这层吞掉（面板滚不动、点不动）。
      //
      // 所以这里直接返回 `Stack`：ready 态只画页头那 56dp，其余区域**不参与
      // 命中测试**，触摸直接落到下层 WebView。
      //
      // `StackFit.expand` 让内容层 / 页头层拿到整屏约束；ready 态那层是无 child
      // 的 `SizedBox`（不绘制任何像素），视觉上完全透明。
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // 内容层：loading / failed = 不透明底色（同时吃掉触摸）；ready = 空。
          _buildContent(t),
          // 页头层：不透明（`bgLayer2`），与官方面板 `options` 的 56px 让位对齐。
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: OfficialSettingsHostHeader(
                title: widget.request.sectionLabel,
                onBack: () => unawaited(_leave()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(DswTokens t) {
    switch (_phase) {
      case OfficialSettingsHostPhase.loading:
        // **不透明**加载层（铺满整屏，含状态栏）：用户加载期间绝不会看到聊天页。
        return ColoredBox(
          key: kOfficialSettingsHostLoadingKey,
          color: t.bgLayer2,
          child: Center(
            child: CircularProgressIndicator(color: t.textSecondary),
          ),
        );
      case OfficialSettingsHostPhase.ready:
        // 透明：无 child 的 `SizedBox` 不绘制任何像素，露出下层 WebView 里的面板。
        return const SizedBox(key: kOfficialSettingsHostReadyKey);
      case OfficialSettingsHostPhase.failed:
        return _FailedContent(
          failure: _failure ?? OfficialSettingsOpenFailure.panelNotMounted,
          onRetry: () => unawaited(_retry()),
        );
    }
  }
}

/// 失败态内容：不透明「设置面板没有打开」+ 说明 + 重试（**页内**，不弹层）。
class _FailedContent extends StatelessWidget {
  const _FailedContent({required this.failure, required this.onRetry});

  final OfficialSettingsOpenFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final DswTokens t = context.dsw;
    // 复用 F5 的「按失败原因分开写」文案（`official_settings_bridge.dart`）。
    final ({String title, String message}) notice = officialSettingsFailureNotice(failure);
    return ColoredBox(
      key: kOfficialSettingsHostFailedKey,
      color: t.bgLayer2,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(DswTokens.space24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                kOfficialSettingsHostFailedTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: kOfficialSettingsHostTitleSize,
                  fontWeight: DswTokens.weightMedium,
                  color: t.textPrimary,
                ),
              ),
              const SizedBox(height: DswTokens.space8),
              Text(
                notice.message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: kOfficialSettingsHostNoticeSize,
                  color: t.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: DswTokens.space20),
              _RetryButton(onTap: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}

/// 失败态的重试按钮：46 高、圆角 10、白底 + 1px 描边（次按钮样式）。
class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final DswTokens t = context.dsw;
    return SizedBox(
      key: kOfficialSettingsHostRetryKey,
      height: 46,
      width: 160,
      child: Material(
        color: t.bgPrimary,
        borderRadius: BorderRadius.circular(DswTokens.radiusSm + 2),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(DswTokens.radiusSm + 2),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          overlayColor: WidgetStatePropertyAll<Color>(t.hover),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DswTokens.radiusSm + 2),
              border: Border.all(color: t.borderL3, width: DswTokens.strokeWidth),
            ),
            child: Text(
              kOfficialSettingsHostRetryLabel,
              style: TextStyle(
                fontSize: DswTokens.fontSizeM,
                fontWeight: DswTokens.weightSemiBold,
                color: t.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 宿主页原生页头：「‹ 返回 + 居中标题」，高 [kOfficialSettingsHeaderHeight]。
///
/// 视觉与 `official_settings_bridge.dart` 的 `OfficialSettingsHeader` 完全同源
/// （同一个高度常量、同一个 17/600 标题、同一个 44 宽返回热区），**唯一差别**是
/// 底色取 [DswTokens.bgLayer2]（= 官方面板背景），而不是设置页的 `bgPrimary`：
/// 加载层与页头必须同色，才是一整块「官方面板色的二级页」。
class OfficialSettingsHostHeader extends StatelessWidget {
  const OfficialSettingsHostHeader({super.key, required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final DswTokens t = context.dsw;
    return Material(
      color: t.bgLayer2,
      child: SizedBox(
        height: kOfficialSettingsHeaderHeight,
        child: Row(
          children: <Widget>[
            Semantics(
              button: true,
              label: '返回',
              child: InkWell(
                overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
                onTap: onBack,
                child: SizedBox(
                  width: 44,
                  height: kOfficialSettingsHeaderHeight,
                  child: Center(
                    child: DswIcon(DswIcons.chevronLeft, size: 18, color: t.textPrimary),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: kOfficialSettingsTitleSize,
                  fontWeight: DswTokens.weightSemiBold,
                  color: t.textPrimary,
                ),
              ),
            ),
            // 与左返回等宽的占位，保证标题真的居中。
            const SizedBox(width: 44),
          ],
        ),
      ),
    );
  }
}
