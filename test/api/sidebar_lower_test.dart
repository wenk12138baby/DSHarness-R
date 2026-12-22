import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/api/sidebar_registry.dart';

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
  group('lowerEntriesFromBridgeInventory', () {
    test('用真实槽位占用表的 cell / order / label', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.footer.action': [
              {'package': '@deepseek-ai/dsh-client-ui-cordis', 'cell': 'cordis-panel', 'order': 0},
              {'package': 'dsh-fnos-panel', 'cell': 'dsh-fnos-panel-access', 'order': 10, 'label': {'zh': '注意事项'}},
            ],
          },
        ),
      )!;
      final entries = lowerEntriesFromBridgeInventory(bridge);
      expect(entries.map((e) => e.id), ['cordis-panel', 'dsh-fnos-panel-access']);
      expect(entries.map((e) => e.order), [0, 10]);
      expect(entries.map((e) => e.label), ['Cordis Plugin', '注意事项']);
      expect(entries.every((e) => e.source == 'bridge'), isTrue);
      expect(entries.every((e) => e.panelId.isEmpty), isTrue, reason: 'footer 入口不对应 main 面板');
    });

    test('id 同时是 sidebar.panellist 的 cell 时带出 panelId', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.panellist': [
              {'package': 'p', 'cell': 'memory', 'order': 20},
            ],
            'sidebar.footer.action': [
              {'package': 'p', 'cell': 'memory', 'order': 20},
            ],
          },
        ),
      )!;
      final entries = lowerEntriesFromBridgeInventory(bridge, panelIds: {'memory'});
      expect(entries.single.panelId, 'memory');
    });

    test('按 order 升序', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.footer.action': [
              {'package': 'b', 'cell': 'late', 'order': 99},
              {'package': 'a', 'cell': 'early', 'order': 1},
            ],
          },
        ),
      )!;
      expect(lowerEntriesFromBridgeInventory(bridge).map((e) => e.id), ['early', 'late']);
    });

    test('cell 缺失时退回 package 名，未知 id 的 label 退回 id', () {
      final bridge = BridgeInventory.fromJson(
        bridgeJson(
          slots: {
            'sidebar.footer.action': [
              {'package': 'some-lower-package', 'order': 5},
            ],
          },
        ),
      )!;
      final entry = lowerEntriesFromBridgeInventory(bridge).single;
      expect(entry.id, 'some-lower-package');
      expect(entry.label, 'some-lower-package');
    });

    test('槽位缺失返回空列表', () {
      final bridge = BridgeInventory.fromJson(bridgeJson())!;
      expect(lowerEntriesFromBridgeInventory(bridge), isEmpty);
    });
  });

  group('lowerEntriesFromBootGraph', () {
    WebBootGraph boot(List<String> ids) => WebBootGraph.fromJson({
      'rev': 'r1',
      'entries': [for (final id in ids) {'id': id, 'url': './$id.js'}],
    })!;

    test('官方 cordis 包映射出 cordis-panel', () {
      final entries = lowerEntriesFromBootGraph(boot(['@deepseek-ai/dsh-client-ui-cordis']));
      expect(entries.map((e) => e.id), ['cordis-panel']);
      expect(entries.single.source, 'boot');
    });

    test('本机 dsh-fnos-panel 映射出「注意事项」', () {
      final entries = lowerEntriesFromBootGraph(boot(['dsh-fnos-panel']));
      expect(entries.map((e) => e.id), ['dsh-fnos-panel-access']);
      expect(entries.single.label, '注意事项');
      expect(entries.single.order, 10);
    });

    test('两者都在时按包出现顺序都给，未知包不猜', () {
      final entries = lowerEntriesFromBootGraph(
        boot(['third-party-x', '@deepseek-ai/dsh-client-ui-cordis', 'dsh-fnos-panel']),
      );
      expect(entries.map((e) => e.id), ['cordis-panel', 'dsh-fnos-panel-access']);
    });
  });

  group('knownLowerEntries', () {
    test('静态兜底只有官方 cordis-panel 一项', () {
      expect(knownLowerEntries.map((e) => e.id), ['cordis-panel']);
      expect(knownLowerEntries.single.label, 'Cordis Plugin');
    });
  });

  group('buildPanelOpenScript', () {
    test('生成的是 DOM 点击脚本：展开侧边栏 + 按 aria-label 点面板行', () {
      final script = buildPanelOpenScript('plugins');
      expect(script, contains("[data-sidebar-opener]"));
      expect(script, contains("[data-sidebar-toggle]"));
      expect(script, contains('"plugins"'), reason: 'panelId 内嵌为 JS 字符串');
      expect(script, contains('"插件"'), reason: '默认 zh 文案');
      expect(script, contains('aria-label'));
      expect(script, contains('aria-haspopup'));
      expect(script, contains('return false'), reason: '找不到时有失败返回');
    });

    test('英文 locale 用官方 en 文案', () {
      expect(buildPanelOpenScript('schedules', locale: 'en'), contains('"Schedules"'));
    });

    test('显式 label 优先，未知面板退回 id 本身', () {
      expect(buildPanelOpenScript('custom', label: '我的面板'), contains('"我的面板"'));
      expect(buildPanelOpenScript('custom'), contains('"custom"'));
    });

    test('像 JS 的字符被转义（注入安全）', () {
      final script = buildPanelOpenScript('x', label: 'a"b\nc\\d');
      expect(script, contains(r'"a\"b\nc\\d"'));
    });

    test('supportsPanelOpenScript 为 true（但走 DOM，不是 ctx.layout）', () {
      expect(supportsPanelOpenScript, isTrue);
      expect(buildPanelOpenScript('plugins'), isNot(contains('ctx.layout')));
    });
  });
}
