/// [SessionSwitcher] 的切换策略：幂等短路 / 轮询等待行出现 / 单次 reload 兜底 /
/// 用户接管即停。
///
/// 0.1.3 修的 bug 是「新建会话后聊天页一直刷新」：
/// `onPageReady(force: true)` → 点不到新会话行 → reload → 又 `onPageReady` →
/// 再点不到 → 再 reload，无界。所以这里的断言集中在**循环必须终止**：
/// * 已是当前会话 → 一次 JS 求值都不多做（更不 reload）；
/// * 行还没渲染 → 轮询等待，不立刻 reload；
/// * 等不到 → reload **一次**，同一目标第二次 switchTo 不再 reload；
/// * 用户碰了页面 → 放弃自动切换。
library;

// `webview_flutter_platform_interface` 是 `webview_flutter` 的传递依赖，
// 为了在测试里落地一个假平台实现必须直接 import。
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'package:deepseek_harness_r/chat/session_switcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 一条「脚本特征子串 → 按次返回」的应答规则。
class Reply {
  Reply(this.needle, this.values);

  final String needle;
  final List<Object?> values;
  int index = 0;

  Object? next() {
    final Object? value = values[index];
    if (index < values.length - 1) index++;
    return value;
  }
}

/// 可编排的假平台 WebView：记录调用、按脚本内容回答 JS 求值。
class FakePlatformWebViewController extends PlatformWebViewController {
  FakePlatformWebViewController()
    : super.implementation(const PlatformWebViewControllerCreationParams());

  /// 每次 `runJavaScriptReturningResult` 收到的脚本（按顺序）。
  final List<String> jsCalls = <String>[];

  /// 普通 `runJavaScript`（CSS 注入走这条）收到的脚本。
  final List<String> runJsCalls = <String>[];

  /// `reload()` 次数。
  int reloadCount = 0;

  /// 脚本特征子串 → 返回值；按插入顺序匹配。
  final List<Reply> replies = <Reply>[];

  /// 未命中任何 needle 时抛错（模拟「页面没有这个入口 / 抛异常」）。
  bool throwOnUnknown = false;

  /// 固定返回（可连续多个值，用尽后重复最后一个）。
  void on(String needle, Object? value) => replies.add(Reply(needle, <Object?>[value]));

  /// 按次返回：第 n 次命中返回 `values[n]`，用尽后重复最后一项。
  ///
  /// 用它模拟「第 3 次查询时新会话行才出现」这类时序。
  void onSeq(String needle, List<Object?> values) => replies.add(Reply(needle, values));

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    jsCalls.add(javaScript);
    for (final Reply reply in replies) {
      if (javaScript.contains(reply.needle)) return reply.next()!;
    }
    if (throwOnUnknown) throw Exception('unexpected js: $javaScript');
    return '';
  }

  @override
  Future<void> runJavaScript(String javaScript) async {
    runJsCalls.add(javaScript);
  }

  @override
  Future<void> reload() async {
    reloadCount++;
  }
}

/// 行存在性探测脚本的特征子串（[kRowExistsJsTemplate] 的三元返回）。
const String kRowExistsNeedle = '=== null ? 0 : 1';

/// 当前选中行探测脚本的特征子串（[kCurrentSessionJs]）。
const String kCurrentSessionNeedle = '[aria-selected="true"]';

SessionSwitcher switcherFor(
  FakePlatformWebViewController fake, {
  Duration settle = const Duration(milliseconds: 120),
  Duration poll = const Duration(milliseconds: 10),
  Duration reloadTimeout = const Duration(milliseconds: 400),
  Duration rowWait = const Duration(milliseconds: 80),
  Future<void> Function()? cssInjector,
}) {
  return SessionSwitcher(
    WebViewController.fromPlatform(fake),
    cssInjector: cssInjector,
    clickSettleTimeout: settle,
    pollInterval: poll,
    reloadTimeout: reloadTimeout,
    rowWaitTimeout: rowWait,
  );
}

void main() {
  group('probe', () {
    test('页面就绪（返回 1）时为 true', () async {
      final fake = FakePlatformWebViewController()..on('[class*="mainPanel"]', 1);
      expect(await switcherFor(fake).probe(), isTrue);
      expect(fake.jsCalls.single, contains('data-row-key'));
    });

    test('页面未就绪（返回 0）时为 false', () async {
      final fake = FakePlatformWebViewController()..on('[class*="mainPanel"]', 0);
      expect(await switcherFor(fake).probe(), isFalse);
    });

    test('JS 求值抛错时为 false（不抛给上层）', () async {
      final fake = FakePlatformWebViewController()..throwOnUnknown = true;
      expect(await switcherFor(fake).probe(), isFalse);
    });

    test('布尔/字符串返回值也能识别', () async {
      final fake = FakePlatformWebViewController()..on('[class*="mainPanel"]', '1');
      expect(await switcherFor(fake).probe(), isTrue);
    });
  });

  group('showsSession：判定「WebView 当前显示的会话」', () {
    test('选中行 data-row-key 与目标一致 → true', () async {
      final fake = FakePlatformWebViewController()
        ..on(kCurrentSessionNeedle, 'session:sess-1');
      expect(await switcherFor(fake).showsSession('sess-1'), isTrue);
    });

    test('选中行是别的会话 / 没有选中行 → false', () async {
      final fake = FakePlatformWebViewController()
        ..on(kCurrentSessionNeedle, 'session:other');
      expect(await switcherFor(fake).showsSession('sess-1'), isFalse);

      final empty = FakePlatformWebViewController();
      expect(await switcherFor(empty).showsSession('sess-1'), isFalse);
    });

    test('JS 抛错 / 空 id → false（不抛给上层）', () async {
      final throwing = FakePlatformWebViewController()..throwOnUnknown = true;
      expect(await switcherFor(throwing).showsSession('sess-1'), isFalse);

      final fake = FakePlatformWebViewController();
      expect(await switcherFor(fake).showsSession('  '), isFalse);
      expect(fake.jsCalls, isEmpty);
    });
  });

  group('switchTo：幂等（不重复动作）', () {
    test('目标会话已在 DOM 且已选中 → 不点击、不 reload', () async {
      final fake = FakePlatformWebViewController()
        ..on(kCurrentSessionNeedle, 'session:sess-1')
        ..on('row.click()', 1);

      final ok = await switcherFor(fake).switchTo('sess-1');

      expect(ok, isTrue);
      expect(fake.reloadCount, 0);
      expect(
        fake.jsCalls.any((String js) => js.contains('row.click()')),
        isFalse,
        reason: '已经是当前会话时不该再点',
      );
      // 只有一次「当前会话是谁」的求值。
      expect(fake.jsCalls.length, 1);
    });

    test('同一目标第二次 switchTo 不再 reload（_reloadedFor 封顶）', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 0) // 行永远不出现 → 每次都走到兜底
        ..on('localStorage.setItem', 1)
        ..on('document.readyState', 1)
        ..on('return row.getAttribute', 0);

      final switcher = switcherFor(fake);
      expect(await switcher.switchTo('sess-9'), isFalse);
      expect(fake.reloadCount, 1, reason: '第一次失败允许 reload 一次');
      expect(switcher.reloadedFor, 'sess-9');

      final again = await switcher.switchTo('sess-9');
      expect(again, isFalse);
      expect(fake.reloadCount, 1, reason: '同一目标第二次绝不 reload，否则就是无界循环');
    });

    test('换一个目标时重新获得一次 reload 机会', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 0)
        ..on('localStorage.setItem', 1)
        ..on('document.readyState', 1)
        ..on('return row.getAttribute', 0);

      final switcher = switcherFor(fake);
      expect(await switcher.switchTo('sess-a'), isFalse);
      expect(await switcher.switchTo('sess-b'), isFalse);
      expect(fake.reloadCount, 2);
      expect(switcher.reloadedFor, 'sess-b');
    });
  });

  group('switchTo：轮询等待行出现', () {
    test('行不存在 → 先轮询等待，第 3 次查询出现后点击成功', () async {
      final fake = FakePlatformWebViewController()
        // 前两次查不到，第 3 次开始有。
        ..onSeq(kRowExistsNeedle, <Object?>[0, 0, 1])
        ..on('row.click()', 1)
        ..on('return row.getAttribute', 1);

      final ok = await switcherFor(fake).switchTo('sess-new');

      expect(ok, isTrue);
      expect(fake.reloadCount, 0, reason: '行最终出现了，不该 reload');
      final int rowChecks = fake.jsCalls
          .where((String js) => js.contains('=== null ? 0 : 1'))
          .length;
      expect(rowChecks, 3, reason: '查到第 3 次才出现');
      expect(
        fake.jsCalls.any((String js) => js.contains('row.click()')),
        isTrue,
      );
      // 点击发生在轮询之后（行出现之后才点）。
      final int clickIndex = fake.jsCalls.indexWhere(
        (String js) => js.contains('row.click()'),
      );
      final int lastCheckIndex = fake.jsCalls.lastIndexWhere(
        (String js) => js.contains('=== null ? 0 : 1'),
      );
      expect(clickIndex, greaterThan(lastCheckIndex));
    });

    test('轮询期间等待时长用真实计时器推进（不是空转）', () async {
      final fake = FakePlatformWebViewController()
        ..onSeq(kRowExistsNeedle, <Object?>[0, 0, 1])
        ..on('row.click()', 1)
        ..on('return row.getAttribute', 1);

      final Stopwatch watch = Stopwatch()..start();
      await switcherFor(
        fake,
        poll: const Duration(milliseconds: 30),
      ).switchTo('sess-slow');
      watch.stop();

      expect(
        watch.elapsedMilliseconds,
        greaterThanOrEqualTo(50),
        reason: '两次 30ms 轮询之间必须真的等待',
      );
    });
  });

  group('switchTo：单次 reload 兜底', () {
    test('轮询超时 → 写 localStorage + reload 一次 + 重载后确认选中', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 0)
        ..on('localStorage.setItem', 1)
        ..on('document.readyState', 1)
        ..on('return row.getAttribute', 1);

      var cssInjected = false;
      final switcher = switcherFor(
        fake,
        cssInjector: () async => cssInjected = true,
      );
      final ok = await switcher.switchTo('sess-4');

      expect(ok, isTrue);
      expect(fake.reloadCount, 1);
      expect(switcher.reloadedFor, 'sess-4');
      expect(cssInjected, isTrue, reason: '重载后要重新注入隐藏侧边栏的 CSS');

      final persist = fake.jsCalls.firstWhere(
        (String js) => js.contains('localStorage.setItem'),
      );
      expect(persist, contains('dsh.sessions.current'));
      expect(persist, contains('sess-4'));
    });

    test('点击了但从未变成选中 → 落回兜底并重载（只一次）', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 1)
        ..on('row.click()', 1)
        ..on('localStorage.setItem', 1)
        ..on('return row.getAttribute', 0)
        ..on('document.readyState', 1);

      final ok = await switcherFor(fake).switchTo('sess-3');

      expect(fake.reloadCount, 1, reason: 'JS 失败应走兜底重载');
      expect(ok, isFalse, reason: '重载后仍未选中，如实返回 false');
      // 页面已经成功重载，官方 restoreSelection 会自己重写该槽位，
      // 此时清键会覆盖官方的有效状态，所以只在「重载超时」分支清理。
      expect(
        fake.jsCalls.any((String js) => js.contains('removeItem')),
        isFalse,
      );
    });

    test('写 localStorage 失败 → 明确返回 false，不重载', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 1)
        ..on('row.click()', 0)
        ..on('localStorage.setItem', 0);

      final ok = await switcherFor(fake).switchTo('sess-5');

      expect(ok, isFalse);
      expect(fake.reloadCount, 0);
    });

    test('重载后页面一直没就绪 → 超时返回 false 并清理槽位', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 0)
        ..on('localStorage.setItem', 1)
        ..on('document.readyState', 0);

      final ok = await switcherFor(
        fake,
        reloadTimeout: const Duration(milliseconds: 120),
        poll: const Duration(milliseconds: 10),
      ).switchTo('sess-6');

      expect(ok, isFalse);
      expect(
        fake.jsCalls.any((String js) => js.contains('removeItem')),
        isTrue,
      );
    });

    test('JS 求值整体抛错 → 不 reload，最终 false', () async {
      final fake = FakePlatformWebViewController()..throwOnUnknown = true;
      final ok = await switcherFor(fake).switchTo('sess-7');
      expect(ok, isFalse);
      expect(fake.reloadCount, 0, reason: '读不到状态时不该盲 reload');
    });
  });

  group('用户一碰即停（dsh-Go takeOver 的对应）', () {
    test('轮询期间用户触摸 → 放弃自动切换，不点击也不 reload', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 0)
        ..on('row.click()', 1)
        ..on('localStorage.setItem', 1);

      final switcher = switcherFor(
        fake,
        poll: const Duration(milliseconds: 20),
        rowWait: const Duration(seconds: 5), // 长到足够被打断
      );
      final Future<bool> pending = switcher.switchTo('sess-touch');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      switcher.cancelAutoSwitch();
      final bool ok = await pending;

      expect(ok, isFalse);
      expect(switcher.userTookOver, isTrue);
      expect(fake.reloadCount, 0, reason: '用户接管时不许 reload 覆盖他看的页面');
      expect(
        fake.jsCalls.any((String js) => js.contains('row.click()')),
        isFalse,
      );
    });

    test('resumeAutoSwitch 后自动切换恢复工作', () async {
      final fake = FakePlatformWebViewController()
        ..on(kRowExistsNeedle, 1)
        ..on('row.click()', 1)
        ..on('return row.getAttribute', 1);

      final switcher = switcherFor(fake);
      switcher.cancelAutoSwitch();
      expect(switcher.userTookOver, isTrue);
      // switchTo 自己会 resume（用户新一轮点击）。
      expect(await switcher.switchTo('sess-x'), isTrue);
      expect(switcher.userTookOver, isFalse);
    });
  });

  // ── B1：新建会话不走「API 建 + switchTo」，而是点官方「新会话」按钮 ────────

  group('startNewSession（B1：点官方侧栏的新会话按钮）', () {
    /// 读当前会话的脚本（[kNewSessionProbeJs]）的特征子串。
    const String probeNeedle = "stored.sessionId ? ('session:' + stored.sessionId)";

    /// 点新会话按钮脚本（[kStartNewSessionJs]）的特征子串。
    const String clickNeedle = 'button.click()';

    test('点到按钮 + 官方切到新会话 → 返回新 id，且**不 reload、不调建会话 API**', () async {
      final fake = FakePlatformWebViewController()
        ..on(clickNeedle, 1)
        ..onSeq(probeNeedle, <Object?>['session:old', 'session:old', 'session:new']);

      final switcher = switcherFor(fake, poll: const Duration(milliseconds: 5));
      final String? id = await switcher.startNewSession(before: 'old');

      expect(id, 'new', reason: '返回官方自己切过去的新会话 id');
      expect(fake.reloadCount, 0, reason: 'B1：新建绝不 reload（旧链路的超时来源）');
      // 点按钮的脚本用了官方的 `button[class*="newSession"]` 选择器。
      final String clickJs = fake.jsCalls.firstWhere((String js) => js.contains(clickNeedle));
      expect(clickJs, contains('newSession'));
      expect(clickJs, contains('新会话'), reason: 'aria-label 兜底文案');
      // 没有任何「等新会话行出现」的轮询（旧链路 5s 超时的来源）。
      expect(fake.jsCalls.any((String js) => js.contains(kRowExistsNeedle)), isFalse);
    });

    test('找不到「新会话」按钮（返回 0）→ null，不轮询', () async {
      final fake = FakePlatformWebViewController()..on(clickNeedle, 0);
      final switcher = switcherFor(fake, poll: const Duration(milliseconds: 5));

      expect(await switcher.startNewSession(before: 'old'), isNull);
      expect(fake.jsCalls, hasLength(1), reason: '只点了那一次，没进入等待');
      expect(fake.reloadCount, 0);
    });

    test('点到了但官方没切过去 → 超时返回 null（不 reload、不报「无法切换」）', () async {
      final fake = FakePlatformWebViewController()
        ..on(clickNeedle, 1)
        ..on(probeNeedle, 'session:old');
      final switcher = switcherFor(fake, poll: const Duration(milliseconds: 5));

      expect(
        await switcher.startNewSession(before: 'old'),
        isNull,
      );
      expect(fake.reloadCount, 0);
    });

    test('未给 before 时先读一次当前会话，相同 id 不算「新建成功」', () async {
      final fake = FakePlatformWebViewController()
        ..on(clickNeedle, 1)
        ..on(probeNeedle, 'session:same');
      final switcher = switcherFor(fake, poll: const Duration(milliseconds: 5));

      expect(await switcher.startNewSession(), isNull);
      // 第一次求值就是读当前会话（before 兜底）。
      expect(fake.jsCalls.first, contains(probeNeedle));
    });

    test('JS 抛错 → null（不抛给上层）', () async {
      final fake = FakePlatformWebViewController()..throwOnUnknown = true;
      expect(await switcherFor(fake).startNewSession(before: 'old'), isNull);
      expect(fake.reloadCount, 0);
    });

    test('用户已接管 → 放弃等待，返回 null', () async {
      final fake = FakePlatformWebViewController()
        ..on(clickNeedle, 1)
        ..on(probeNeedle, 'session:old');
      final switcher = switcherFor(fake, poll: const Duration(milliseconds: 20));

      final Future<String?> pending = switcher.startNewSession(before: 'old');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      switcher.cancelAutoSwitch();

      expect(await pending, isNull);
      expect(fake.reloadCount, 0);
    });

    test('currentSessionId 读 aria-selected 行，去掉 session: 前缀', () async {
      final fake = FakePlatformWebViewController()..on(probeNeedle, '"session:abc"');
      expect(await switcherFor(fake).currentSessionId(), 'abc');

      final empty = FakePlatformWebViewController();
      expect(await switcherFor(empty).currentSessionId(), isNull);
    });
  });

  test('空 id 直接 false，不碰 WebView', () async {
    final fake = FakePlatformWebViewController();
    expect(await switcherFor(fake).switchTo('  '), isFalse);
    expect(fake.jsCalls, isEmpty);
  });
}
