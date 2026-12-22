/// 聊天页壳：把远端 dsh web 装进 WebView，并响应原生侧边栏的会话选择。
///
/// 与侧边栏的契约只有两个 provider：
/// - [chatSessionProvider]：侧边栏写它（`ref.read(chatSessionProvider.notifier).state = id`），
///   本页 listen 它并切会话；
/// - [chatControllerProvider]：本页暴露当前 `WebViewController`，供其他模块注入 JS。
///
/// 本文件只**只读**依赖 `lib/shell/` 与 `lib/host/`，不 import `lib/sidebar/`。
///
/// # 0.1.3：为什么「新建会话后聊天页一直刷新」被修掉了
///
/// 旧实现在 `onPageReady` 里 `_applySession(force: true)` —— 跳过 `probe()` 无条件
/// 重放切换。新建的空会话在官方 DOM 里还点不到（要走 `$events` 才渲染行），于是
/// 「点不到 → reload → onPageFinished → force 再点」无界循环，表现就是一直刷新。
///
/// 现在的两条约束：
/// 1. `onPageReady` **不再 force**：先问 [SessionSwitcher.showsSession]「WebView
///    当前显示的会话是不是目标」，是就什么都不做。重载之后目标会话就是当前会话，
///    重放自然终止。
/// 2. reload 兜底由 [SessionSwitcher] 自己封顶：同一目标只 reload 一次；行不存在
///    先轮询等待（新建会话的常态），超时才 reload；用户一碰 WebView 就整个停手。
///
/// 切换失败（等不到行 / 点不动 / 已用过一次 reload）时显示「无法切换到该会话」，
/// 不再静默重试。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api/api_providers.dart' show sessionRepositoryProvider;
import '../shell/app_connection.dart';
import '../shell/diag.dart';
import '../shell/dsw_context.dart' show DswTokensX;
import '../shell/official_settings_bridge.dart'
    show
        OfficialSettingsHeader,
        kOfficialSettingsHeaderHeight,
        officialSettingsExitRequestProvider,
        officialSettingsSceneProvider,
        settingsChannelHubProvider;
import 'dsh_webview.dart';
import 'shell_injection.dart' show kSessionTitlesMessagePrefix;
import 'session_switcher.dart';

/// 当前要显示的会话 id（由原生侧边栏写入，`null` 表示「官方 web 自己决定」）。
///
/// 侧边栏可以二选一接过来：
/// 1. 直接写本 provider（需 import 本文件）：
///    `ref.read(chatSessionProvider.notifier).state = sessionId;`
/// 2. 侧边栏继续写自己的 `activeSessionProvider`，由外壳
///    （`lib/shell/app_shell.dart`，主智能体所有）桥一行：
///    `ref.listen(activeSessionProvider, (_, next) =>
///       ref.read(chatSessionProvider.notifier).state = next);`
final chatSessionProvider = StateProvider<String?>((ref) => null);

/// 聊天 WebView 的控制器；未连接或平台实现缺失时为 `null`。
///
/// 依赖 [connectionStateProvider]：换主机 / 重连时 provider 失效并重建
/// controller，旧 WebView 的登录 cookie 不会被带到新主机上。
final chatControllerProvider = Provider<WebViewController?>((ref) {
  final state = ref.watch(connectionStateProvider);
  if (state is! Connected) return null;
  try {
    return WebViewController();
  } on Object {
    // 平台实现未注册（单测 / 非移动端）：交给调用方展示占位。
    return null;
  }
});

/// 「聊天页 WebView 是否已经加载完成」（`DshChatWebView.onPageFinished` 之后置 true）。
///
/// 官方设置场景（`lib/shell/official_settings_bridge.dart`）用它判定「现在能注
/// 入 JS 吗」。换主机 / 重连时 [chatControllerProvider] 重建 → 本 provider 跟着
/// 重建 → 回到 `false`。
///
/// 放在 chat 层（不是 shell 层）是为了让 `DshChatWebView` 自己就能读写它，
/// 不需要反向 import `lib/shell/`。
final webViewReadyProvider = NotifierProvider<WebViewReadyNotifier, bool>(
  WebViewReadyNotifier.new,
  name: 'webViewReady',
);

/// [webViewReadyProvider] 的实现。
class WebViewReadyNotifier extends Notifier<bool> {
  @override
  bool build() {
    // 换 controller = 换主机 / 重连：页面要重载，先归 false。
    ref.watch(chatControllerProvider);
    return false;
  }

  /// `onPageFinished` 之后调（幂等）。
  void markReady() {
    // D1：官方设置场景的就绪判定全看这里，真机上「点设置没反应」先查这一行。
    diag('chat.ready', 'webViewReady=true');
    if (!state) state = true;
  }

  /// 页面开始重载 / 换 controller 时调（幂等）。
  void markNotReady() {
    diag('chat.ready', 'webViewReady=false');
    if (state) state = false;
  }
}

/// 「新建会话」通道（B1 修复）：点官方 web 侧栏的新会话按钮，等官方自己切过去。
///
/// 供 `lib/shell/app_shell.dart` 传给 `DshSidebar.onNewSession`：
/// ```dart
/// onNewSession: () async =>
///     ref.read(newSessionStarterProvider)?.call() ?? ...
/// ```
/// 返回新会话 id；还没连上 / 页面未就绪时返回 `null`。
final newSessionStarterProvider = Provider<Future<String?> Function()?>((ref) {
  final switcher = ref.watch(sessionSwitcherProvider);
  if (switcher == null) return null;
  return switcher.startNewSession;
});

/// 会话切换器；控制器就绪前为 `null`。
final sessionSwitcherProvider = Provider<SessionSwitcher?>((ref) {
  final controller = ref.watch(chatControllerProvider);
  if (controller == null) return null;
  // 兜底「重载」会重建页面，`<style>` 注入随之丢失；这里主动补一次，
  // 不依赖 DshChatWebView 的 onPageFinished 是否恰好在这个 Widget 上。
  return SessionSwitcher(
    controller,
    cssInjector: () async {
      try {
        await controller.runJavaScript(buildHideSidebarJs());
      } on Object {
        // 页面还没就绪：DshChatWebView 的 onPageFinished 会再注一次。
      }
    },
  );
});

/// 官方 web 的入口 URL（`baseUri/?token=...`，官方页面会用 token 自动登录）。
final chatWebUrlProvider = FutureProvider<Uri?>((ref) async {
  final state = ref.watch(connectionStateProvider);
  if (state is! Connected) return null;
  final factory = await ref.watch(connectionFactoryProvider.future);
  return factory.webUrlForHost(state.host);
});

/// 聊天页。
///
/// ## F1（0.1.5）：不再接管官方左上角图标
///
/// U7 的「留着官方图标 + 拦截点击开原生抽屉」在真机上表现为两个图标都点不动，
/// 已整体回退（见 `lib/chat/shell_injection.dart` 文件头）。本页不再有
/// 开抽屉通道；抽屉只由壳层的左缘手势打开。
///
/// ## 安全区（0.1.2 修复）
/// 官方 web 自身**不处理** safe-area：`dsh-web-frontend/dist/index.html` 的
/// viewport 是 `<meta name="viewport" content="width=device-width, initial-scale=1" />`
/// （没有 `viewport-fit=cover`），且 `index-Ciz7DZxv.js` / `index-CSAdOBx6.css` /
/// `vendor-DV2921Zo.css` 里 `safe-area-inset` 与 `env(` 的命中数都是 **0**。
/// 所以状态栏/导航栏的安全区只能由原生侧补：整页包一层 [SafeArea]，让
/// [WebViewWidget] 整体内缩（不是手算 padding）。
///
/// 底部跟的是 `MediaQuery.paddingOf` 的 `bottom`（`maintainBottomViewPadding`
/// 保持默认 false）：键盘弹出时 Flutter 会把 `padding.bottom` 吃掉，配合
/// `Scaffold.resizeToAvoidBottomInset`（保持默认 true）收缩 body，WebView 跟着缩，
/// 输入框才不会被挡；导航栏的安全区则在无键盘时由 `padding.bottom` 提供。
class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key});

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  /// 切换失败提示（`null` = 不显示）。
  ///
  /// 只在「尝试过、失败、且不再自动重试」时出现；切成功或用户切到别的会话时清掉。
  String? _switchError;

  /// 正在切换中的目标 id（防止 listen 与 onPageReady 并发重复切同一个目标）。
  String? _switchingTo;

  /// 页面就绪回调：**只在目标会话不是当前显示会话时**才补一次切换。
  ///
  /// 这里没有 `force` —— 判定完全交给 [SessionSwitcher.showsSession]。
  /// 页面就绪时若官方 web 还没渲染出会话列表（`probe()` 为 false），也直接
  /// 返回：真正的切换由侧边栏那一次 listen 触发，不该在就绪回调里重来。
  ///
  /// 用户已经碰过 WebView（`userTookOver`）时这里什么都不做：页面就绪不能成为
  /// 「在用户手下再点一次」的借口。
  Future<void> _onPageReady() async {
    final switcher = ref.read(sessionSwitcherProvider);
    if (switcher != null && switcher.userTookOver) return;
    await _applySession(ref.read(chatSessionProvider));
  }

  /// 0.2.3：解析 JS 从官方侧栏 DOM 抓到的标题并回填 SessionRepository。
  void _handleTitlesMessage(String message) {
    try {
      final String json = message.substring(kSessionTitlesMessagePrefix.length);
      final Object? decoded = jsonDecode(json);
      if (decoded is! Map<String, Object?>) return;
      final Map<String, String> titles = <String, String>{
        for (final MapEntry<String, Object?> entry in decoded.entries)
          if (entry.value is String) entry.key: entry.value! as String,
      };
      if (titles.isEmpty) return;
      ref.read(sessionRepositoryProvider).applyTitlesFromDom(titles);
    } on Object catch (error) {
      diagError('chat.titles', 'parse failed', error);
    }
  }

  /// 把 WebView 切到 [sessionId]。
  ///
  /// - 空 id / 无 switcher（未连接）→ 什么都不做；
  /// - `probe()` 为 false（官方会话列表还没渲染）→ 放弃，等下一次点击；
  /// - 已经是当前显示的会话 → 什么都不做（[SessionSwitcher.switchTo] 内部短路）；
  /// - 失败 → 显示「无法切换到该会话」（不再自动重试，避免循环）。
  Future<void> _applySession(String? sessionId) async {
    if (sessionId == null || sessionId.isEmpty) return;
    final switcher = ref.read(sessionSwitcherProvider);
    if (switcher == null) return;
    if (!await switcher.probe()) return;
    if (!mounted) return;
    if (!await switcher.showsSession(sessionId)) {
      if (_switchingTo == sessionId) return;
      _switchingTo = sessionId;
      try {
        final ok = await switcher.switchTo(sessionId);
        if (!mounted) return;
        setState(() {
          _switchError = ok ? null : '无法切换到该会话';
        });
      } finally {
        if (_switchingTo == sessionId) _switchingTo = null;
      }
    } else if (_switchError != null) {
      setState(() => _switchError = null);
    }
  }

  /// 用户在 WebView 上按下了手指：放弃正在进行的自动切换（dsh-Go 的 takeOver）。
  ///
  /// 只置位，不动 UI —— 用户自己操作页面时不该弹出任何提示。
  void _onUserInteraction() {
    ref.read(sessionSwitcherProvider)?.cancelAutoSwitch();
  }

  @override
  Widget build(BuildContext context) {
    // listen 必须无条件调用（Riverpod 契约），所以放在 build 顶层。
    ref.listen<String?>(chatSessionProvider, (String? previous, String? next) {
      if (next != previous) {
        if (mounted) setState(() => _switchError = null);
      }
      unawaited(_applySession(next));
    });

    // Scaffold 的 body 不会替我们消费 padding（无 appBar / 无 bottomNavigationBar
    // 时 `removeTopPadding` / `removeBottomPadding` 都是 false），所以这里补安全区。
    return SafeArea(child: _buildBody(context, ref));
  }

  Widget _buildBody(BuildContext context, WidgetRef ref) {
    final state = ref.watch(connectionStateProvider);
    if (state is! Connected) {
      return const _ChatMessage(text: '尚未连接到主机');
    }

    // 官方设置场景（视觉欺骗）：面板打开后这里盖一条 56 高的原生页头。
    final scene = ref.watch(officialSettingsSceneProvider);

    final url = ref.watch(chatWebUrlProvider);
    return url.when(
      loading: () => const _ChatMessage(text: '正在获取聊天页地址…', busy: true),
      error: (Object error, StackTrace _) => _ChatMessage(text: '无法生成聊天页地址：$error'),
      data: (Uri? uri) {
        if (uri == null) return const _ChatMessage(text: '尚未连接到主机');
        final controller = ref.watch(chatControllerProvider);
        if (controller == null) return const _ChatMessage(text: '正在准备聊天区…');
        // F1：WebView 平台视图首帧之前露出的就是这一层背景色 —— 必须与
        // 加载占位页（[_ChatMessage]）和壳层 [kShellBackdropKey] 同一色，
        // 否则「加载页 → WebView」之间会闪一下别的颜色。
        final Color webViewBackground = context.dsw.bgPrimary;
        return Stack(
          children: [
            // 手指一碰 WebView 就让自动切换停手。`translucent` 只加入命中链，
            // 不吞掉本该给 WebView 的点击 / 滚动。
            Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _onUserInteraction(),
              child: DshChatWebView(
                initialUrl: uri,
                controller: controller,
                backgroundColor: webViewBackground,
                onPageReady: () {
                  // 官方设置场景的「就绪判定」来源（换主机时自动归 false）。
                  ref.read(webViewReadyProvider.notifier).markReady();
                  unawaited(_onPageReady());
                },
                onSettingsMessage: (String message) {
                  // 0.2.3：标题消息走 DOM 回填，不进分区清单 Hub（会误解析）。
                  if (message.startsWith(kSessionTitlesMessagePrefix)) {
                    _handleTitlesMessage(message);
                    return;
                  }
                  // 其余按原样中继：JS `postMessage` → `settingsChannelHubProvider`。
                  ref.read(settingsChannelHubProvider).add(message);
                },
                onError: (WebResourceError error) {
                  // 具体 UI 由上层决定；这里至少留下可诊断的痕迹，避免静默白屏。
                  // D1：`debugPrint` 在 release 会被树摇，换成 [diag] 才能进 logcat。
                  diag('chat.error', 'DshChatWebView load error', '${error.errorCode}: ${error.description}');
                },
              ),
            ),
            if (scene != null)
              Positioned(
                left: 0,
                top: 0,
                right: 0,
                height: kOfficialSettingsHeaderHeight,
                child: OfficialSettingsHeader(
                  title: scene.sectionLabel,
                  // 页头不放导航逻辑：只发一个退出请求，状态机在
                  // `lib/shell/app_shell.dart`（与 B5 三层返回同一处）。
                  onBack: () => ref.read(officialSettingsExitRequestProvider.notifier).requestExit(),
                ),
              ),
            if (_switchError != null)
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: _SwitchErrorBanner(
                  text: _switchError!,
                  onDismiss: () => setState(() => _switchError = null),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 切换失败的提示条（不挡 WebView 的布局，只覆盖在底部）。
class _SwitchErrorBanner extends StatelessWidget {
  const _SwitchErrorBanner({required this.text, required this.onDismiss});

  final String text;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, top: 6, bottom: 6, end: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
            TextButton(onPressed: onDismiss, child: const Text('关闭')),
          ],
        ),
      ),
    );
  }
}

/// 聊天区占位页的 key（F1 测试断言底色用）。
const Key kChatPlaceholderKey = ValueKey<String>('chat-placeholder');

/// 聊天区的占位/状态提示。
class _ChatMessage extends StatelessWidget {
  const _ChatMessage({required this.text, this.busy = false});

  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // F1：占位页底色 = 主题页面底色（令牌 bgPrimary），与 WebView 平台视图
    // 底色、壳层铺底三处同色 —— 「点连接 → 加载 → WebView」全程不换色。
    return ColoredBox(
      key: kChatPlaceholderKey,
      color: context.dsw.bgPrimary,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) ...[
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
