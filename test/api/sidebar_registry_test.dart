import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/sidebar_registry.dart';

/// `GET /dsh-go/v1/inventory` 的形状（`BridgeInventory.fromJson` 的入参）。
Map<String, Object?> bridgeJson({
  Map<String, Object?>? slots,
  List<Map<String, Object?>> packages = const [],
}) => {
  'v': 1,
  'release': {'version': '0.2.2-rc.5', 'commit': 'abc'},
  'bootRev': 'rev-1',
  'packages': packages,
  'slots': ?slots,
  'routeGuard': true,
};

void main() {
  group('panelsFromBridgeInventory', () {
    test('用真实槽位占用表的 cell / order / label', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.panellist': [
              {'package': '@deepseek-ai/dsh-client-ui-plugin-manager', 'cell': 'plugins', 'order': 0, 'label': {'zh': '插件'}},
              {'package': '@deepseek-ai/dsh-client-ui-schedule', 'cell': 'schedules', 'order': 10, 'label': {'zh': '自动化任务'}},
            ],
          },
        ),
      )!;
      final panels = panelsFromBridgeInventory(bridge);
      expect(panels.map((p) => p.id), ['plugins', 'schedules']);
      expect(panels.map((p) => p.order), [0, 10]);
      expect(panels.map((p) => p.label), ['插件', '自动化任务']);
      expect(panels.every((p) => p.source == 'bridge'), isTrue);
    });

    test('按 order 升序，即使桥接顺序相反', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.panellist': [
              {'package': 'p-schedule', 'cell': 'schedules', 'order': 10},
              {'package': 'p-plugins', 'cell': 'plugins', 'order': 0},
            ],
          },
        ),
      )!;
      expect(panelsFromBridgeInventory(bridge).map((p) => p.id), ['plugins', 'schedules']);
    });

    test('label 缺失时退回静态表，未知 id 退回 id 本身', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.panellist': [
              {'package': 'a', 'cell': 'plugins', 'order': 0},
              {'package': 'b', 'cell': 'memory', 'order': 20},
            ],
          },
        ),
      )!;
      final panels = panelsFromBridgeInventory(bridge);
      expect(panels.first.label, '插件');
      expect(panels.last.label, 'memory', reason: '未知面板没有本地化文案');
    });

    test('locale 影响 label 解析', () {
      final json = bridgeJson(
        slots: {
          'sidebar.panellist': [
            {'package': 'a', 'cell': 'plugins', 'order': 0, 'label': {'zh': '插件', 'en': 'Plugins'}},
          ],
        },
      );
      expect(panelsFromBridgeInventory(BridgeInventory.fromJson(json)!, locale: 'en').single.label, 'Plugins');
      expect(panelsFromBridgeInventory(BridgeInventory.fromJson(json)!).single.label, '插件');
    });

    test('槽位表缺失时退回 packages[].panels（只有 id）', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          packages: [
            {'name': '@deepseek-ai/dsh-client-ui-plugin-manager', 'hasClient': true, 'panels': ['plugins']},
            {'name': '@deepseek-ai/dsh-client-ui-schedule', 'hasClient': true, 'panels': ['schedules']},
          ],
        ),
      )!;
      expect(bridge.slots, isNull);
      final panels = panelsFromBridgeInventory(bridge);
      expect(panels.map((p) => p.id), ['plugins', 'schedules']);
      expect(panels.map((p) => p.order), [0, 10], reason: 'order 取静态表');
      expect(panels.map((p) => p.label), ['插件', '自动化任务']);
    });

    test('槽位为空且没有 packages 面板时返回空列表', () {
      final bridge = BridgeInventory.fromJson(bridgeJson(slots: {'sidebar.panellist': <Object?>[]}))!;
      expect(panelsFromBridgeInventory(bridge), isEmpty);
    });

    test('cell 缺失时退回 package 名作为 id', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.panellist': [
              {'package': 'some-panel-package', 'order': 5},
            ],
          },
        ),
      )!;
      expect(panelsFromBridgeInventory(bridge).single.id, 'some-panel-package');
    });
  });

  group('buildPanelOpenScript（F2：多语言文案 + 专属锚点）', () {
    test('kPanelLabelAliases 覆盖 dsh-market / mnemon 的中英日文案', () {
      // 文案出处：dshmarket/client/client.js:226,1231,2235；
      // dsh-mnemon/lib/client.js 的 tab.label。
      expect(kPanelLabelAliases['dsh-market'], containsAll(<String>['插件市场', 'Plugin Market']));
      expect(kPanelLabelAliases['mnemon'], containsAll(<String>['记忆系统', 'Memory System']));
      // 官方面板 id 也都要有别名（否则只剩 label 参数一路可匹配）。
      expect(kPanelLabelAliases.keys, containsAll(<String>['plugins', 'dsh-market', 'schedules', 'mnemon']));
    });

    test('文案按 JSON 数组内嵌，中/英/日三种都能命中', () {
      final String js = buildPanelOpenScript('dsh-market', label: '插件市场');
      expect(js, contains('"插件市场"'));
      expect(js, contains('"Plugin Market"'));
      expect(js, contains('插件市场'));
      // 只要任一语言命中即可（不再写死 === 单个文案）。
      expect(js, contains('for (var i = 0; i < labels.length; i++)'));
    });

    test('label 传进来的自定义文案也并进别名集合（不会丢）', () {
      final String js = buildPanelOpenScript('mnemon', label: '自定义文案');
      expect(js, contains('"自定义文案"'));
      expect(js, contains('"记忆系统"'));
    });

    test(r'dsh-market 有官方页签锚点：[role="tab"][id$="-dsh-market"]', () {
      // 出处：dshmarket/client/client.js:5924 MARKET_TAB_ID、:5943 findMarketTab。
      final String js = buildPanelOpenScript('dsh-market');
      expect(js, contains(r'[role="tab"][id$="-dsh-market"]'));
    });

    test('mnemon 有自己的侧栏入口锚点（builtin 显示模式下侧栏无 panellist 行）', () {
      final String js = buildPanelOpenScript('mnemon');
      expect(js, contains('[data-dsh-plugin="dsh-mnemon"][data-dsh-part="sidebar-entry"]'));
    });

    test('先点现成 DOM，找不到才去动折叠开关', () {
      final String js = buildPanelOpenScript('plugins');
      final int firstClick = js.indexOf('if (clickByLabels()) return true;');
      final int openerClick = js.indexOf("opener.click();");
      expect(firstClick, greaterThan(0));
      expect(openerClick, greaterThan(firstClick), reason: '顺序不能反：避免每次跳转都 toggleSidebar');
      expect(js, contains('[data-sidebar-opener]'));
      expect(js, contains('[data-sidebar-toggle]'));
    });

    test('面板 id 用 JSON 字面量内嵌，引号/反斜杠不会破坏脚本', () {
      final String js = buildPanelOpenScript(r'a"b\c');
      // 期望：引号变 \"、反斜杠变 \\，整体仍是合法 JS 字符串字面量。
      expect(js, contains(r'var panelId = "a\"b\\c"'));
    });
  });

  group('panelsFromBootGraph', () {
    test('按已知官方包名映射出面板', () {
      final boot = WebBootGraph.fromJson({
        'rev': 'r1',
        'release': {'version': '0.2.2-rc.5'},
        'entries': [
          {'id': '@deepseek-ai/dsh-client-ui-plugin-manager', 'url': './a.js'},
          {'id': '@deepseek-ai/dsh-client-ui-schedule', 'url': './b.js'},
          {'id': '@deepseek-ai/dsh-client-ui-conversation', 'url': './c.js'},
        ],
      })!;
      final panels = panelsFromBootGraph(boot);
      expect(panels.map((p) => p.id), ['plugins', 'schedules']);
      expect(panels.every((p) => p.source == 'boot'), isTrue);
    });

    test('未知包不猜（boot 图不含面板注册信息）', () {
      final boot = WebBootGraph.fromJson({
        'rev': 'r1',
        'entries': [
          {'id': 'third-party-memory-plugin', 'url': './m.js'},
        ],
      })!;
      expect(panelsFromBootGraph(boot), isEmpty);
    });
  });

  group('knownPanels', () {
    test('官方 0.2.2-rc.5 的固定两项（id / order / label）', () {
      expect(knownPanels.map((p) => p.id), ['plugins', 'schedules']);
      expect(knownPanels.map((p) => p.order), [0, 10]);
      expect(knownPanels.map((p) => p.label), ['插件', '自动化任务']);
    });

    test('没有「插件市场」「记忆系统」（官方无注册）', () {
      expect(knownPanels.map((p) => p.id), isNot(contains('plugin-market')));
      expect(knownPanels.map((p) => p.label), isNot(contains('插件市场')));
      expect(knownPanels.map((p) => p.label), isNot(contains('记忆系统')));
    });
  });
}
