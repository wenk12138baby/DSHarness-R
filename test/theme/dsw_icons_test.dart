// 官方侧边栏图标常量的一致性检查。
//
// 只做几何自检（路径非空 / 落在画布内 / 画布尺寸与官方 SVG 一致）；
// 与官方 SVG 的逐像素比对在 `90-临时/dshr-icons-official/verify_dart.mjs`
// 里用 sharp 完成，不放进 flutter test（不引入图像依赖）。

import 'package:deepseek_harness_r/theme/dsw_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 本次新增的图标（官方组件名 camelCase）。
const List<String> newIconNames = <String>[
  'appsAddOutlineRegular',
  'pluginPinwheelOutlineRegular',
  'clockOutlineRegular',
  'brainOutlineRegular',
  'marketLogo',
  'panelLeftOutlineRegular',
  'newChatOutlineMedium',
  'settingsOutlineMedium',
  'userOutlineMedium',
  'ellipsisOutlineMedium',
  'slidersTwoOutlineRegular',
  'projectAddOutlineRegular',
  'folderCloseRegular',
  'folderOpenRegular',
  'triangleRightFillRegular',
  'pinFillRegular',
  'pinOutlineRegular',
  'archiveOutlineRegular',
  'unarchiveOutlineRegular',
  'archiveCheckOutlineRegular',
  'queueOutlineRegular',
  'flatListOutlineRegular',
  'workspaceTreeOutlineRegular',
  'chevronsUpDownOutlineRegular',
  'closeFillRegular',
  'skillOutlineRegular',
  'playOutlineRegular',
  'pauseOutlineRegular',
  'archiveOffOutlineRegular',
];

/// 官方 SVG 的 `viewBox` 边长，逐图标核对。
const Map<String, double> officialViewBox = <String, double>{
  'appsAddOutlineRegular': 16,
  'pluginPinwheelOutlineRegular': 16,
  'clockOutlineRegular': 16,
  'brainOutlineRegular': 16,
  'marketLogo': 16,
  'panelLeftOutlineRegular': 16,
  'newChatOutlineMedium': 16,
  'settingsOutlineMedium': 16,
  'userOutlineMedium': 16,
  'ellipsisOutlineMedium': 16,
  'slidersTwoOutlineRegular': 16,
  'projectAddOutlineRegular': 16,
  'folderCloseRegular': 16,
  'folderOpenRegular': 16,
  'triangleRightFillRegular': 16,
  'pinFillRegular': 16,
  'pinOutlineRegular': 16,
  'archiveOutlineRegular': 16,
  'unarchiveOutlineRegular': 20,
  'archiveCheckOutlineRegular': 16,
  'queueOutlineRegular': 16,
  'flatListOutlineRegular': 16,
  'workspaceTreeOutlineRegular': 16,
  'chevronsUpDownOutlineRegular': 16,
  'closeFillRegular': 16,
  'skillOutlineRegular': 17,
  'playOutlineRegular': 16,
  'pauseOutlineRegular': 16,
  'archiveOffOutlineRegular': 16,
};

void main() {
  group('DswIcons 官方侧边栏图标', () {
    test('每个新图标都能从 all 表取到', () {
      for (final String name in newIconNames) {
        expect(DswIcons.all[name], isNotNull, reason: '$name 缺失于 DswIcons.all');
        expect(DswIcons.all[name]!.name, name);
      }
    });

    test('viewBox 与官方 SVG 一致', () {
      for (final String name in newIconNames) {
        final DswIconData data = DswIcons.all[name]!;
        expect(data.viewBox, officialViewBox[name], reason: '$name 画布尺寸不符');
      }
    });

    test('描边或填充路径非空', () {
      for (final String name in newIconNames) {
        final DswIconData data = DswIcons.all[name]!;
        final bool hasStroke = !data.strokedPath().getBounds().isEmpty;
        final bool hasFill = !data.filledPath().getBounds().isEmpty;
        expect(
          hasStroke || hasFill,
          isTrue,
          reason: '$name 的描边与填充路径都是空的',
        );
      }
    });

    test('路径落在画布内（控制点允许略超，用宽松上界）', () {
      for (final String name in newIconNames) {
        final DswIconData data = DswIcons.all[name]!;
        final Path path = Path()
          ..addPath(data.strokedPath(), Offset.zero)
          ..addPath(data.filledPath(), Offset.zero);
        final Rect bounds = path.getBounds();
        // 描边本身有 1px 宽度（向两侧各扩 0.5），圆弧控制点还能再外扩一点，
        // 所以上界给 viewBox ± 2。
        expect(
          bounds.left,
          greaterThanOrEqualTo(-2),
          reason: '$name 左越界 ${bounds.left}',
        );
        expect(
          bounds.top,
          greaterThanOrEqualTo(-2),
          reason: '$name 上越界 ${bounds.top}',
        );
        expect(
          bounds.right,
          lessThanOrEqualTo(data.viewBox + 2),
          reason: '$name 右越界 ${bounds.right}',
        );
        expect(
          bounds.bottom,
          lessThanOrEqualTo(data.viewBox + 2),
          reason: '$name 下越界 ${bounds.bottom}',
        );
      }
    });

    test('folderOpenRegular 带 16% 半透明填充层', () {
      final DswIconData data = DswIcons.folderOpenRegular;
      expect(data.subtlePath, isNotNull);
      expect(data.subtleOpacity, closeTo(0.16, 1e-9));
      expect(data.subtlePath!().getBounds().isEmpty, isFalse);
    });

    test('archiveOff 带官方 mask 的挖空路径', () {
      final DswIconData data = DswIcons.archiveOffOutlineRegular;
      expect(data.eraserPath, isNotNull);
      expect(data.eraserStrokeWidth, 4);
      expect(data.overlayStrokedPath, isNotNull);
      expect(data.eraserPath!().getBounds().isEmpty, isFalse);
      expect(data.overlayStrokedPath!().getBounds().isEmpty, isFalse);
    });

    test('unarchive 用 evenOdd 填充（官方 fill-rule）', () {
      expect(
        DswIcons.unarchiveOutlineRegular.filledPath().fillType,
        PathFillType.evenOdd,
      );
    });
  });

  group('DswIcon 组件', () {
    testWidgets('按尺寸与颜色绘制', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: DswIcon(
              DswIcons.brainOutlineRegular,
              size: 20,
              color: const Color(0xFF112233),
            ),
          ),
        ),
      );
      expect(find.byType(DswIcon), findsOneWidget);
      expect(tester.getSize(find.byType(DswIcon)), const Size(20, 20));
    });

    testWidgets('medium 线宽仍按画布单位缩放', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: DswIcon(
              DswIcons.newChatOutlineMedium,
              size: 14,
              strokeWidth: DswIcons.strokeMedium,
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(DswIcon)), const Size(14, 14));
    });
  });
}
