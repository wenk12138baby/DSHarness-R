/// 设置页图标（`SettingsIcons`）的自检：
///
/// 1. 10 个图标一一存在、画布尺寸正确；
/// 2. 每个 `Path` 非空，几何落在 SVG 的 `viewBox` 内（不越界）；
/// 3. 每个图标真的能画出墨（用 `Picture` 光栅化统计非透明像素，防「路径转空」）；
/// 4. 12 个图标里除 `pluginBuiltin` / `pluginThirdParty`（用户发的
///    `04_plugins.svg` 一份原件，两行共用）外，其余两两不同；
/// 5. 绘制颜色跟随传入色（`currentColor` 语义）。
library;

import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/settings/widgets/settings_icons.dart';

/// 把图标画到 48×48 的 offscreen canvas 上，返回非透明像素占比。
Future<double> _inkCoverage(SettingsIconData data, {Color color = const Color(0xFF000000)}) async {
  const double box = 48;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final painter = SettingsIconPainter(data: data, color: color);
  painter.paint(canvas, const Size(box, box));
  final picture = recorder.endRecording();
  final image = await picture.toImage(box.toInt(), box.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  picture.dispose();
  final pixels = bytes!.buffer.asUint8List();
  var opaque = 0;
  for (var i = 3; i < pixels.length; i += 4) {
    if (pixels[i] > 0) opaque++;
  }
  return opaque / (box * box);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('12 个图标齐全且画布按原件 viewBox', () {
    expect(SettingsIcons.all.length, 12);
    final names = SettingsIcons.all.map((e) => e.name).toList();
    expect(names.toSet().length, 12, reason: '语义名不能重复');
    expect(names, [
      'account',
      'remoteHost',
      'systemPermission',
      'generalSettings',
      'model',
      'agentPreset',
      'pluginBuiltin',
      'pluginThirdParty',
      'about',
      'logout',
      'plus',
      'edit',
    ]);
    for (final data in SettingsIcons.all) {
      expect(data.viewBox.width, greaterThan(0));
      expect(data.viewBox.height, greaterThan(0));
      if (data.name.startsWith('plugin')) {
        expect(data.viewBox, const Size(24, 28.8), reason: '插件图标原件纵向拉伸 1.2 倍');
        expect(data.strokeWidth, 1.5, reason: '插件原件 stroke-width=1.5');
      } else if (data.name == 'plus' || data.name == 'edit') {
        // 新增的两件（10_plus / 11_edit）原件是 stroke-width=1.6。
        expect(data.viewBox, const Size(24, 24));
        expect(data.strokeWidth, 1.6, reason: '${data.name} 原件 stroke-width=1.6');
      } else {
        expect(data.viewBox, const Size(24, 24));
        expect(data.strokeWidth, 1.5, reason: '原件 stroke-width=1.5');
      }
    }
  });

  test('一级页仍然只用前 10 个（settingsRows 不变长）', () {
    expect(SettingsIcons.settingsRows.length, 10);
    expect(SettingsIcons.settingsRows.map((e) => e.name), [
      'account',
      'remoteHost',
      'systemPermission',
      'generalSettings',
      'model',
      'agentPreset',
      'pluginBuiltin',
      'pluginThirdParty',
      'about',
      'logout',
    ]);
    // 新增的两个不在首页表里。
    expect(SettingsIcons.settingsRows.contains(SettingsIcons.plus), isFalse);
    expect(SettingsIcons.settingsRows.contains(SettingsIcons.edit), isFalse);
  });

  test('每个图标的路径非空且几何落在 viewBox 内', () {
    for (final data in SettingsIcons.all) {
      final bounds = data.strokedPath().getBounds();
      expect(bounds.isEmpty, isFalse, reason: '${data.name} 描边路径为空');
      // Path.getBounds 是控制点包围盒（略大于真实曲线），留 2 个画布单位的余量。
      expect(bounds.left, greaterThan(-1.0), reason: '${data.name} 左越界');
      expect(bounds.top, greaterThan(-1.0), reason: '${data.name} 上越界');
      expect(bounds.right, lessThan(data.viewBox.width + 1.0), reason: '${data.name} 右越界');
      expect(bounds.bottom, lessThan(data.viewBox.height + 1.0), reason: '${data.name} 下越界');
    }
  });

  test('每个图标都真的画出墨（防路径转空）', () async {
    for (final data in SettingsIcons.all) {
      final coverage = await _inkCoverage(data);
      // 24 画布 1.5 线宽的描边图标，覆盖率一般在 8%–35%。
      expect(coverage, greaterThan(0.03), reason: '${data.name} 几乎没画出东西（$coverage）');
      expect(coverage, lessThan(0.6), reason: '${data.name} 画得太满，疑似路径错乱（$coverage）');
    }
  });

  test('图标之间有区别（插件两个按原件同图）', () async {
    final samples = <String, List<double>>{};
    for (final data in SettingsIcons.all) {
      samples[data.name] = [await _inkCoverage(data)];
    }
    expect(
      samples['pluginBuiltin'],
      samples['pluginThirdParty'],
      reason: '两个插件图标共用用户发的同一份 04_plugins.svg，覆盖率应一致',
    );
    final distinct = <List<double>>{};
    for (final data in SettingsIcons.all) {
      if (data.name == 'pluginThirdParty') continue;
      final bounds = data.strokedPath().getBounds();
      distinct.add([
        bounds.left,
        bounds.top,
        bounds.right,
        bounds.bottom,
        ...samples[data.name]!,
      ]);
    }
    expect(distinct.length, 11, reason: '除插件对外，11 个图标几何应两两不同');
  });

  test('绘制颜色跟随传入色（currentColor 语义）', () async {
    const red = Color(0xFFFF0000);
    const black = Color(0xFF000000);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    SettingsIconPainter(data: SettingsIcons.about, color: red).paint(canvas, const Size(48, 48));
    final picture = recorder.endRecording();
    final image = await picture.toImage(48, 48);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    picture.dispose();
    final pixels = bytes!.buffer.asUint8List();
    var redPixels = 0;
    // 只挑「几乎不透明」的像素看色相：抗锯齿边缘是半透明的混合值，
    // 不参与颜色断言。
    for (var i = 0; i < pixels.length; i += 4) {
      if (pixels[i + 3] > 200) {
        redPixels++;
        expect(pixels[i], greaterThan(200), reason: '红通道应为 255');
        expect(pixels[i + 1], lessThan(40));
        expect(pixels[i + 2], lessThan(40));
      }
    }
    expect(redPixels, greaterThan(0));
    expect(black, isNot(red));
  });

  testWidgets('SettingsIcon 按 viewBox 比例给尺寸（插件图标更高）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SettingsIcon(SettingsIcons.remoteHost, size: 20),
              SettingsIcon(SettingsIcons.pluginBuiltin, size: 20),
            ],
          ),
        ),
      ),
    );
    final square = tester.getSize(find.byType(SettingsIcon).at(0));
    final tall = tester.getSize(find.byType(SettingsIcon).at(1));
    expect(square, const Size(20, 20));
    expect(tall.width, 20);
    expect(tall.height, closeTo(24, 0.01), reason: '20 × 28.8 / 24 = 24');
  });
}
