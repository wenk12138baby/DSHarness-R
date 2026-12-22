/// 「关于」页定版（用户 2026-11-29 决策 10 条）：文案逐字、版本运行时读、
/// 两行点击留空、深浅色跟随。
///
/// 预览站 `app_17jywuux1ck` 是本轮 UI 与文案的 ground truth；本文件里所有
/// 字面量都从预览站原文**逐字**抄来，不做「顺手修正」（用户明确要求保留
/// `HTTP/HTTPS 、SSH` 的空格与措辞）。
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/settings/about/about_page.dart';
import 'package:deepseek_harness_r/settings/widgets/dsh_bottom_sheet.dart' show DshBottomSheetPanel;
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

/// 简介两段的原文（逐字，含原文空格）。
const String kIntro1 =
    'DS Harness R 通过 HTTP/HTTPS 、SSH 隧道连接主机，实现远程使用会话、Agent 与设置。';
const String kIntro2 =
    '账号登录状态、个人资料与会话数据都保存在主机端；App 仅保存连接所需的主机地址与访问令牌，除你主动连接的主机外，不会向任何第三方发送数据。';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 用手机竖屏 + 指定亮度构建关于页（版本号用 provider 注入假值）。
  Widget aboutApp({String version = '0.1.8', Brightness brightness = Brightness.light}) {
    return ProviderScope(
      overrides: [
        appVersionProvider.overrideWith((ref) async => appVersionDisplay(version)),
      ],
      child: MaterialApp(
        theme: buildDswTheme(brightness),
        home: const AboutPage(),
      ),
    );
  }

  Future<void> pumpAbout(
    WidgetTester tester, {
    String version = '0.1.8',
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // 剪贴板 / 平台通道在测试里没有实现，给个空实现避免点击复制时报错。
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await tester.pumpWidget(aboutApp(version: version, brightness: brightness));
    await tester.pumpAndSettle();
  }

  /// 页面里「所有可见文本」拼起来，用来做「不含某串」的断言。
  String allText(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
      .join('\n');

  // ── 1. 名称 / 行标签 / 底部小字 ──────────────────────────────────────────

  group('页面结构（预览站定版）', () {
    testWidgets('含 DS Harness R / DSHarness-R / Built with Flutter / 声明 / 作者', (tester) async {
      await pumpAbout(tester);

      expect(find.text('关于'), findsOneWidget, reason: '居中页头标题');
      expect(find.text('DS Harness R'), findsOneWidget, reason: '主图标下方应用名');
      expect(find.text(kAboutBuiltWith), findsOneWidget, reason: '底部小字 Built with Flutter');
      expect(find.text(kAboutOpenSourceLine), findsWidgets, reason: '「非官方应用，项目已开源。」');
      expect(find.text('温克Baby'), findsOneWidget, reason: '原作者行');
      expect(find.text('DSHarness-R'), findsOneWidget, reason: 'GitHub 行的显示名');
    });

    testWidgets('四个行标签齐全：版本 / 原作者 / 检查更新 / GitHub 地址', (tester) async {
      await pumpAbout(tester);
      for (final label in const ['版本', '原作者', '检查更新', 'GitHub 地址']) {
        expect(find.text(label), findsOneWidget, reason: '缺行：$label');
      }
    });

    testWidgets('使用现有 icon_256.png，且全页只有主图标一处投影', (tester) async {
      await pumpAbout(tester);

      final images = tester.widgetList<Image>(find.byType(Image)).toList();
      expect(images, hasLength(1), reason: '关于页只有主图标一张图');
      final asset = images.single.image;
      expect(asset, isA<AssetImage>());
      expect((asset as AssetImage).assetName, 'assets/branding/icon_256.png');

      // 唯一投影：找出带 boxShadow 的 BoxDecoration，应当只有图标那一处。
      final shadows = tester
          .widgetList<Container>(find.byType(Container))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.boxShadow != null)
          .toList();
      expect(shadows, hasLength(1), reason: '§5：全页仅主图标一处轻投影');
      expect(shadows.single.boxShadow, AboutMetrics.iconShadow);
      // 图标圆角 20。
      expect(shadows.single.borderRadius, BorderRadius.circular(AboutMetrics.iconRadius));
    });

    testWidgets('信息卡：白底 12 圆角 1px 描边、无投影', (tester) async {
      await pumpAbout(tester);

      // 信息卡 = 第一个带描边的 Container（在图标之后）。
      final cards = tester
          .widgetList<Container>(find.byType(Container))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.border != null)
          .toList();
      expect(cards, isNotEmpty);
      final card = cards.first;
      expect(card.boxShadow, isNull, reason: '§5：卡片不加投影');
      expect(card.borderRadius, BorderRadius.circular(SettingsHomeMetrics.cardRadius));
      expect((card.border! as Border).top.width, SettingsHomeMetrics.cardBorderWidth);
    });
  });

  // ── 2. 简介原文逐字 ──────────────────────────────────────────────────────

  group('简介保留预览站原文（不修正、不删改）', () {
    testWidgets('第一段逐字', (tester) async {
      await pumpAbout(tester);
      expect(find.text(kIntro1), findsOneWidget);
      // 逐字断言关键片段（防止以后被「顺手改成 SSH 端口转发」）。
      expect(find.textContaining('HTTP/HTTPS 、SSH 隧道连接主机'), findsOneWidget);
      expect(find.textContaining('实现远程使用会话、Agent 与设置。'), findsOneWidget);
    });

    testWidgets('第二段逐字', (tester) async {
      await pumpAbout(tester);
      expect(find.text(kIntro2), findsOneWidget);
      expect(find.textContaining('账号登录状态、个人资料与会话数据都保存在主机端'), findsOneWidget);
      expect(find.textContaining('App 仅保存连接所需的主机地址与访问令牌'), findsOneWidget);
      expect(find.textContaining('不会向任何第三方发送数据'), findsOneWidget);
    });

    testWidgets('「非官方应用，项目已开源。」出现两次（简介 + 底部）', (tester) async {
      await pumpAbout(tester);
      expect(find.text(kAboutOpenSourceLine), findsNWidgets(2));
    });

    testWidgets('不出现被自行修正的措辞 / 不出现「本机安全存储」', (tester) async {
      await pumpAbout(tester);
      final text = allText(tester);
      expect(text.contains('本机安全存储'), isFalse, reason: '用户明确不要加这句');
      expect(text.contains('SSH 端口转发'), isFalse, reason: '不改 SSH 措辞');
      expect(text.contains('SSH 隧道'), isTrue);
    });
  });

  // ── 3. 版本号：运行时读取 + 只显示三段 ───────────────────────────────────

  group('版本号来自 PackageInfo（只显示三段）', () {
    testWidgets('注入 0.1.8 后显示 0.1.8，且不含 +9', (tester) async {
      await pumpAbout(tester, version: '0.1.8');

      // hero 下方 + 信息卡「版本」行，两处都是 0.1.8。
      expect(find.text('版本 0.1.8'), findsOneWidget, reason: 'hero 的版本行');
      expect(find.text('0.1.8'), findsOneWidget, reason: '信息卡版本行（纯值）');
      expect(allText(tester).contains('+9'), isFalse, reason: '不显示构建号');
    });

    testWidgets('即便平台回 0.1.8+9，界面也只显示 0.1.8', (tester) async {
      await pumpAbout(tester, version: '0.1.8+9');
      expect(find.text('版本 0.1.8'), findsOneWidget);
      expect(find.text('0.1.8'), findsOneWidget);
      expect(allText(tester).contains('+9'), isFalse);
    });

    testWidgets('版本号不再写死：不含旧常量值 0.1.0 / 预览站示意值 v2.4.1', (tester) async {
      await pumpAbout(tester);
      final text = allText(tester);
      expect(text.contains('0.1.0'), isFalse, reason: '删掉写死的 kAppVersion');
      expect(text.contains('v2.4.1'), isFalse, reason: '预览站版本号只是示意，不照抄');
    });

    testWidgets('appVersionDisplay 只取 + 之前的三段', (tester) async {
      expect(appVersionDisplay('0.1.8'), '0.1.8');
      expect(appVersionDisplay('0.1.8+9'), '0.1.8');
      expect(appVersionDisplay(' 1.2.3+42 '), '1.2.3');
      expect(appVersionDisplay(''), '--');
    });
  });

  // ── 4. 两行点击留空 ──────────────────────────────────────────────────────

  group('检查更新 / GitHub 地址：点击无反应', () {
    testWidgets('「检查更新」不弹层、不提示、不跳转', (tester) async {
      await pumpAbout(tester);
      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing, reason: '不提示');
      expect(find.byType(AlertDialog), findsNothing, reason: '不弹层');
      expect(find.byType(BottomSheet), findsNothing, reason: '不弹层');
      expect(find.byType(AboutPage), findsOneWidget, reason: '不跳转');
    });

    testWidgets('「GitHub 地址」与值 DSHarness-R 点击无反应', (tester) async {
      await pumpAbout(tester);

      await tester.tap(find.text('GitHub 地址'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DSHarness-R'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      // 真实 URL 不进代码 / 不进界面。
      expect(allText(tester).contains('https://github.com/'), isFalse);
    });

    testWidgets('两行都不带按压反馈（没有 InkWell / 没有 GestureDetector）', (tester) async {
      await pumpAbout(tester);

      for (final label in const ['检查更新', 'GitHub 地址']) {
        expect(
          find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
          findsNothing,
          reason: '$label 行不可点，不能包 InkWell',
        );
        expect(
          find.ancestor(of: find.text(label), matching: find.byType(GestureDetector)),
          findsNothing,
          reason: '$label 行不可点，不能挂手势',
        );
      }
      // 值行同理。
      expect(
        find.ancestor(of: find.text('原作者'), matching: find.byType(InkWell)),
        findsNothing,
      );

      // 全页三个可点控件：页头返回 + 「下载日志」行 + 「复制版本信息」按钮。
      final ills = find.descendant(
        of: find.byType(AboutPage),
        matching: find.byType(InkWell),
      );
      expect(ills, findsNWidgets(3));
      expect(find.byKey(const ValueKey<String>('about-back')), findsOneWidget);
    });
  });

  // ── 5. 深浅色跟随 ────────────────────────────────────────────────────────

  group('深浅色背景跟随（令牌）', () {
    Color scaffoldBackground(WidgetTester tester) => tester
        .widget<Scaffold>(find.byType(Scaffold))
        .backgroundColor!;

    testWidgets('浅色：白底 + 深色主文字', (tester) async {
      await pumpAbout(tester, brightness: Brightness.light);

      expect(scaffoldBackground(tester), SettingsHomeMetrics.lightPageBackground);
      final name = tester.widget<Text>(find.text('DS Harness R'));
      expect(name.style!.color, SettingsHomeMetrics.lightTextPrimary);
    });

    testWidgets('深色：令牌 bgPrimary + 深色文字跟随', (tester) async {
      await pumpAbout(tester, brightness: Brightness.dark);

      final darkTokens = buildDswTheme(Brightness.dark).scaffoldBackgroundColor;
      expect(scaffoldBackground(tester), darkTokens);
      expect(
        scaffoldBackground(tester),
        isNot(SettingsHomeMetrics.lightPageBackground),
        reason: '深色不能仍是浅色底',
      );
      final name = tester.widget<Text>(find.text('DS Harness R'));
      expect(
        name.style!.color,
        isNot(SettingsHomeMetrics.lightTextPrimary),
        reason: '深色主文字要换令牌色',
      );
    });
  });

  // ── 6. 复制版本信息 ──────────────────────────────────────────────────────

  group('复制版本信息', () {
    testWidgets('内容为「DS Harness R 0.1.8 / DSHarness-R」，不含 github.com', (tester) async {
      await pumpAbout(tester);

      // pumpAbout 会先装一个空的平台通道桩，这里在它之后覆盖成能截获剪贴板的。
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );

      await tester.tap(find.text(kAboutCopyLabel));
      await tester.pumpAndSettle();

      expect(copied, 'DS Harness R 0.1.8 / DSHarness-R');
      expect(copied!.contains('github.com'), isFalse);
      // F5：复制成功提示改走底部弹层（单按钮「确认」）。
      expect(find.byType(DshBottomSheetPanel), findsOneWidget);
      expect(find.text(kAboutCopiedTitle), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
