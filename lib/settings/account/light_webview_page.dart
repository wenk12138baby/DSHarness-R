/// 轻量 WebView 页：账号页「查询用量 / 充值」两个按钮打开的 DeepSeek 平台外网页。
///
/// ## 为什么不复用 `chatControllerProvider`
///
/// 用户明确要求「再开一个轻量 WebView 页面」。聊天的 `DshChatWebView` 是为
/// 官方 dsh web 定制的（注入隐藏侧边栏 CSS、持有一个由 `chatControllerProvider`
/// 管理的长生命周期 controller、还要和会话切换联动）。平台页只是「打开一个
/// 网址、读一读、关掉」，所以这里：
///
/// * **自己 new 一个 `WebViewController`**，生命周期就是这个页面；
/// * 不注入任何 CSS / JS，不读也不写会话状态；
/// * 不复用聊天页的 controller（否则从账号页点进来会劫持正在看的会话）。
///
/// ## 登录态限制（对用户诚实说明）
///
/// `usageUrl` / `topUpUrl` 是 **DeepSeek 平台（platform.deepseek.com）的外网页**，
/// 不是 Host 页面。Host 侧的账号 grant 存在 `ctx.credentials`
/// （`dsh-deepseek-account/src/index.ts:207`），**只用于 Host 自己向 Platform 发
/// 请求**；App 既不持有 Platform cookie，也拿不到 Platform token
/// （`types.ts` 的 `PlatformSession` 注释写明 "never expose through account RPC"）。
///
/// 所以 WebView 里用户**可能需要自己登录一次 Platform**；页面顶部那一行小字
/// 就是把这件事说清楚，**不编造「自动登录」**。
///
/// ## 导航限制
///
/// 只允许在初始 URL 的**同域**内跳转（参考 `lib/chat/dsh_webview.dart` 的
/// `NavigationDelegate` 做法）；外部域一律交给系统浏览器，不在这个轻量页里
/// 留下一个能到处乱逛的浏览器。缩放关闭（`enableZoom(false)`）。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../widgets/settings_home.dart';

/// 顶部说明文案（测试也断言这一句；**不承诺自动登录**）。
const String kLightWebViewLoginNotice = '这是 DeepSeek 平台页面，可能需要单独登录一次。';

/// 一个轻量 WebView 页。
///
/// [controller] 只为测试注入（生产不传，页面自己建）。
class LightWebViewPage extends StatefulWidget {
  const LightWebViewPage({
    super.key,
    required this.title,
    required this.url,
    this.controller,
    this.loadTimeout = const Duration(seconds: 30),
  });

  /// 页头标题（「查询用量」/「充值」）。
  final String title;

  /// 要打开的地址（来自 Host `getState().links`，见 [AccountLinks]）。
  final Uri url;

  /// 测试注入的 controller。
  final WebViewController? controller;

  /// 主文档加载超时。
  final Duration loadTimeout;

  @override
  State<LightWebViewPage> createState() => _LightWebViewPageState();
}

class _LightWebViewPageState extends State<LightWebViewPage> {
  late WebViewController _controller;
  Timer? _timeout;
  bool _loading = true;
  bool _failed = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? WebViewController();
    _configure();
    _load();
  }

  @override
  void didUpdateWidget(LightWebViewPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _load();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  void _load() {
    setState(() {
      _loading = true;
      _failed = false;
      _errorText = null;
    });
    unawaited(_controller.loadRequest(widget.url));
    _armTimeout();
  }

  void _armTimeout() {
    _timeout?.cancel();
    _timeout = Timer(widget.loadTimeout, () {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
        _errorText = '页面加载超时';
      });
    });
  }

  /// JS / DOM storage 打开、禁 file/content 访问、禁缩放。
  ///
  /// 与 `DshChatWebView` 的配置同一套理由：平台页需要 JS，不需要本地文件，
  /// 手机上双指缩放会让固定布局的网页错位。
  void _configure() {
    unawaited(_controller.setJavaScriptMode(JavaScriptMode.unrestricted));
    // 平台页是白底，避免加载瞬间黑闪。
    unawaited(_controller.setBackgroundColor(Colors.white));
    unawaited(_configureAndroid());
    unawaited(
      _controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _onNavigationRequest,
          onPageStarted: (_) => _armTimeout(),
          onPageFinished: (_) {
            _timeout?.cancel();
            if (!mounted) return;
            setState(() => _loading = false);
          },
          // 只关心主文档错误；子资源（字体/图标/埋点）失败不该让整页变错误。
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame == false) return;
            if (!mounted) return;
            setState(() {
              _loading = false;
              _failed = true;
              _errorText = error.description;
            });
          },
        ),
      ),
    );
  }

  Future<void> _configureAndroid() async {
    final platform = _controller.platform;
    if (platform is! AndroidWebViewController) return;
    try {
      await platform.setAllowFileAccess(false);
      await platform.setAllowContentAccess(false);
      // `enableZoom(false)` → `WebSettings.setSupportZoom(false)`，双指/双击缩放一并失效。
      await platform.enableZoom(false);
    } on Object {
      // 非安卓平台或旧版本没有这些方法：退化为包默认行为。
    }
  }

  /// 只允许与 [LightWebViewPage.url] **同域**的导航；外部域交给系统浏览器。
  Future<NavigationDecision> _onNavigationRequest(NavigationRequest request) async {
    final raw = request.url;
    if (raw.isEmpty || raw.startsWith('about:')) return NavigationDecision.navigate;
    final uri = Uri.tryParse(raw);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.host == widget.url.host) return NavigationDecision.navigate;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      // 没有能处理该 scheme 的应用：直接拒绝，不弹错。
    }
    return NavigationDecision.prevent;
  }

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final t = context.dsw;
    return Scaffold(
      backgroundColor: t.bgPrimary,
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(title: widget.title, colors: colors),
            _LoginNotice(colors: colors),
            Expanded(
              child: Stack(
                children: [
                  if (!_failed) WebViewWidget(controller: _controller),
                  if (_failed) _ErrorPane(message: _errorText ?? '页面加载失败', onRetry: _load),
                  if (_loading && !_failed)
                    const Align(
                      alignment: Alignment.topCenter,
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 页头：左返回 + 居中标题 + 右侧 44×44 关闭按钮。
class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.colors});

  final String title;
  final SettingsHomeColors colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: SettingsHomeMetrics.topBarHeight,
      child: Row(
        children: [
          SizedBox(
            width: SettingsHomeMetrics.topBarHeight,
            height: SettingsHomeMetrics.topBarHeight,
            child: InkWell(
              key: const ValueKey<String>('light-webview-back'),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              onTap: () => Navigator.of(context).maybePop(),
              child: Semantics(
                button: true,
                label: '返回',
                child: Center(
                  child: DswIcon(DswIcons.chevronLeft, size: 18, color: colors.textPrimary),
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
                fontSize: SettingsHomeMetrics.titleFontSize,
                fontWeight: DswTokens.weightSemiBold,
                color: colors.textPrimary,
                height: 1.2,
              ),
            ),
          ),
          SizedBox(
            width: SettingsHomeMetrics.topBarHeight,
            height: SettingsHomeMetrics.topBarHeight,
            child: InkWell(
              key: const ValueKey<String>('light-webview-close'),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              onTap: () => Navigator.of(context).maybePop(),
              child: Semantics(
                button: true,
                label: '关闭',
                child: Center(
                  child: DswIcon(DswIcons.close, size: 18, color: colors.textPrimary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 顶部小字说明：平台页需要用户自己登录（不承诺自动登录）。
class _LoginNotice extends StatelessWidget {
  const _LoginNotice({required this.colors});

  final SettingsHomeColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: colors.placeholderFill,
      padding: const EdgeInsets.symmetric(
        horizontal: DswTokens.space16,
        vertical: DswTokens.space8,
      ),
      child: Text(
        kLightWebViewLoginNotice,
        style: TextStyle(
          fontSize: DswTokens.fontSizeXxs,
          fontWeight: DswTokens.weightRegular,
          color: colors.textSecondary,
          height: 1.4,
        ),
      ),
    );
  }
}

/// 加载失败面板：说明 + 重试（不静默留白）。
class _ErrorPane extends StatelessWidget {
  const _ErrorPane({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(DswTokens.space24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: DswTokens.fontSizeXs, color: colors.textSecondary, height: 1.5),
            ),
            const SizedBox(height: DswTokens.space16),
            SizedBox(
              width: 140,
              height: SettingsHomeMetrics.buttonHeight,
              child: Material(
                color: colors.cardFill,
                borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
                child: InkWell(
                  onTap: onRetry,
                  borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
                      border: Border.all(color: colors.sheetButtonBorder),
                    ),
                    child: Text(
                      '重新加载',
                      style: TextStyle(
                        fontSize: DswTokens.fontSizeS,
                        fontWeight: DswTokens.weightSemiBold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
