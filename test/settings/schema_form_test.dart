/// 动态表单：五种 type 的渲染 + patch 收集。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/settings/widgets/schema_form.dart';

import 'support/test_kit.dart';

/// 一份覆盖 string / number / boolean / enum / array 的 object schema。
Map<String, Object?> sampleRefs() => {
  'root': objectNode({
    'host': 'host',
    'port': 'port',
    'enabled': 'enabled',
    'mode': 'mode',
    'tags': 'tags',
  }),
  'host': scalar('string', title: '主机名', description: '主机名或 IP'),
  'port': scalar('number', title: '端口', meta: {'min': 1, 'max': 65535}),
  'enabled': scalar('boolean', title: '启用'),
  'mode': enumNode(['auto', 'manual'], title: '模式'),
  ...constNodes(['auto', 'manual']),
  'tags': {
    'type': 'array',
    'meta': {'title': '标签'},
    'inner': 'tag',
  },
  'tag': {'type': 'string', 'meta': <String, Object?>{}},
};

/// 只含一个 number 字段的最小 schema。
Map<String, Object?> portOnlyRefs() => {
  'root': objectNode({'port': 'port'}),
  'port': scalar('number', title: '端口'),
};

/// 只含一个字符串数组字段的最小 schema。
Map<String, Object?> tagsOnlyRefs() => {
  'root': objectNode({'tags': 'tags'}),
  'tags': {'type': 'array', 'meta': {'title': '标签'}, 'inner': 'tag'},
  'tag': {'type': 'string', 'meta': <String, Object?>{}},
};

void main() {
  testWidgets('渲染 string / number / boolean / enum / array 五种字段', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SchemaForm(
              ns: 'demo',
              node: schemaOf(sampleRefs()),
              value: const {
                'host': 'nas.local',
                'port': 13900,
                'enabled': true,
                'mode': 'auto',
                'tags': ['a'],
              },
              showSaveButton: false,
            ),
          ),
        ),
      ),
    );

    // 字段标签用 meta.title 的中文。
    expect(find.text('主机名'), findsOneWidget);
    expect(find.text('端口'), findsOneWidget);
    expect(find.text('启用'), findsOneWidget);
    expect(find.text('模式'), findsOneWidget);
    expect(find.text('标签'), findsOneWidget);

    // description 作为小字说明。
    expect(find.text('主机名或 IP'), findsOneWidget);

    // string / number → TextFormField（2 个标量 + 1 个数组项）。
    expect(find.byType(TextField), findsNWidgets(3));
    // boolean → Switch。
    expect(find.byType(Switch), findsOneWidget);
    // enum → DropdownButtonFormField。
    expect(find.byType(DropdownButtonFormField<Object?>), findsOneWidget);
    // array 的增删按钮。
    expect(find.text('添加一项'), findsOneWidget);
  });

  testWidgets('枚举值取自 union 的 const 成员', (tester) async {
    usePhoneScreen(tester);
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SchemaForm(
              ns: 'demo',
              node: schemaOf(sampleRefs()),
              value: const {'mode': 'auto'},
              showSaveButton: false,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(DropdownButtonFormField<Object?>));
    await tester.pumpAndSettle();
    expect(find.text('manual'), findsWidgets);
  });

  testWidgets('改动收集成 patch（只含变更字段）', (tester) async {
    usePhoneScreen(tester);
    final patches = <Map<String, Object?>>[];
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SchemaForm(
              ns: 'demo',
              node: schemaOf(sampleRefs()),
              value: const {
                'host': 'nas.local',
                'port': 13900,
                'enabled': true,
                'mode': 'auto',
                'tags': <Object?>[],
              },
              showSaveButton: false,
              onChanged: patches.add,
            ),
          ),
        ),
      ),
    );

    // string：改文本。
    await tester.enterText(find.byType(TextField).at(0), 'other.local');
    await tester.pump();

    // boolean：切开关。
    await tester.tap(find.byType(Switch));
    await tester.pump();

    expect(patches, isNotEmpty);
    final last = patches.last;
    expect(last['host'], 'other.local');
    expect(last['enabled'], false);
    expect(last.containsKey('port'), isFalse, reason: '没改的字段不进 patch');
  });

  testWidgets('number 输入解析成 num', (tester) async {
    usePhoneScreen(tester);
    final patches = <Map<String, Object?>>[];
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SchemaForm(
              ns: 'demo',
              node: schemaOf(portOnlyRefs()),
              value: const {'port': 13900},
              showSaveButton: false,
              onChanged: patches.add,
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).at(0), '8080');
    await tester.pump();
    expect(patches.last['port'], 8080);
  });

  testWidgets('标量数组可增删', (tester) async {
    usePhoneScreen(tester);
    final patches = <Map<String, Object?>>[];
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SchemaForm(
              ns: 'demo',
              node: schemaOf(tagsOnlyRefs()),
              value: const {'tags': ['a']},
              showSaveButton: false,
              onChanged: patches.add,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(TextField), findsOneWidget, reason: '初始 1 项');

    await tester.tap(find.text('添加一项'));
    await tester.pump();
    expect(find.byType(TextField), findsNWidgets(2), reason: '点了之后 2 项');

    await tester.enterText(find.byType(TextField).at(1), 'b');
    await tester.pump();
    expect(patches.last['tags'], ['a', 'b']);
  });

  testWidgets('对象数组只读展示「N 项，首版暂不支持编辑」', (tester) async {
    usePhoneScreen(tester);
    final refs = <String, Object?>{
      'root': objectNode({'allowedModels': 'list'}),
      'list': {
        'type': 'array',
        'meta': {'title': '授权模型'},
        'inner': 'row',
      },
      'row': objectNode({'provider': 'p', 'model': 'm'}),
      'p': scalar('string'),
      'm': scalar('string'),
    };
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SchemaForm(
              ns: 'demo',
              node: schemaOf(refs),
              value: const {
                'allowedModels': [
                  {'provider': 'deepseek', 'model': 'x'},
                  {'provider': 'deepseek', 'model': 'y'},
                ],
              },
              showSaveButton: false,
            ),
          ),
        ),
      ),
    );
    expect(find.text('2 项，首版暂不支持编辑'), findsOneWidget);
    expect(find.text('添加一项'), findsNothing);
  });

  testWidgets('嵌套 object 渲染成可进入的二级页', (tester) async {
    usePhoneScreen(tester);
    final refs = <String, Object?>{
      'root': objectNode({'retry': 'retry'}),
      'retry': objectNode({'times': 'times'}, title: '重试策略'),
      'times': scalar('number', title: '重试次数'),
    };
    await tester.pumpWidget(
      ProviderScope(
        child: testApp(
          Scaffold(
            body: SchemaForm(
              ns: 'demo',
              node: schemaOf(refs),
              value: const {
                'retry': {'times': 3},
              },
              showSaveButton: false,
            ),
          ),
        ),
      ),
    );
    expect(find.text('重试策略'), findsOneWidget);
    expect(find.text('1 个字段'), findsOneWidget);

    await tester.tap(find.text('重试策略'));
    await tester.pumpAndSettle();
    expect(find.text('重试次数'), findsOneWidget);
    expect(find.text('完成'), findsOneWidget);
  });
}
