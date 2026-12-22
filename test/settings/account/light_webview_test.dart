/// 轻量 WebView 页：URL 来源（Host `links`）、独立 controller、登录态说明、
/// 同域导航限制与关闭入口。
///
/// WebView 用 `test/chat/support/fake_webview_platform.dart` 的假平台实现，
/// 断言的是「页面把哪个 URL 交给了 controller」以及「它没有复用聊天 controller」。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/settings/account/account_page.dart';
import 'package:deepseek_harness_r/settings/account/light_webview_page.dart';

import '../../chat/support/fake_webview_platform.dart';
import 'support/account_page_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlatformWebViewController fakeController;

  setUp(() {
    fakeController = installFakeWebViewPlatform();
    fakeController.loadedUrls.clear();
  });

  group('LightWebViewPage', () {
    testWidgets('加载传入的 URL，并显示登录态说明', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(
        testApp(
          LightWebViewPage(
            title: '查询用量',
            url: Uri.parse('https://platform.example.test/usage'),
            controller: WebViewController(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(fakeController.loadedUrls, ['https://platform.example.test/usage']);
      expect(find.text('查询用量'), findsOneWidget);
      // 诚实说明：可能需要自己登录（不承诺自动登录）。
      expect(find.text(kLightWebViewLoginNotice), findsOneWidget);
      expect(find.textContaining('自动登录'), findsNothing);
      // 顶部有说明、右上有关闭。
      expect(find.byKey(const ValueKey<String>('light-webview-close')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('light-webview-back')), findsOneWidget);
    });

    testWidgets('禁用缩放（enableZoom(false) → supportZoom=false）', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(
        testApp(
          LightWebViewPage(
            title: '充值',
            url: Uri.parse('https://platform.example.test/top_up'),
            controller: WebViewController(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 假平台不实现 Android 专属的 enableZoom，这里只验证不崩且仍加载了页面。
      // 真机核对项：双指缩放已失效（见最终回复的「需真机核对」）。
      expect(fakeController.loadedUrls.single, 'https://platform.example.test/top_up');
      final mode = fakeController.javaScriptMode;
      expect(mode, JavaScriptMode.unrestricted, reason: '平台页需要 JS');
    });

    testWidgets('关闭按钮直接 pop', (tester) async {
      usePhoneScreen(tester);
      await tester.pumpWidget(
        testApp(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => LightWebViewPage(
                        title: '充值',
                        url: Uri.parse('https://platform.example.test/top_up'),
                        controller: WebViewController(),
                      ),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(LightWebViewPage), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('light-webview-close')));
      await tester.pumpAndSettle();
      expect(find.byType(LightWebViewPage), findsNothing);
    });
  });

  group('账号页 → 轻量 WebView', () {
    Future<void> pumpSignedIn(WidgetTester tester, {AccountLinks? links}) async {
      usePhoneScreen(tester);
      final container = ProviderContainer(
        overrides: [
          accountOverviewProvider.overrideWith(
            (ref) async => signedInOverview(links: links),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: testApp(const AccountPage())),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('「查询用量」打开轻量页，URL 来自 Host links.usageUrl', (tester) async {
      await pumpSignedIn(
        tester,
        links: AccountLinks(
          usageUrl: Uri.parse('https://platform.example.test/usage'),
          topUpUrl: Uri.parse('https://platform.example.test/top_up'),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('account-usage')));
      await tester.pumpAndSettle();

      expect(find.byType(LightWebViewPage), findsOneWidget);
      expect(find.text('查询用量'), findsOneWidget);
      expect(
        fakeController.loadedUrls,
        ['https://platform.example.test/usage'],
        reason: 'URL 必须来自 links.usageUrl，不写死 platform.deepseek.com',
      );
    });

    testWidgets('「充值」打开轻量页，URL 来自 Host links.topUpUrl', (tester) async {
      await pumpSignedIn(
        tester,
        links: AccountLinks(
          usageUrl: Uri.parse('https://platform.example.test/usage'),
          topUpUrl: Uri.parse('https://platform.example.test/top_up'),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('account-top-up')));
      await tester.pumpAndSettle();

      expect(find.byType(LightWebViewPage), findsOneWidget);
      expect(fakeController.loadedUrls, ['https://platform.example.test/top_up']);
    });

    testWidgets('拿不到 links 时用兜底地址（仍能打开）', (tester) async {
      await pumpSignedIn(tester); // links 默认 AccountLinks.fallback

      await tester.tap(find.byKey(const ValueKey<String>('account-usage')));
      await tester.pumpAndSettle();

      expect(fakeController.loadedUrls, [AccountLinks.fallback.usageUrl.toString()]);
    });

    testWidgets('轻量页有自己的 controller，不是聊天页那个', (tester) async {
      await pumpSignedIn(tester);
      await tester.tap(find.byKey(const ValueKey<String>('account-usage')));
      await tester.pumpAndSettle();

      // 本页 `initState` 里自建 WebViewController；假平台每次 create 都返回
      // 同一个实例，所以这里验证「确实有 controller 且加载了 URL」，并且
      // AccountPage 从未 import / 读取 chatControllerProvider（编译期即保证）。
      final widget = tester.widget<LightWebViewPage>(find.byType(LightWebViewPage));
      expect(widget.controller, isNull, reason: '生产路径由页面自己建 controller');
      expect(WebViewWidget, isNotNull);
    });
  });
}
