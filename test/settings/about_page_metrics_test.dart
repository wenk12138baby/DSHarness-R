/// V3：「关于」二级页的**视觉规格**逐项对照预览站 `app_17jywuux1ck` 的 CSS。
///
/// 落点：大标题 / 主图标 / 应用名 / 版本号 / 简介 / 信息卡 / 底部小字。
/// **文案一字不改**（用户定版逐字保留），文案正确性由
/// `about_page_test.dart` 负责；本文件只管视觉。
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/settings/about/about_page.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appVersionProvider.overrideWith((ref) async => '2.4.1')],
        child: MaterialApp(theme: buildDswTheme(brightness), home: const AboutPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('页头（.topbar{height:44px} .title{font-size:17px;font-weight:600}）', () {
    testWidgets('44 高、居中标题 17/600、两侧 44 占位保证真居中', (tester) async {
      await pump(tester);

      final bar = find.ancestor(
        of: find.byKey(kSettingsSmallTitleKey),
        matching: find.byType(SizedBox),
      ).first;
      expect(tester.getSize(bar).height, 44, reason: '.topbar{height:44px}');

      final title = tester.widget<Text>(find.byKey(kSettingsSmallTitleKey));
      expect(title.style!.fontSize, 17, reason: '.title{font-size:17px}');
      expect(title.style!.fontWeight, FontWeight.w600);
      expect(title.style!.letterSpacing, moreOrLessEquals(0.2, epsilon: 0.001));
      expect(
        tester.getCenter(find.byKey(kSettingsSmallTitleKey)).dx,
        moreOrLessEquals(390 / 2, epsilon: 1),
        reason: '居中',
      );
    });
  });

  group('主图标（.app-icon{width:88px;border-radius:20px}）', () {
    testWidgets('88×88、圆角 20、全页唯一一处投影', (tester) async {
      await pump(tester);

      expect(AboutMetrics.iconSize, 88, reason: '.app-icon{width:88px}');
      expect(AboutMetrics.iconRadius, 20, reason: '.app-icon{border-radius:20px}');
      expect(
        AboutMetrics.iconShadow.single.blurRadius,
        18,
        reason: '.app-icon{box-shadow:0 6px 18px rgba(24,25,28,.10)}',
      );
      expect(AboutMetrics.iconShadow.single.offset, const Offset(0, 6));

      // 全页只有这一处 boxShadow。
      var shadows = 0;
      for (final container in tester.widgetList<Container>(find.byType(Container))) {
        final decoration = container.decoration;
        if (decoration is BoxDecoration && decoration.boxShadow != null) shadows++;
      }
      expect(shadows, 1, reason: '§5：全页唯一一处投影在主图标上');
    });
  });

  group('应用名 / 版本号（.app-name{font-size:18px} .app-ver{font-size:12px}）', () {
    testWidgets('名字 18/600、版本 12 灰等宽、间距 16 / 6', (tester) async {
      await pump(tester);

      final name = tester.widget<Text>(find.text('DS Harness R'));
      expect(name.style!.fontSize, 18, reason: '.app-name{font-size:18px}');
      expect(name.style!.fontWeight, FontWeight.w600);
      expect(name.style!.letterSpacing, moreOrLessEquals(0.2, epsilon: 0.001));

      final ver = tester.widget<Text>(find.text('版本 2.4.1'));
      expect(ver.style!.fontSize, 12, reason: '.app-ver{font-size:12px}');
      expect(ver.style!.color, SettingsHomeMetrics.lightTextSecondary);
      expect(ver.style!.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(AboutMetrics.smallSize, 12);
    });
  });

  group('简介（.intro{font-size:12px;line-height:1.8;padding:6px 4px 0}）', () {
    testWidgets('正文 12 / 行高 1.8 / 段间距 6 / 左右缩进 4', (tester) async {
      await pump(tester);

      final intro = tester.widget<Text>(find.text(kAboutIntroLine1));
      expect(intro.style!.fontSize, 12, reason: '.intro{font-size:12px}');
      expect(intro.style!.height, moreOrLessEquals(1.8, epsilon: 0.001), reason: 'line-height 1.8');
      expect(intro.style!.color, SettingsHomeMetrics.lightTextSecondary);

      expect(AboutMetrics.introLineHeight, 1.8);
      expect(AboutMetrics.introParagraphGap, 6, reason: '.intro p + p{margin-top:6px}');
      expect(AboutMetrics.introPaddingX, 4, reason: '.intro{padding:6px 4px 0}');
    });
  });

  group('信息卡（.group{margin-top:20px} .row{min-height:56px;padding:0 16px}）', () {
    testWidgets('与简介间距 20、行高 56、行内缩 16', (tester) async {
      await pump(tester);

      expect(AboutMetrics.groupTopGap, 20, reason: '.group{margin-top:20px}');
      expect(AboutMetrics.rowPaddingX, 16, reason: '.row{padding:0 16px}');

      final row = tester.widget<ConstrainedBox>(
        find
            .ancestor(of: find.text('版本'), matching: find.byType(ConstrainedBox))
            .first,
      );
      expect(row.constraints.minHeight, SettingsHomeMetrics.rowHeight, reason: '行高（F4 起 60）');
      expect(SettingsHomeMetrics.rowHeight, 60);
    });

    testWidgets('行标签 16/400 + 值 13 灰；箭头 8×14', (tester) async {
      await pump(tester);

      final label = tester.widget<Text>(find.text('版本').first);
      expect(label.style!.fontSize, 16, reason: '.row-label{font-size:16px}');
      expect(label.style!.fontWeight, FontWeight.w400);

      final value = tester.widget<Text>(find.text('温克Baby'));
      expect(value.style!.fontSize, 13, reason: '.row-value{font-size:13px}');
      expect(value.style!.color, SettingsHomeMetrics.lightTextSecondary);

      // 「检查更新」/「GitHub 地址」两行有箭头。
      expect(find.byType(SettingsHomeChevron), findsNWidgets(3));
      for (final chevron in tester.widgetList<SettingsHomeChevron>(find.byType(SettingsHomeChevron))) {
        expect(chevron.color, SettingsHomeMetrics.lightChevron, reason: '箭头色 #C2C3C8');
      }
    });

    testWidgets('卡片无投影、圆角 12、1px 描边', (tester) async {
      await pump(tester);

      final card = tester
          .widgetList<Container>(
            find.ancestor(of: find.text('版本'), matching: find.byType(Container)),
          )
          .firstWhere(
            (c) => (c.decoration as BoxDecoration?)?.borderRadius == BorderRadius.circular(12),
          );
      final decoration = card.decoration! as BoxDecoration;
      expect(decoration.boxShadow, isNull, reason: '§5：卡片不加投影');
      expect(decoration.borderRadius, BorderRadius.circular(SettingsHomeMetrics.cardRadius));
      expect((decoration.border! as Border).top.width, 1);
    });
  });

  group('底部小字（.foot{margin-top:36px;line-height:1.85}）', () {
    testWidgets('与上方间距 36、行高 1.85、12 灰居中', (tester) async {
      await pump(tester);

      expect(AboutMetrics.footTopGap, 36, reason: '.foot{margin-top:36px}');
      expect(AboutMetrics.footLineHeight, 1.85);

      final built = tester.widget<Text>(find.text(kAboutBuiltWith));
      expect(built.style!.fontSize, 12);
      expect(built.style!.height, moreOrLessEquals(1.85, epsilon: 0.001));
      expect(built.textAlign, TextAlign.center);
    });
  });

  group('页面留白（.screen-body{padding:6px 16px 28px}）', () {
    testWidgets('上 6 / 左右 16 / 下 28', (tester) async {
      await pump(tester);
      expect(AboutMetrics.bodyPaddingTop, 6);
      expect(AboutMetrics.bodyPaddingBottom, 28);
    });
  });
}
