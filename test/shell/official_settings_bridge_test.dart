/// 官方面板桥（视觉欺骗）的单元测试：JS 选择器 / 就绪判定 / channel 解析 / 过滤。
///
/// 这一层不跑 UI：直接拿一个假 `WebViewController` 打 JS，断言
/// * 每条脚本用的选择器与官方源码一致（`aria-haspopup="dialog"` /
///   `navCell` / `navLabel` / `data-shortcut-modal="settings"`）；
/// * 「隐藏而非关闭」只改 `visibility`，**不会**去点官方关闭按钮；
/// * `dshrSettingsChannel` 的载荷解析与「官方 5 个分区」过滤。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:deepseek_harness_r/api/sidebar_registry.dart' show kPanelLabelAliases;
import 'package:deepseek_harness_r/shell/official_settings_bridge.dart';

import '../chat/support/fake_webview_platform.dart';

/// 假 controller：记录所有 JS，并在收到「上报清单」脚本时把消息塞给 hub。
class _HubFeedingController extends FakePlatformWebViewController {
  _HubFeedingController({this.onJsOverride});

  /// 自定义返回值（默认一切返回 1）。
  Object? Function(String js)? onJsOverride;

  SettingsChannelHub? hub;

  /// 收到上报脚本时 mock 回给 Dart 的分区清单。
  List<String> sections = const <String>[];

  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async {
    jsCalls.add(javaScript);
    jsResultCalls.add(javaScript);
    final override = onJsOverride;
    if (override != null) return override(javaScript) ?? 1;
    // 默认按脚本语义返回，模拟真机 happy path。
    if (javaScript == kSettingsOpenStep1DrawerJs) return 'toggled rect=28x28';
    if (javaScript == kSettingsOpenMenuJs) return 'clicked label=menu';
    if (javaScript == kSettingsClickMenuItemJs) return 'clicked-setting texts=设置';
    return 1;
  }

  @override
  Future<void> runJavaScript(String javaScript) async {
    jsCalls.add(javaScript);
    if (javaScript.contains('dshrSettingsChannel') && hub != null) {
      hub!.add(jsonEncode(<String, Object?>{'labels': sections, 'active': ''}));
    }
  }
}

/// 造一个桥 + 假 controller（每次调用自动还原平台实现）。
({OfficialSettingsBridge bridge, _HubFeedingController controller}) makeBridge({
  Object? Function(String js)? onJs,
  List<String> sections = const <String>[],
  SettingsChannelHub? hub,
  int attempts = 3,
}) {
  final previous = WebViewPlatform.instance;
  final controller = _HubFeedingController(onJsOverride: onJs)
    ..sections = sections;
  WebViewPlatform.instance = FakeWebViewPlatform(controller: controller);
  addTearDown(() {
    if (previous != null) WebViewPlatform.instance = previous;
  });
  final realHub = hub ?? SettingsChannelHub();
  controller.hub = realHub;
  if (hub == null) addTearDown(realHub.dispose);
  return (
    bridge: OfficialSettingsBridge(
      controller: WebViewController.fromPlatform(controller),
      hub: realHub,
      pollInterval: Duration.zero,
      pollAttempts: attempts,
    ),
    controller: controller,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ── JS 选择器（每条都对应官方源码锚点）──────────────────────────────────

  group('JS 选择器与官方源码对齐', () {
    test('打开面板：先开抽屉（inert）再两步点账号菜单（web:linux 无快捷键绑定）', () {
      // 0.1.20 真机 adb 取证：窄屏下 sidebarCol 带 inert，inert 子树内 click 不派发
      // 到 React；官方「打开侧边栏」按钮在 [data-shell-leading] 里。
      // 所以必须先点抽屉开关，再点账号菜单，再点菜单项「设置」。
      expect(kSettingsOpenStep1DrawerJs, contains('data-shell-leading'));
      expect(kSettingsOpenStep1DrawerJs, contains('inert'));
      expect(kSettingsOpenMenuJs, contains('aria-label='));
      expect(kSettingsClickMenuItemJs, contains('[role="menuitem"]'));
      expect(kSettingsClickMenuItemJs, contains("text === '设置'"));
    });

    test('面板锚点：`data-shortcut-modal="settings"`（SettingsRoot.tsx:73）', () {
      expect(kSettingsPanelProbeJs, contains('[data-shortcut-modal="settings"]'));
      // 选分区 / 隐藏 / 关闭三条脚本都先查同一个锚点。
      for (final String js in <String>[
        kSettingsSelectJsTemplate,
        kSettingsVisibilityJsTemplate,
        kSettingsCloseJs,
        kSettingsReportSectionsJs,
      ]) {
        expect(js, contains('[data-shortcut-modal="settings"]'));
      }
    });

    test('直达分区：`nav [class*="navCell"]` + `.navLabel`（SettingsRoot.tsx:81-97）', () {
      expect(kSettingsSelectJsTemplate, contains('nav [class*="navCell"]'));
      expect(kSettingsSelectJsTemplate, contains('[class*="navLabel"]'));
      // 点的是 cell 本身（官方 onClick 在 button 上）。
      expect(kSettingsSelectJsTemplate, contains('cells[i].click()'));
    });

    test('关闭面板：点 `button[class*="close"]`（SettingsRoot.tsx:99-104）', () {
      expect(kSettingsCloseJs, contains('button[class*="close"]'));
      expect(kSettingsCloseJs, contains('panel.querySelector'));
    });

    test('隐藏：只改 `visibility` / `pointerEvents`，不点关闭', () {
      final js = kSettingsVisibilityJsTemplate.replaceFirst('__DSHR_VISIBLE__', jsonEncode('hidden'));
      expect(js, contains('style.visibility'));
      expect(js, contains("'hidden'"));
      expect(js, contains('pointerEvents'));
      expect(js, isNot(contains('.click()')));
    });

    test('藏顶部 CSS：塌缩 title / header / nav 三席，给 options 让出 padding-top', () {
      expect(kSettingsFocusCss, contains('[class*="navTitle"]'));
      expect(kSettingsFocusCss, contains('> [class*="header"]'));
      expect(kSettingsFocusCss, contains('> [class*="nav"]'));
      expect(kSettingsFocusCss, contains('> [class*="options"]'));
      expect(kSettingsFocusCss, contains('padding-top: ${kOfficialSettingsHeaderHeight.toInt()}px'));
      // 只在设置场景生效的前提：所有规则都挂在面板根上。
      expect(kSettingsFocusCss, contains('[data-shortcut-modal="settings"]'));
    });

    test('上报脚本：postMessage 走 `dshrSettingsChannel`，返回同样的 JSON', () {
      expect(kSettingsReportSectionsJs, contains('window.dshrSettingsChannel'));
      expect(kSettingsReportSectionsJs, contains('postMessage(payload)'));
      expect(kSettingsReportSectionsJs, contains("getAttribute('aria-current')"));
      // 不拦截点击（U7 教训）。
      expect(kSettingsReportSectionsJs, isNot(contains('addEventListener')));
      expect(kSettingsReportSectionsJs, isNot(contains('preventDefault')));
      expect(kSettingsReportSectionsJs, isNot(contains('.click()')));
    });
  });

  // ── 打开 / 选 / 显示 / 关闭 ─────────────────────────────────────────────

  group('面板操作', () {
    test('真机：evaluateJavascript 把返回值包成 JSON 引号也能正确解析（0.1.17 根因）', () async {
      // 真机日志：raw=`"clicked label=账号菜单"`（首尾带引号）。0.1.17 因
      // startsWith('clicked') 被引号卡住误判 noTriggerButton。这里锁住修法。
      expect(
        OfficialSettingsBridge.plainString('"clicked label=账号菜单"'),
        'clicked label=账号菜单',
      );
      expect(OfficialSettingsBridge.plainString('"clicked-setting texts=设置"'),
          'clicked-setting texts=设置');
      expect(OfficialSettingsBridge.plainString(null), '');
      final h = makeBridge(
        onJs: (String js) {
          if (js == kSettingsOpenStep1DrawerJs) return '"toggled rect=28x28"';
          if (js == kSettingsOpenMenuJs) return '"clicked label=账号菜单"';
          if (js == kSettingsClickMenuItemJs) return '"clicked-setting texts=设置"';
          return 1; // 面板 probe
        },
      );
      expect(await h.bridge.open(), isTrue);
      expect(h.bridge.panelMounted, isTrue);
    });

    test('open：先开抽屉再点账号菜单 + 面板挂上 DOM → true，并记下 panelMounted', () async {
      final h = makeBridge();
      expect(await h.bridge.open(), isTrue);
      expect(h.bridge.panelMounted, isTrue);
      // 第一步必须先是「打开侧边栏」（inert 解除），再点账号菜单。
      expect(h.controller.jsCalls.any((js) => js == kSettingsOpenStep1DrawerJs), isTrue);
      expect(h.controller.jsCalls.any((js) => js == kSettingsOpenMenuJs), isTrue);
      expect(h.controller.jsCalls.any((js) => js == kSettingsClickMenuItemJs), isTrue);
      expect(h.controller.jsCalls.any((js) => js.contains('[data-shortcut-modal="settings"]')), isTrue);
    });

    test('open：页面里没有触发按钮（脚本返回 0）→ false，不算已挂载', () async {
      final h = makeBridge(onJs: (_) => 0);
      expect(await h.bridge.open(), isFalse);
      expect(h.bridge.panelMounted, isFalse);
    });

    test('enter：藏顶部 → 打开 → 点分区；成功后焦点样式已写入', () async {
      final h = makeBridge();
      expect((await h.bridge.enter(label: '模型')).ok, isTrue);
      expect(h.bridge.focusCssApplied, isTrue);
      expect(h.bridge.panelVisible, isTrue);
      // 写过 `__dshr_settings_focus__` 那条 style。
      expect(h.controller.jsCalls.any((js) => js.contains(kSettingsFocusStyleId)), isTrue);
      // 点过 navCell。
      expect(h.controller.jsCalls.any((js) => js.contains('navCell')), isTrue);
    });

    test('enter：点不到分区 → 失败并给出原因，同时把焦点样式回滚（不留半截状态）', () async {
      final h = makeBridge(
        onJs: (String js) {
          if (js == kSettingsOpenStep1DrawerJs) return 'toggled rect=28x28';
          if (js == kSettingsOpenMenuJs) return 'clicked label=menu';
          if (js == kSettingsClickMenuItemJs) return 'clicked-setting texts=设置';
          if (js.contains('navCell')) return 2; // select 找不到 label
          return 1; // 面板 probe：已挂载
        },
        attempts: 2,
      );
      final result = await h.bridge.enter(label: '不存在的分区');
      expect(result.ok, isFalse);
      // F5：面板在、label 不在 → sectionNotFound（与「面板没打开」分开）。
      expect(result.failure, OfficialSettingsOpenFailure.sectionNotFound);
      expect(h.bridge.focusCssApplied, isFalse);
    });

    test('hide：调 visibility=hidden，**绝不**调 close', () async {
      final h = makeBridge();
      await h.bridge.enter(label: '通用设置');
      h.controller.jsCalls.clear();

      await h.bridge.hide();

      final List<String> calls = h.controller.jsCalls;
      expect(calls.any((js) => js.contains('visibility') && js.contains('hidden')), isTrue);
      expect(calls.any((js) => js.contains('button[class*="close"]')), isFalse,
          reason: '「隐藏而非关闭」：close() 会清 activeId，这里不能碰');
      expect(h.bridge.panelVisible, isFalse);
      // 面板仍然挂载（状态保留）→ 下次只 select，零重载。
      expect(h.bridge.panelMounted, isTrue);
    });

    test('hide 之后再 enter 只 select，不重复打开面板', () async {
      final h = makeBridge();
      await h.bridge.enter(label: '通用设置');
      await h.bridge.hide();
      h.controller.jsCalls.clear();

      await h.bridge.enter(label: '模型');

      // 没有再点打开按钮（面板一直在 DOM 里）。
      expect(h.controller.jsCalls.any((js) => js.contains('aria-haspopup="dialog"')), isFalse);
      expect(h.controller.jsCalls.any((js) => js.contains('navCell')), isTrue);
    });

    test('close：恢复可见 + 点官方关闭按钮，本地标记归零', () async {
      final h = makeBridge();
      await h.bridge.enter(label: '通用设置');
      await h.bridge.close();
      expect(h.controller.jsCalls.any((js) => js.contains('button[class*="close"]')), isTrue);
      expect(h.bridge.panelMounted, isFalse);
      expect(h.bridge.panelVisible, isFalse);
      expect(h.bridge.focusCssApplied, isFalse);
    });

    test('close：面板从没开过 → 只清样式，不 eval 关闭脚本', () async {
      final h = makeBridge();
      await h.bridge.close();
      expect(h.controller.jsCalls.any((js) => js.contains('button[class*="close"]')), isFalse);
    });
  });

  // ── F5：失败原因分类与文案 ──────────────────────────────────────────────

  group('F5 失败原因分三类，文案各不相同', () {
    test('页面里没有触发按钮 → noTriggerButton', () async {
      final h = makeBridge(onJs: (_) => 0, attempts: 2);
      final result = await h.bridge.enter(label: '通用设置');
      expect(result.ok, isFalse);
      expect(result.failure, OfficialSettingsOpenFailure.noTriggerButton);
    });

    test('点了按钮但面板没挂上 DOM → panelNotMounted', () async {
      final h = makeBridge(
        onJs: (String js) {
          if (js == kSettingsOpenStep1DrawerJs) return 'toggled rect=28x28';
          if (js == kSettingsOpenMenuJs) return 'clicked label=menu';
          if (js == kSettingsClickMenuItemJs) return 'clicked-setting texts=设置';
          if (js == kSettingsPanelProbeJs) return 0; // 面板始终没挂载
          return 1;
        },
        attempts: 2,
      );
      final result = await h.bridge.enter(label: '通用设置');
      expect(result.failure, OfficialSettingsOpenFailure.panelNotMounted);
    });

    test('面板在但 label 找不到 → sectionNotFound', () async {
      final h = makeBridge(
        onJs: (String js) {
          if (js == kSettingsOpenStep1DrawerJs) return 'toggled rect=28x28';
          if (js == kSettingsOpenMenuJs) return 'clicked label=menu';
          if (js == kSettingsClickMenuItemJs) return 'clicked-setting texts=设置';
          if (js.contains('navCell')) return 2;
          return 1;
        },
        attempts: 2,
      );
      final result = await h.bridge.enter(label: '不存在的分区');
      expect(result.failure, OfficialSettingsOpenFailure.sectionNotFound);
    });

    test('三种原因的标题 / 说明互不相同，且各自贴合语义', () {
      final notices = [
        for (final f in OfficialSettingsOpenFailure.values) officialSettingsFailureNotice(f),
      ];
      expect(notices.map((n) => n.message).toSet(), hasLength(3), reason: '文案不能三合一');
      expect(notices.map((n) => n.title).toSet().length, greaterThanOrEqualTo(2));

      final missing = officialSettingsFailureNotice(OfficialSettingsOpenFailure.sectionNotFound);
      expect(missing.title, contains('未提供'));
      expect(missing.message, contains('插件'));

      final noTrigger = officialSettingsFailureNotice(OfficialSettingsOpenFailure.noTriggerButton);
      expect(noTrigger.message, contains('尚未就绪'));

      final notMounted = officialSettingsFailureNotice(OfficialSettingsOpenFailure.panelNotMounted);
      expect(notMounted.message, contains('设置面板'));
      expect(notMounted.message, isNot(noTrigger.message));
    });

    test('select 返回码与常量一一对应（0/1/2 三态）', () {
      expect(kSettingsSelectNotMounted, 0);
      expect(kSettingsSelectClicked, 1);
      expect(kSettingsSelectLabelMissing, 2);
      // 面板不在 → 0；label 不在 → 2（不是同一个码，这是 F5 的关键区分）。
      expect(kSettingsSelectJsTemplate, contains('if (panel === null) return 0;'));
      expect(kSettingsSelectJsTemplate, contains('return 2;'));
      expect(kSettingsSelectJsTemplate, contains('return 1;'));
    });
  });

  // ── F5 补充：退出场景时清理 WebView 浮层 ────────────────────────────────

  group('F5 补充 cleanupOverlays', () {
    test('脚本内容：Escape 派发 + 只删 body 直接子浮层 + 不动 #root', () {
      // ① Escape（官方 closeTopModal 监听它）。
      expect(kSettingsCleanupJs, contains("new KeyboardEvent('keydown'"));
      expect(kSettingsCleanupJs, contains("key: 'Escape'"));
      expect(kSettingsCleanupJs, contains('dispatchEvent'));
      // ② 残留浮层按 role 删，且限定 body 直接子节点（`:scope >`）。
      expect(kSettingsCleanupJs, contains('[role="dialog"]'));
      expect(kSettingsCleanupJs, contains('[role="menu"]'));
      expect(kSettingsCleanupJs, contains('[role="listbox"]'));
      expect(kSettingsCleanupJs, contains('document.body.querySelectorAll'));
      expect(kSettingsCleanupJs, contains(':scope >'));
      expect(kSettingsCleanupJs, contains('removeChild'));
      // ③ 设置面板本身不删（只关 / 只藏）。
      expect(kSettingsCleanupJs, contains('data-shortcut-modal'));
      expect(kSettingsCleanupJs, isNot(contains('getElementById("root")')));
      expect(kSettingsCleanupJs, isNot(contains("getElementById('root')")));
      // ④ 清掉我们注入的 focus 样式。
      expect(kSettingsCleanupJs, contains('__DSHR_FOCUS_ID__'));
    });

    test('cleanupOverlays：把清掉的浮层数带回来，并把本地标记归零', () async {
      final h = makeBridge();
      await h.bridge.enter(label: '通用设置');
      expect(h.bridge.panelMounted, isTrue);
      h.controller.jsCalls.clear();

      // 假 controller 默认对一切返回 1 → 相当于「清掉 1 个浮层」。
      final count = await h.bridge.cleanupOverlays();
      expect(count, 1);
      // focus 样式 id 被正确塞进脚本。
      expect(h.controller.jsCalls.any((js) => js.contains(kSettingsFocusStyleId)), isTrue);
      expect(h.bridge.panelMounted, isFalse);
      expect(h.bridge.focusCssApplied, isFalse);
    });

    test('cleanupOverlays：没有浮层（返回 0）时不动本地标记，也不抛', () async {
      final h = makeBridge();
      await h.bridge.enter(label: '通用设置');
      expect(h.bridge.panelMounted, isTrue);
      // 之后再让所有 JS 返回 0（= 已经没有任何浮层需要清）。
      h.controller.onJsOverride = (_) => 0;
      final count = await h.bridge.cleanupOverlays();
      expect(count, 0);
      expect(h.bridge.panelMounted, isTrue, reason: '0 = 什么都没清，标记不该乱改');
    });

    test('cleanupOverlays：页面已换 / JS 抛异常 → 返回 0，不上抛', () async {
      final h = makeBridge();
      // 模拟 runJavaScriptReturningResult 全部失败。
      h.controller.onJsOverride = (_) => throw StateError('page gone');
      expect(await h.bridge.cleanupOverlays(), 0);
      expect(h.bridge.panelMounted, isFalse);
    });
  });

  // ── channel 载荷解析 ────────────────────────────────────────────────────

  group('channel 消息解析', () {
    test('合法载荷 → SectionEntry 列表（顺序 = DOM 顺序）', () {
      final parsed = OfficialSettingsBridge.parseSectionsMessage(
        jsonEncode(<String, Object?>{
          'labels': <String>['通用设置', '模型', '我的插件'],
          'active': '模型',
        }),
      );
      expect(parsed, isNotNull);
      expect(parsed!.map((e) => e.label), ['通用设置', '模型', '我的插件']);
      expect(parsed.map((e) => e.order), [0, 1, 2]);
    });

    test('空串 / 非 JSON / 结构不对 / 空清单 → null（静默忽略，不抛）', () {
      expect(OfficialSettingsBridge.parseSectionsMessage(''), isNull);
      expect(OfficialSettingsBridge.parseSectionsMessage('not json'), isNull);
      expect(OfficialSettingsBridge.parseSectionsMessage('[]'), isNull);
      expect(OfficialSettingsBridge.parseSectionsMessage('{"foo":1}'), isNull);
      expect(OfficialSettingsBridge.parseSectionsMessage('{"labels":[]}'), isNull);
      expect(OfficialSettingsBridge.parseSectionsMessage('{"labels":["  ",""]}'), isNull);
    });
  });

  // ── 官方 / 第三方过滤 ───────────────────────────────────────────────────

  group('分区清单过滤（官方 5 个固定分区被排除）', () {
    List<String> thirdPartyOf(List<String> labels) {
      final all = [
        for (var i = 0; i < labels.length; i++)
          OfficialSectionEntry(id: 'panel:${labels[i]}', label: labels[i], order: i),
      ];
      return OfficialSettingsBridge.filterThirdPartySections(all).map((e) => e.label).toList();
    }

    test('官方五个（中文）全部被排除', () {
      expect(
        thirdPartyOf(['通用设置', '模型', '内置插件', 'Agent 预设', '账号与余额']),
        isEmpty,
      );
    });

    test('官方五个（英文 / 日文）同样被排除（label 跟随官方语言）', () {
      expect(
        thirdPartyOf(['General', 'Models', 'Built-in plugins', 'Agent presets', 'Account']),
        isEmpty,
      );
      expect(
        thirdPartyOf(['一般', 'モデル', '組み込みプラグイン', 'エージェントプリセット', 'アカウント']),
        isEmpty,
      );
    });

    test('官方侧栏面板 label（kPanelLabelAliases）也被排除', () {
      final aliases = kPanelLabelAliases.values.expand((a) => a).toList();
      expect(aliases, isNotEmpty);
      expect(thirdPartyOf(aliases), isEmpty);
    });

    test('剩下的就是第三方插件，按 DOM 顺序、id 带 third-party: 前缀', () {
      final all = [
        const OfficialSectionEntry(id: 'p0', label: '通用设置', order: 0),
        const OfficialSectionEntry(id: 'p1', label: '我的插件', order: 1),
        const OfficialSectionEntry(id: 'p2', label: '模型', order: 2),
        const OfficialSectionEntry(id: 'p3', label: '统计面板', order: 3),
      ];
      final third = OfficialSettingsBridge.filterThirdPartySections(all);
      expect(third.map((e) => e.label), ['我的插件', '统计面板']);
      expect(third.map((e) => e.id), ['third-party:我的插件', 'third-party:统计面板']);
      expect(third.map((e) => e.order), [0, 1]);
    });
  });

  // ── fetchSections（临时隐藏 → 打开 → 轮询 → 读 → 关）──────────────────

  group('fetchSections 取清单', () {
    test('返回过滤后的第三方分区，并回滚临时隐藏样式 + 关面板', () async {
      final h = makeBridge(
        sections: <String>['通用设置', '模型', '内置插件', 'Agent 预设', '账号与余额', '我的插件'],
      );
      final result = await h.bridge.fetchSections();

      expect(result.map((e) => e.label), ['我的插件']);
      // 临时隐藏样式被写进去过，也被清掉。
      final probeWrites = h.controller.jsCalls
          .where((js) => js.contains(kSettingsProbeStyleId))
          .toList();
      expect(probeWrites, isNotEmpty);
      expect(probeWrites.last, contains('var css = ""'));
      // 收尾点了官方关闭（取完清单回到干净态）。
      expect(h.controller.jsCalls.any((js) => js.contains('button[class*="close"]')), isTrue);
      expect(h.bridge.panelMounted, isFalse);
    });

    test('只有官方分区 → 空列表（页面据此显示空态）', () async {
      final h = makeBridge(sections: <String>['通用设置', '模型']);
      expect(await h.bridge.fetchSections(), isEmpty);
    });

    test('读不到清单 → OfficialSettingsException（页面显示可重试的提示）', () async {
      final h = makeBridge(onJs: (String js) => js.contains('[data-shortcut-modal="settings"]') ? 0 : 1);
      await expectLater(
        h.bridge.fetchSections(),
        throwsA(isA<OfficialSettingsException>()),
      );
    });
  });
}
