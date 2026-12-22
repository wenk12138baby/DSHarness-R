/// F5：`waitForOfficialSettingsReady` 的等待语义（未就绪时最多等 3s）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:deepseek_harness_r/chat/chat_page.dart' show chatControllerProvider, webViewReadyProvider;
import 'package:deepseek_harness_r/shell/official_settings_providers.dart'
    show kOfficialSettingsReadyTimeout, officialSettingsAvailableProvider, waitForOfficialSettingsReady;

import '../chat/support/fake_webview_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer makeContainer({bool withController = true}) {
    final c = ProviderContainer(
      overrides: <Override>[
        chatControllerProvider.overrideWithValue(
          withController ? WebViewController.fromPlatform(FakePlatformWebViewController()) : null,
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('就绪超时是 3s（用户要求「最多 3s」）', () {
    expect(kOfficialSettingsReadyTimeout, const Duration(seconds: 3));
  });

  test('已经就绪 → 立刻返回 true（不等待）', () async {
    final c = makeContainer();
    c.read(webViewReadyProvider.notifier).markReady();
    expect(c.read(officialSettingsAvailableProvider), isTrue);

    final sw = Stopwatch()..start();
    expect(await waitForOfficialSettingsReady(c), isTrue);
    sw.stop();
    expect(sw.elapsedMilliseconds, lessThan(500), reason: '已就绪不该等');
  });

  test('未就绪 → 等待期间就绪了，立刻返回 true（不用等满 3s）', () async {
    final c = makeContainer();
    expect(c.read(officialSettingsAvailableProvider), isFalse);

    final future = waitForOfficialSettingsReady(c);
    // 模拟 onPageFinished 在 300ms 后才到。
    Timer(const Duration(milliseconds: 60), () => c.read(webViewReadyProvider.notifier).markReady());
    expect(await future, isTrue);
  });

  test('一直未就绪 → 超时返回 false', () async {
    final c = makeContainer();
    expect(
      await waitForOfficialSettingsReady(c, timeout: const Duration(milliseconds: 80)),
      isFalse,
    );
  });

  test('没有 controller（bridge 为 null）→ 超时返回 false', () async {
    final c = makeContainer(withController: false);
    expect(
      await waitForOfficialSettingsReady(c, timeout: const Duration(milliseconds: 50)),
      isFalse,
    );
  });

  test('超时后订阅被释放：再次就绪不会再触发完成，也不会抛', () async {
    final c = makeContainer();
    expect(await waitForOfficialSettingsReady(c, timeout: const Duration(milliseconds: 40)), isFalse);
    // 超时之后才就绪 —— 不应该有任何未捕获异常 / 状态残留。
    c.read(webViewReadyProvider.notifier).markReady();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(c.read(officialSettingsAvailableProvider), isTrue);
  });
}
