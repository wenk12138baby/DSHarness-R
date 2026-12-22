/// 测试公共件：把 schema 片段包成 `SchemaNode`，以及统一的 App 壳。
library;

import 'package:dsh_client/dsh_client.dart' show SchemaNode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deepseek_harness_r/theme/dsw_theme.dart';

/// 用一个 inline 的 `{uid, refs}` 信封构造 [SchemaNode]（与 Host 回包同构）。
SchemaNode schemaOf(Map<String, Object?> refs, {Object? uid = 'root'}) => SchemaNode.fromJson({
  'uid': uid,
  'refs': refs,
});

/// object 节点（`dict` 里是 uid 引用）。
Map<String, Object?> objectNode(
  Map<String, String> fields, {
  String? title,
  String? description,
}) => {
  'type': 'object',
  'meta': {'title': ?title, 'description': ?description},
  'dict': fields,
};

/// 标量节点。
Map<String, Object?> scalar(String type, {String? title, String? description, Map<String, Object?> meta = const {}}) => {
  'type': type,
  'meta': {...meta, 'title': ?title, 'description': ?description},
};

/// 枚举节点：`union` + 全 `const` 成员（schemastery 的 `Schema.union(['a','b'])`）。
Map<String, Object?> enumNode(List<Object?> values, {String? title, Map<String, Object?> meta = const {}}) => {
  'type': 'union',
  'meta': {...meta, 'title': ?title},
  'list': [
    for (var i = 0; i < values.length; i++) 'const-$i',
  ],
};

/// 和 [enumNode] 配套的 const 节点表。
Map<String, Object?> constNodes(List<Object?> values) => {
  for (var i = 0; i < values.length; i++)
    'const-$i': {'type': 'const', 'meta': <String, Object?>{}, 'value': values[i]},
};

/// 用 DSH 主题包一层 MaterialApp，尺寸按手机竖屏。
Widget testApp(Widget child) => MaterialApp(
  theme: buildDswTheme(Brightness.light),
  home: child,
);

/// 在懒加载的滚动列表里滚到某个 widget 出现，再把它滚进可见区。
///
/// F4（行高 +4 / 卡片内边距 +2）之后设置首页比 844 高的屏更长，
/// `SliverList` 不会构建屏外的行 —— `ensureVisible` 对「还没进树」的
/// finder 会直接抛 `Bad state: No element`。这里先往下拖直到找到，
/// 再 `ensureVisible` 让它完整可见。
Future<void> scrollUntilVisible(
  WidgetTester tester,
  Finder finder, {
  Duration step = const Duration(milliseconds: 120),
  double delta = -320,
  int maxSteps = 24,
}) async {
  for (var i = 0; i < maxSteps && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(Scrollable).last, Offset(0, delta));
    await tester.pump(step);
  }
  if (finder.evaluate().isEmpty) {
    throw StateError('滚动 $maxSteps 次仍未找到目标 widget');
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

/// 手机竖屏尺寸（390×844，与截图视口一致）。
void usePhoneScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// 竖屏**加高**视口（390 逻辑宽，高度可指定）。
///
/// F4 把行高 / 账号行高各 +4、卡片内边距 +2 之后，设置首页整体变高：
/// `SliverList` 是懒构建的，9 行在 844 高的屏上已经有一两行落在缓存区之外
/// （`find.widgetWithText(SettingsHomeRow, ...)` 找不到）。凡是断言「全表结构」
/// （顺序 / 图标 / 箭头 / 行数）的用例，都在加高视口里跑，
/// **不改变任何真实布局**（宽度不变，只是把可见高度放大）。
void useTallPhoneScreen(WidgetTester tester, {double height = 2400}) {
  tester.view.physicalSize = Size(390 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
