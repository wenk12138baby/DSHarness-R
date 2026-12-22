/// 测试用的假 `WebViewPlatform`：让 widget 测试能在没有原生 WebView 的环境里
/// 跑通 `DshChatWebView` / `ChatPage` 的**布局**。
///
/// 只需要三件事：
/// 1. `createPlatformWebViewController` 返回一个空实现的 controller（所有调用是 no-op）；
/// 2. `createPlatformWebViewWidget` 返回一个带 [kFakeWebViewKey] 的 [SizedBox]，
///    于是测试可以直接 `tester.getRect(find.byKey(kFakeWebViewKey))` 断言 WebView
///    实际占用的矩形（SafeArea 是否生效就看它）；
/// 3. `createPlatformNavigationDelegate` 返回一个接收回调但什么都不做的 delegate。
/// 用完 [installFakeWebViewPlatform] 会自动把原平台实现放回去。
library;

// `webview_flutter_platform_interface` 是 `webview_flutter` 的传递依赖，
// 为了在测试里落地一个假平台实现必须直接 import。
// ignore: depend_on_referenced_packages
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// 假 WebView 在测试树里的标记。
const Key kFakeWebViewKey = ValueKey<String>('fake-webview');

/// 记录收到的配置/加载调用，便于断言「配置真的下发了」。
class FakePlatformWebViewController extends PlatformWebViewController {
  FakePlatformWebViewController()
    : super.implementation(const PlatformWebViewControllerCreationParams());

  final List<String> loadedUrls = <String>[];

  /// `runJavaScript` + `runJavaScriptReturningResult` 的合并记录（保持兼容）。
  final List<String> jsCalls = <String>[];

  /// 只有 `runJavaScriptReturningResult` 的脚本（用于精确断言「求值了几次」）。
  final List<String> jsResultCalls = <String>[];
  JavaScriptMode? javaScriptMode;
  Color? backgroundColor;
  PlatformNavigationDelegate? navigationDelegate;

  /// `reload()` 次数（会话切换的兜底重载走这条）。
  int reloadCount = 0;

  /// 自定义 JS 求值应答；返回 null 时落回默认的空串。
  Object? Function(String javaScript)? onJs;

  /// 注册过的 JS channel（0.1.5 F1 起产品代码不再注册任何 channel，
  /// 保留这张表是为了断言「确实没注册」）。
  ///
  /// 基类的 `addJavaScriptChannel` 会抛 [UnimplementedError]，所以这里必须实现，
  /// 否则 `DshChatWebView` 的注册会变成未捕获异步异常。
  final Map<String, void Function(JavaScriptMessage)> javaScriptChannels =
      <String, void Function(JavaScriptMessage)>{};

  /// 模拟页面里 `window.<channel>.postMessage(...)`。
  void fireJavaScriptChannel(String name, [String message = 'open']) {
    javaScriptChannels[name]?.call(JavaScriptMessage(message: message));
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    loadedUrls.add(params.uri.toString());
  }

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {
    this.javaScriptMode = javaScriptMode;
  }

  @override
  Future<void> setBackgroundColor(Color color) async {
    backgroundColor = color;
  }

  @override
  Future<void> setPlatformNavigationDelegate(PlatformNavigationDelegate delegate) async {
    navigationDelegate = delegate;
  }

  @override
  Future<void> runJavaScript(String javaScript) async {
    jsCalls.add(javaScript);
  }

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    jsCalls.add(javaScript);
    jsResultCalls.add(javaScript);
    return onJs?.call(javaScript) ?? '';
  }

  @override
  Future<void> reload() async {
    reloadCount++;
  }

  @override
  Future<void> addJavaScriptChannel(
    JavaScriptChannelParams javaScriptChannelParams,
  ) async {
    javaScriptChannels[javaScriptChannelParams.name] =
        javaScriptChannelParams.onMessageReceived;
  }

  @override
  Future<void> removeJavaScriptChannel(String javaScriptChannelName) async {
    javaScriptChannels.remove(javaScriptChannelName);
  }
}

/// 什么都不做的导航 delegate（基类的 `setOnXxx` 默认抛 [UnimplementedError]）。
///
/// 同时把 `onPageFinished` 回调记下来，测试可以手动「模拟页面加载完成」，
/// 用来验证 `ChatPage.onPageReady` 的会话重放行为。
class FakePlatformNavigationDelegate extends PlatformNavigationDelegate {
  FakePlatformNavigationDelegate()
    : super.implementation(const PlatformNavigationDelegateCreationParams());

  PageEventCallback? pageFinished;

  /// 模拟一次 `onPageFinished`（不触发任何真实加载）。
  Future<void> firePageFinished([String url = 'http://127.0.0.1:13900/']) async {
    pageFinished?.call(url);
  }

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback onNavigationRequest) async {}

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {
    pageFinished = onPageFinished;
  }

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback onWebResourceError) async {}

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {}

  @override
  Future<void> setOnHttpAuthRequest(HttpAuthRequestCallback onHttpAuthRequest) async {}

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}

  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback onSslAuthError) async {}
}

class FakePlatformWebViewWidget extends PlatformWebViewWidget {
  FakePlatformWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand(key: kFakeWebViewKey);
}

class FakeWebViewPlatform extends WebViewPlatform {
  FakeWebViewPlatform({FakePlatformWebViewController? controller})
    : controller = controller ?? FakePlatformWebViewController();

  /// 平台层共用的 controller 实例（`createPlatformWebViewController` 每次都返回它）。
  final FakePlatformWebViewController controller;

  /// 最近一次创建的导航 delegate（测试用它模拟 `onPageFinished`）。
  FakePlatformNavigationDelegate? delegate;

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) => controller;

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) =>
      FakePlatformWebViewWidget(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(PlatformNavigationDelegateCreationParams params) {
    final created = FakePlatformNavigationDelegate();
    delegate = created;
    return created;
  }
}

/// 最近一次 [installFakeWebViewPlatform] 安装的平台实例。
///
/// 测试可以拿它的 [FakeWebViewPlatform.delegate] 手动触发 `onPageFinished`，
/// 用来验证 `ChatPage` 在页面就绪时的会话重放。
FakeWebViewPlatform? lastFakeWebViewPlatform;

/// 安装假平台实现，并在测试结束时自动还原。
///
/// `WebViewPlatform.instance` 的 setter 拒绝 `null`（`webview_platform.dart:33`），
/// 所以「原本没有实现」时无法还原成空；此时保留本次安装的实例即可，测试文件之间
/// 是独立 isolate，不会互相影响。
FakePlatformWebViewController installFakeWebViewPlatform() {
  final previous = WebViewPlatform.instance;
  final platform = FakeWebViewPlatform();
  WebViewPlatform.instance = platform;
  lastFakeWebViewPlatform = platform;
  if (previous != null) {
    addTearDown(() {
      WebViewPlatform.instance = previous;
      lastFakeWebViewPlatform = null;
    });
  }
  return platform.controller;
}
