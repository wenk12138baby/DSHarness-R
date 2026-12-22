/// S1：原生窗口背景（闪黑屏）修复的**内容断言** + `MaterialApp.builder` 保留断言。
///
/// Flutter 的 widget 测试跑在 VM 里，读不到工程外的 Android 资源，但可以
/// 用 `dart:io` 读**工程内**的文件 —— 这些 XML 是纯文本，直接断言内容比
/// 起一个 Gradle 构建快得多，也能在 CI 里挡住「有人把 ?android:colorBackground
/// 加回来」。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 从测试工作目录（= 工程根）读一个 Android 资源文件。
  String readRes(String relative) {
    final file = File('android/app/src/main/res/$relative');
    expect(file.existsSync(), isTrue, reason: '找不到 $relative（测试应在工程根运行）');
    return file.readAsStringSync();
  }

  /// 去掉 XML 注释：注释里提到 `?android:colorBackground` 是说明，不算违规。
  String stripComments(String xml) =>
      xml.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

  group('S1 根因：NormalTheme 不再用 ?android:colorBackground', () {
    test('values/styles.xml：LaunchTheme 与 NormalTheme 都指向固定浅色 drawable', () {
      final xml = stripComments(readRes('values/styles.xml'));

      expect(
        xml,
        isNot(contains('?android:colorBackground')),
        reason: '深色系统下 ?android:colorBackground = 黑色，正是闪黑屏的原因',
      );
      // 两个主题都必须有 windowBackground 且指向 launch_background。
      expect(
        RegExp(
          r'<style name="LaunchTheme"[\s\S]*?android:windowBackground">@drawable/launch_background</item>',
        ).hasMatch(xml),
        isTrue,
      );
      expect(
        RegExp(
          r'<style name="NormalTheme"[\s\S]*?android:windowBackground">@drawable/launch_background</item>',
        ).hasMatch(xml),
        isTrue,
      );
    });

    test('values-night/styles.xml：深色系统下同样不用 ?android:colorBackground', () {
      final xml = stripComments(readRes('values-night/styles.xml'));
      expect(xml, isNot(contains('?android:colorBackground')));
      expect(xml, contains('@drawable/launch_background'));
    });

    test('drawable-v21/launch_background.xml：底色是固定白，不是系统背景', () {
      // v21 的 drawable 优先级高于 drawable/，接口 21+ 真机走这一个。
      final xml = stripComments(readRes('drawable-v21/launch_background.xml'));
      expect(xml, isNot(contains('?android:colorBackground')));
      expect(xml, contains('@android:color/white'));
    });

    test('drawable/launch_background.xml：保持固定白', () {
      final xml = stripComments(readRes('drawable/launch_background.xml'));
      expect(xml, contains('@android:color/white'));
      expect(xml, isNot(contains('?android:colorBackground')));
    });

    test(
      'values/styles.xml 与 values-night/styles.xml：colorBackground 也钉成浅色',
      () {
        // S2：Theme.Black 基类的 colorBackground = @color/black。只要有窗口属性被系统
        // 解析失败而走 windowBackgroundFallback → ?attr/colorBackground，深色系统下就会露黑。
        for (final String path in const <String>[
          'values/styles.xml',
          'values-night/styles.xml',
        ]) {
          final String xml = stripComments(readRes(path));
          expect(
            xml,
            contains(
              'android:colorBackground">@color/launch_window_background</item>',
            ),
            reason: '$path 必须显式覆盖 colorBackground，否则深色系统回退路径会闪黑',
          );
        }
      },
    );
  });

  /// S2 真机「改完 S1 仍闪黑」的根因层：Android 12+ 的**系统 splash**。
  ///
  /// targetSdk ≥ 31 时系统强制用 android.window.SplashScreen 画启动画面，它的背景取自
  /// `windowSplashScreenBackground`，而不是 `windowBackground`（AOSP
  /// SplashscreenContentDrawer.getWindowAttrs）。没设该属性时值是平台基类的
  /// `@color/transparent`，于是系统退回「从 windowBackground 的 drawable 估主色」，
  /// 而 Palette 默认过滤器会丢掉纯白 → 取不到 swatch → 兜底 `Color.BLACK`。
  /// 这些断言就是钉住「12+ 的 splash 背景必须显式给成浅色」。
  group('S2 根因：Android 12+ 系统 splash 必须显式指定浅色背景', () {
    test('存在 values-v31/styles.xml（否则 12+ 只能继承平台 transparent）', () {
      final File f = File('android/app/src/main/res/values-v31/styles.xml');
      expect(
        f.existsSync(),
        isTrue,
        reason:
            '没有 values-v31，windowSplashScreenBackground 会继承平台基类的 '
            '@color/transparent，触发 Palette 估色 → 纯白被过滤 → 兜底黑色',
      );
    });

    test('values-v31/styles.xml：LaunchTheme 显式设置 12+ splash 背景与空图标', () {
      final String xml = stripComments(readRes('values-v31/styles.xml'));

      // 关键一条：必须显式给 windowSplashScreenBackground，且指向颜色资源。
      expect(
        RegExp(
          r'<style name="LaunchTheme"[\s\S]*?android:windowSplashScreenBackground">@color/launch_window_splash_background</item>',
        ).hasMatch(xml),
        isTrue,
        reason:
            '12+ 系统 splash 的背景只认 windowSplashScreenBackground；'
            '不设就继承 @color/transparent，估色失败后回退黑色',
      );
      // 不能让系统自己去拿 launcher 自适应图标来画。
      expect(
        RegExp(
          r'<style name="LaunchTheme"[\s\S]*?android:windowSplashScreenAnimatedIcon">@drawable/launch_icon_none</item>',
        ).hasMatch(xml),
        isTrue,
      );
      // 12+ 分支下窗口底色也必须是确定的纯色，不能再走 drawable 估色。
      expect(
        RegExp(
          r'<style name="LaunchTheme"[\s\S]*?android:windowBackground">@color/launch_window_background</item>',
        ).hasMatch(xml),
        isTrue,
      );
      expect(xml, isNot(contains('?android:colorBackground')));
    });

    test('values-night-v31/styles.xml：深色系统 + 12+ 同样是固定浅色', () {
      final String xml = stripComments(readRes('values-night-v31/styles.xml'));
      // 用户已决定「启动窗口固定浅色」，深色系统下**不允许**改成深色。
      expect(xml, contains('>@color/launch_window_splash_background</item>'));
      expect(
        xml,
        contains(
          'android:windowSplashScreenAnimatedIcon">@drawable/launch_icon_none</item>',
        ),
      );
      expect(xml, isNot(contains('?android:colorBackground')));
      expect(xml, isNot(contains('@android:color/black')));
      expect(xml, isNot(contains('@color/black')));
    });

    test('values/colors.xml：启动相关颜色全部是固定浅色（含深色系统）', () {
      final String xml = stripComments(readRes('values/colors.xml'));
      // 两个 splash/窗口色都必须是纯白，而不是跟随系统或引用别的色。
      expect(
        RegExp(
          r'<color name="launch_window_background">(#FFFFFFFF|#ffffffff)</color>',
        ).hasMatch(xml),
        isTrue,
      );
      expect(
        RegExp(
          r'<color name="launch_window_splash_background">(#FFFFFFFF|#ffffffff)</color>',
        ).hasMatch(xml),
        isTrue,
      );
      // 深色系统下也必须拿同一个值：不允许出现 values-night/colors.xml 覆盖。
      expect(
        File('android/app/src/main/res/values-night/colors.xml').existsSync(),
        isFalse,
        reason: '启动窗口固定浅色，深色系统不应覆盖 launch_window_* 颜色',
      );
    });

    test('drawable/launch_icon_none.xml：是透明空图形，不是 0 字节或实色', () {
      final String xml = stripComments(
        readRes('drawable/launch_icon_none.xml'),
      );
      expect(xml, contains('@android:color/transparent'));
      // 给个明确尺寸，避免系统把它当成「无 intrinsic size」再走一遍估色。
      expect(xml, contains('108dp'));
    });

    test('Manifest：NormalTheme 的 meta-data 仍指向存在的 @style/NormalTheme', () {
      final String manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      // 主题名拼写一致 + 两个 style 都在 styles.xml 里定义，避免「指向不存在的主题」。
      expect(manifest, contains('io.flutter.embedding.android.NormalTheme'));
      expect(manifest, contains('@style/NormalTheme'));
      expect(manifest, contains('@style/LaunchTheme'));
      for (final String path in const <String>[
        'values/styles.xml',
        'values-night/styles.xml',
        'values-v31/styles.xml',
        'values-night-v31/styles.xml',
      ]) {
        final String xml = stripComments(readRes(path));
        expect(
          xml,
          contains('<style name="LaunchTheme"'),
          reason: '$path 缺 LaunchTheme',
        );
        expect(
          xml,
          contains('<style name="NormalTheme"'),
          reason: '$path 缺 NormalTheme',
        );
      }
    });
  });

  group('S1 第二层：main.dart 的 MaterialApp.builder 必须保留', () {
    testWidgets('根 App 的 builder 仍然铺一层 scaffoldBackgroundColor', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [
          secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const DshRApp()),
      );
      await tester.pump();

      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.builder, isNotNull, reason: '0.1.7 的 builder 层不能删');

      // builder 产出的第一层是 ColoredBox，颜色 = 当前主题的 scaffoldBackgroundColor。
      final coloredBox = tester.widget<ColoredBox>(
        find
            .descendant(
              of: find.byType(MaterialApp),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(
        coloredBox.color,
        Theme.of(tester.element(find.byType(ColoredBox).first))
            .scaffoldBackgroundColor,
      );

      await tester.pumpWidget(const SizedBox());
    });
  });
}
