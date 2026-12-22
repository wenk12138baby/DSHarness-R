/// M1：字标数据与 `assets/branding/harness_wordmark.svg` 的一致性契约。
///
/// painter 的 `Path` 由脚本从原件逐字节生成；这里用 `dart:io` 读**工程内**的
/// 原件（纯文本，不必起真机构建），断言：
///
/// - 原件仍是 187×24、17 条 path、fill 分 `#111111` / `#F9FAFB` 两类；
/// - 两条 Dart 路径的包围盒落在 `viewBox` 内；
/// - 字标**不加 R**（用户明确决定）：文件里不能出现任何「R」形状的补充 path
///   —— 定版图右侧 HARNNESS 胶囊的文字是路径自带的反白 path，没有额外字母。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/shell/harness_wordmark.dart';

void main() {
  final svg = File('assets/branding/harness_wordmark.svg');

  group('harness_wordmark.svg 原件（只读）', () {
    test('存在且 viewBox 是 187×24', () {
      expect(svg.existsSync(), isTrue, reason: '测试应在工程根运行');
      final text = svg.readAsStringSync();
      expect(text, contains('viewBox="0 0 187 24"'));
    });

    test('17 条 path：10 条 #111111 + 7 条 #F9FAFB（与生成脚本读到的同构）', () {
      final text = svg.readAsStringSync();
      final ink = RegExp(r'<path[^>]*fill="#111111"').allMatches(text).length;
      final onInk = RegExp(r'<path[^>]*fill="#F9FAFB"').allMatches(text).length;

      expect(ink, 10, reason: '墨层 10 条 path');
      expect(onInk, 7, reason: '反白层 7 条 path');
      expect(ink + onInk, 17, reason: '原件共 17 条 path');
    });
  });

  group('Dart 路径常量', () {
    test('包围盒落在 187×24 的 viewBox 内', () {
      for (final path in [harnessWordmarkInkPath(), harnessWordmarkOnInkPath()]) {
        final Rect bounds = path.getBounds();
        expect(bounds.isEmpty, isFalse);
        expect(bounds.left, greaterThanOrEqualTo(-1));
        expect(bounds.top, greaterThanOrEqualTo(-1));
        expect(bounds.right, lessThanOrEqualTo(kHarnessWordmarkViewBoxWidth + 1));
        expect(bounds.bottom, lessThanOrEqualTo(kHarnessWordmarkViewBoxHeight + 1));
      }
    });

    test('墨层覆盖左侧鱼形 + 右侧胶囊底（x 跨度接近整个 187）', () {
      final Rect ink = harnessWordmarkInkPath().getBounds();
      expect(ink.left, lessThan(2), reason: '鱼形从 x≈0 开始');
      expect(ink.right, greaterThan(180), reason: '胶囊底右端到 x≈181');
      // 反白层全部在胶囊底（x≈132 起）之内。
      final Rect onInk = harnessWordmarkOnInkPath().getBounds();
      expect(onInk.left, greaterThan(130));
      expect(onInk.right, lessThanOrEqualTo(187));
    });

    test('宽高比常量 187:24', () {
      expect(kHarnessWordmarkAspectRatio, moreOrLessEquals(187 / 24, epsilon: 1e-9));
    });
  });

  group('HarnessWordmark widget', () {
    testWidgets('浅色/深色各自取色，且两层都跟着换', (tester) async {
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: const Center(child: HarnessWordmark()),
          ),
        );
        await tester.pumpAndSettle();

        final CustomPaint paint = tester.widget<CustomPaint>(
          find.descendant(of: find.byType(HarnessWordmark), matching: find.byType(CustomPaint)).first,
        );
        final painter = paint.painter! as HarnessWordmarkPainter;
        expect(painter.inkColor, HarnessWordmark.inkOf(tester.element(find.byType(HarnessWordmark))));
        expect(painter.onInkColor, HarnessWordmark.onInkOf(tester.element(find.byType(HarnessWordmark))));
        expect(painter.inkColor, isNot(painter.onInkColor));
      }
    });

    testWidgets('默认 187 宽、高度按比例 = 24', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Center(child: HarnessWordmark())),
      );
      await tester.pumpAndSettle();
      final size = tester.getSize(find.byType(HarnessWordmark));
      expect(size.width, 187);
      expect(size.height, moreOrLessEquals(24, epsilon: 0.01));
    });

    testWidgets('可显式指定颜色（换色不依赖主题）', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Center(
            child: HarnessWordmark(inkColor: Color(0xFF00FF00), onInkColor: Color(0xFF000000)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final CustomPaint paint = tester.widget<CustomPaint>(
        find.descendant(of: find.byType(HarnessWordmark), matching: find.byType(CustomPaint)).first,
      );
      final painter = paint.painter! as HarnessWordmarkPainter;
      expect(painter.inkColor, const Color(0xFF00FF00));
      expect(painter.onInkColor, const Color(0xFF000000));
    });
  });
}
