/// 聊天区 WebView：加载远端 dsh web，隐藏官方侧边栏（只留聊天区）。
///
/// 0.1.5（F1）：不再接管官方左上角「打开侧边栏」图标 —— 那个座位连同图标一起
/// 用 CSS 藏掉，见 `shell_injection.dart` 的文件头。
///
/// ## 为什么用 CSS 隐藏而不是改官方源码
/// 官方 web 的三栏骨架由 `@deepseek-ai/dsh-client-ui-layout` 的 `AppFrame` 渲染
/// （`AppFrame.tsx:289-334`）：`div.frame` → `div.sidebarCol`（grid-area:1/1）
/// + `div.centerCol`（grid-column:2）+ `div.rightbarCol`（grid-column:3）。
/// 侧边栏列与遮罩都没有语义化的 data 属性可供稳定选取，但它们的 CSS Module
/// 类名在构建期是固定的：`dsh-client-ui-layout/lib/client.js` 里内联注入的
/// 样式表用 `pI_x6G_` 前缀（`pI_x6G_frame` / `pI_x6G_sidebarCol` /
/// `pI_x6G_drawerMask`），组件同时用 `AppFrame_module_css_default.sidebarCol`
/// 等常量作 className。因为哈希前缀会随 DSH 版本变化，选择器一律用
/// 「包含子串」形式（`[class*="sidebarCol"]`），不写死前缀 —— **仍需真机核对**。
///
/// ## 关于抽屉态
/// 手机 WebView 宽度 < 768 时官方自动进入抽屉态（`columns.ts:21`
/// `SIDEBAR_DRAWER_BREAKPOINT = 768`，`AppFrame.tsx:172` `drawer = viewport < 768`），
/// 此时 `computeColumns` 传入的 sidebar 宽度是 0、`sidebarCol` 变为
/// `position:absolute`（`lib/client.js` 中 `.pI_x6G_frame[data-sidebar-drawer]
/// .pI_x6G_sidebarCol` 规则），不占 grid 轨道。所以我们只需 `display:none`
/// 即可，不必重写 `grid-template-columns`。
/// 桌面宽度（>=768）下侧边栏会占一条轨道，此时额外把 frame 的
/// `grid-template-columns` 压掉（官方是内联 style，必须 `!important`）。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../settings/permissions/permission_state.dart'
    show PermissionBridge;
import '../shell/diag.dart';
import 'shell_injection.dart';

/// 注入给官方 web 的样式表 / 脚本（U7 起独立成 `shell_injection.dart`，
/// 便于单独测试）。本文件继续 `export` 它们，保持既有 import 点不变。
export 'shell_injection.dart' show kHideSidebarCss, buildHideSidebarJs;

/// 官方设置面板的 JS channel 名（JS → Dart 上报分区清单）。
///
/// 定义在 chat 层（channel 由本文件注册），`lib/shell/official_settings_bridge.dart`
/// 从这里取用 —— 这样 chat 层不需要反向 import shell 层（避免循环 import）。
const String kSettingsChannelName = 'dshrSettingsChannel';

/// WebView 平台视图的兜底背景色（纯白 = 浅色页面底色）。
///
/// 正常路径下 `ChatPage` 会传入主题令牌色（`context.dsw.bgPrimary`），
/// 这个常量只在直接构造 [DshChatWebView]（测试 / 未来别的宿主）时生效。
const Color kDshWebViewDefaultBackgroundColor = Color(0xFFFFFFFF);

/// 加载远端 dsh web 聊天页的 WebView。
///
/// - 禁用缩放（安卓 `WebSettings.setSupportZoom(false)`，见 [_configureAndroid]）
/// - 开启 JS / DOM storage，关闭 file/content 访问
/// - 允许明文 HTTP（局域网直连；Manifest 已配 `usesCleartextTraffic`）
/// - 页面就绪后注入「隐藏官方侧边栏（含左上角图标座位）」脚本，并在 URL 变化时
///   重复注入（幂等，见 `shell_injection.dart`）
/// - 导航只允许 [initialUrl] 同源，外链交给系统浏览器
class DshChatWebView extends StatefulWidget {
  const DshChatWebView({
    super.key,
    required this.initialUrl,
    this.onPageReady,
    this.onError,
    this.controller,
    this.onSettingsMessage,
    this.loadTimeout = const Duration(seconds: 30),
    this.backgroundColor = kDshWebViewDefaultBackgroundColor,
  });

  /// 来自 `ConnectionFactory.webUrlForHost(host)`（带 `?token=` 让官方 web 自动登录）。
  final Uri initialUrl;

  /// `onPageFinished` 之后回调（上层据此启动会话切换）。
  final VoidCallback? onPageReady;

  /// 加载失败（超时 / 401 / 网络 / 主文档资源错误）回调给上层。
  final void Function(WebResourceError error)? onError;

  /// 可选外部注入（测试用；也方便上层持有同一个 controller 做 JS 注入）。
  final WebViewController? controller;

  /// 官方设置面板的 JS channel（`dshrSettingsChannel`）上报回调。
  ///
  /// 只收 `postMessage`，**不拦截任何点击**（U7 教训：注入点击改写会把官方
  /// 按钮点死）。见 `lib/shell/official_settings_bridge.dart`。
  final void Function(String message)? onSettingsMessage;

  /// 主文档加载超时；超时后通过 [onError] 报错（官方 web 冷启动较慢，给 30s）。
  final Duration loadTimeout;

  /// WebView **平台视图自身的背景色**（安卓 `WebSettings.setBackgroundColor`）。
  ///
  /// F1（0.1.9 真机反馈）：用户准确描述了黑屏时机 —— 不是冷启动，而是
  /// 「配置好主机 → 点连接 → 加载聊天页之前」闪一次黑。那一帧的原生层就是这里：
  ///
  /// Android 的 WebView 是**平台视图**（`AndroidView`/`PlatformView`），在它
  /// 画出第一个像素（网页首帧）之前，屏幕上显示的是 WebView 控件自身的背景色。
  /// 0.1.9 之前这里写死深色 `0xFF0E1116`（当时是为了「避免白闪」），于是
  /// 浅色主题下就是「加载页（`正在准备聊天区…`）→ 一片深色 → 网页」，
  /// 用户看到的就是「加载页前黑一下」。
  ///
  /// 正确做法：跟随主题的页面底色（浅色 `#FFFFFF`，深色令牌 `bgPrimary`），
  /// 与壳层 [dswBackdrop] 铺的那层完全同色，平台视图首帧前后没有色跳。
  /// 默认值 [kDshWebViewDefaultBackgroundColor]（纯白）只是兜底，
  /// `ChatPage` 一定会传当前主题的令牌色。
  final Color backgroundColor;

  @override
  State<DshChatWebView> createState() => DshChatWebViewState();
}

/// 公开 State 类型，便于上层（`ChatPage`）在需要时直接调用 [injectSidebarCss]。
class DshChatWebViewState extends State<DshChatWebView> {
  late WebViewController _controller;
  Timer? _timeout;
  bool _reportedError = false;

  /// 已经给哪个 controller 注册过官方设置 channel。
  ///
  /// `addJavaScriptChannel` 不能在同一 controller 上重复注册同名 channel
  /// （安卓侧会重复注入 bridge 对象），所以按 controller 身份去重；
  /// 换 controller（重连）时重新注册。
  WebViewController? _settingsChannelOwner;

  /// 注入「隐藏官方侧边栏」脚本；吞掉异常（页面还没就绪时
  /// `runJavaScript` 会失败）。
  Future<void> injectSidebarCss() async {
    // 官方设置场景激活期间不要注入：否则 SPA 导航会立刻把隐藏样式加回来，
    // 刚解除的 `inert` 又被关回去（0.1.20 真机取证结论）。
    if (dshrHideSidebarSuspended) {
      diag('webview.inject', 'sidebar css skipped (settings scene active)');
      return;
    }
    try {
      await _controller.runJavaScript(buildHideSidebarJs());
      diag('webview.inject', 'sidebar css injected');
      // 0.2.3：安装标题抓取定时器（LLM 异步生成标题，需轮询 DOM）。
      await _controller.runJavaScript(kInstallTitleWatcherJs);
    } on Object catch (error) {
      // 页面未就绪/已销毁：下一次 onPageFinished / onUrlChange 会再注一次。
      diagError('webview.inject', 'sidebar css failed', error);
    }
  }

  /// 注册官方设置面板的 JS channel（`dshrSettingsChannel`）。
  ///
  /// 只有一个用途：让 `official_settings_bridge.dart` 的
  /// `kSettingsReportSectionsJs` 能把分区清单 `postMessage` 回 Dart。
  /// **不注册任何点击拦截**（U7 教训）。
  void _registerSettingsChannel() {
    if (identical(_settingsChannelOwner, _controller)) return;
    _settingsChannelOwner = _controller;
    unawaited(
      _controller.addJavaScriptChannel(
        kSettingsChannelName,
        onMessageReceived: (JavaScriptMessage message) {
          // D1：channel 收到的**原文**（分区清单 JSON），脱敏在 diag 里统一做。
          diag('webview.channel', 'settings message', message.message);
          widget.onSettingsMessage?.call(message.message);
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? WebViewController();
    _configureController();
    _load();
  }

  @override
  void didUpdateWidget(DshChatWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部换了 controller（例如重连后重建）：改绑并重新配置/加载。
    final incoming = widget.controller;
    if (incoming != null && !identical(incoming, _controller)) {
      _controller = incoming;
      _configureController();
      _load();
      return;
    }
    if (oldWidget.backgroundColor != widget.backgroundColor) {
      // 主题切换（浅 ↔ 深）：平台视图底色跟着换，否则下一次加载又会露旧色。
      _applyBackgroundColor('didUpdateWidget');
    }
    if (oldWidget.initialUrl != widget.initialUrl) _load();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  void _load() {
    _reportedError = false;
    unawaited(_controller.loadRequest(widget.initialUrl));
    _armTimeout();
  }

  void _armTimeout() {
    _timeout?.cancel();
    _timeout = Timer(widget.loadTimeout, () {
      if (!mounted) return;
      _reportError(
        const WebResourceError(
          errorCode: -8, // Android WebViewClient.ERROR_TIMEOUT
          description: '页面加载超时',
          isForMainFrame: true,
        ),
      );
    });
  }

  void _reportError(WebResourceError error) {
    if (_reportedError) return;
    _reportedError = true;
    _timeout?.cancel();
    widget.onError?.call(error);
  }

  /// 设平台视图底色，并把颜色值打进日志（F1 回归时一眼看出是不是又写死深色）。
  ///
  /// `#AARRGGBB` 十六进制：[Color.toARGB32] 在 Flutter 3.27 起替代已废弃的
  /// `.value`。
  void _applyBackgroundColor(String reason) {
    final Color color = widget.backgroundColor;
    diag(
      'webview.bg',
      'setBackgroundColor',
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0')} ($reason)',
    );
    unawaited(_controller.setBackgroundColor(color));
  }

  /// 统一的 WebView 配置：JS、DOM storage、禁用 file/content 访问、禁缩放。
  void _configureController() {
    unawaited(
      _controller.setJavaScriptMode(JavaScriptMode.unrestricted),
    );
    // F1：WebView 平台视图自己的底色 = 当前主题页面底色。
    //
    // 历史：这里曾是写死的深色 `0xFF0E1116`（想「避免加载白闪」），结果在
    // 浅色主题下变成「加载页 → 深色一帧 → 网页」= 用户报的「加载页前黑一下」。
    // 深色值会让浅色主题直接看见黑，所以必须跟随主题，见 [DshChatWebView.backgroundColor]。
    _applyBackgroundColor('configure');
    unawaited(_configureAndroid());
    // 官方设置面板的分区清单上报通道（只 postMessage，不拦截点击）。
    _registerSettingsChannel();
    unawaited(
      _controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _onNavigationRequest,
          onPageStarted: (String url) {
            _armTimeout();
          },
          onPageFinished: (String url) async {
            _timeout?.cancel();
            // D1：只打 origin + path，query（`?token=`）整体丢弃。
            diag('webview.page', 'onPageFinished', redactUrl(url));
            await injectSidebarCss();
            widget.onPageReady?.call();
          },
          // SPA 内部导航不会触发 onPageFinished，用 onUrlChange 兜底重复注入。
          onUrlChange: (UrlChange change) async {
            diag('webview.page', 'onUrlChange', redactUrl(change.url ?? ''));
            await injectSidebarCss();
          },
          onWebResourceError: (WebResourceError error) {
            // 只上报主文档错误；子资源（字体/图标）失败不该打断聊天。
            if (error.isForMainFrame == false) return;
            _reportError(error);
          },
          // 注意：安卓的 onReceivedHttpError 对**每个子资源**都会回调
          // （android_webview_controller.dart:1456-1471 原样转发，不带主文档标记），
          // 所以这里必须自己按 URL 过滤，否则一个 404 的 favicon 就会被当成
          // 「页面加载失败」。
          onHttpError: (HttpResponseError error) {
            final Uri? uri = error.request?.uri;
            if (uri == null || !_isDocumentUrl(uri)) return;
            final status = error.response?.statusCode;
            if (status == null) return;
            _reportError(
              WebResourceError(
                errorCode: status,
                description: status == 401
                    ? '官方 web 拒绝访问（401）：令牌无效或缺失'
                    : '官方 web 返回 HTTP $status',
                isForMainFrame: true,
                url: uri.toString(),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _configureAndroid() async {
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return;
    try {
      // 官方 WebView 默认允许 content://，聊天页用不到，关掉。
      // 0.2.0：file:// 必须**显式开启**——targetSdk 36 下 WebSettings 的
      // setAllowFileAccess 默认已是 false（targetSdk ≥ R），删掉显式 false 不等于
      // 开启；文件选择器把 content:// 复制到 App 私有 cache 后以 file:/// 交给
      // WebView，不开会让上传读到空文件。
      await platform.setAllowFileAccess(true);
      await platform.setAllowContentAccess(false);
      // 禁缩放：`enableZoom(false)` 落到底层是
      // `WebSettings.setSupportZoom(false)`（android_webview_controller.dart:582），
      // 双指/双击缩放一并失效。缩放按钮本身在构造时已设为
      // `setDisplayZoomControls(false)`、`setBuiltInZoomControls(true)`
      // （android_webview_controller.dart:152-153），公共 API 无 setBuiltInZoomControls，
      // 故以「关掉 supportZoom」达成禁用缩放。
      await platform.enableZoom(false);
      // 让页面自带的 `<meta name="viewport">` 生效（官方页面按 device-width 排版，
      // 手机宽度下才会进入抽屉态）。这里改的是 WebSettings 的开头，不是改 meta。
      await platform.setUseWideViewPort(true);
      // 0.2.0 文件选择器：官方 `<input type=file>` 触发时调系统默认选择器，
      // 返回的 cache file:// 路径交回 WebView 完成上传。
      await platform.setOnShowFileSelector(_handleFileSelector);
    } on Object {
      // 非安卓平台或旧版本没有这些方法：忽略，退化为包默认行为。
    }
  }

  /// 0.2.0：官方 `<input type=file>` 的文件选择回调。
  ///
  /// 走系统默认选择器（原生 ACTION_GET_CONTENT），拿到的 content:// 由原生
  /// 复制到 App 私有 cache，返回 file:// 路径给 WebView 上传。
  Future<List<String>> _handleFileSelector(FileSelectorParams params) async {
    final List<String> types = params.acceptTypes;
    // 真机日志（0.2.0）：官方 <input type=file> 的 acceptTypes 可能含空串
    // （mime= 打印为空），空 type 的 ACTION_GET_CONTENT 在系统里无应用可处理。
    // 过滤空白项后兜底 */*，保证 intent 一定有合法 type。
    final String mime = types
        .map((String s) => s.trim())
        .firstWhere((String s) => s.isNotEmpty, orElse: () => '*/*');
    final bool multiple = params.mode == FileSelectorMode.openMultiple;
    try {
      final List<String> paths = await PermissionBridge().pickFiles(
        mime: mime,
        multiple: multiple,
      );
      diag('webview.picker', 'picked',
          'acceptTypes=${types.join(",")} mime=$mime multiple=$multiple count=${paths.length}');
      return paths;
    } on Object catch (error) {
      diagError('webview.picker', 'failed', error);
      return const <String>[];
    }
  }

  /// 该 URL 是否就是本次要加载的主文档（比较 origin + path）。
  ///
  /// 只用于过滤 `onHttpError` 的子资源噪音；query 里的 `?token=` 不参与比较。
  bool _isDocumentUrl(Uri uri) {
    final Uri initial = widget.initialUrl;
    return uri.scheme == initial.scheme &&
        uri.host == initial.host &&
        uri.port == initial.port &&
        uri.path == initial.path;
  }

  /// 导航策略：只允许与 [DshChatWebView.initialUrl] 同源的地址；
  /// 外链（文档链接等）交给系统浏览器打开，本 WebView 内一律拒绝。
  Future<NavigationDecision> _onNavigationRequest(NavigationRequest request) async {
    final raw = request.url;
    if (raw.isEmpty || raw.startsWith('about:')) return NavigationDecision.navigate;
    final Uri? uri = Uri.tryParse(raw);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.host == widget.initialUrl.host) return NavigationDecision.navigate;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      // 没有可处理该 scheme 的应用：直接拒绝，不弹错误。
    }
    return NavigationDecision.prevent;
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}
