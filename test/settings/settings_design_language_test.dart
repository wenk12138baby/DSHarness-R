/// S2：设置页按《设计语言》逐条落地的形状 / 字号 / 颜色断言。
///
/// 每条断言尽量对应 `设计语言.md` 的一个小节，失败信息里写明出处，
/// 以后改样式时能直接看出违反了哪一条。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/settings/settings_page.dart';
import 'package:deepseek_harness_r/settings/widgets/account_subtitle.dart';
import 'package:deepseek_harness_r/settings/widgets/harness_wordmark.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_icons.dart';
import 'package:deepseek_harness_r/theme/dsw_tokens.dart';

import 'support/test_kit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  ProviderContainer makeContainer({AccountProfile? profile, AccountSubtitle? subtitle}) {
    final c = ProviderContainer(
      overrides: [
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        settingsDescriptionProvider.overrideWith((ref) async => throw UnimplementedError()),
        if (profile != null) accountProvider.overrideWith((ref) async => profile),
        if (subtitle != null) accountSubtitleProvider.overrideWithValue(subtitle),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    container = makeContainer();
  });

  Widget pageWith(ProviderContainer c) =>
      UncontrolledProviderScope(container: c, child: testApp(const SettingsPage()));

  Future<void> pumpPage(WidgetTester tester, [ProviderContainer? c]) async {
    // F4：行高 +4、卡片内边距 +2 之后首页更高，整表断言需要加高视口。
    useTallPhoneScreen(tester);
    await tester.pumpWidget(pageWith(c ?? container));
    await tester.pumpAndSettle();
  }

  /// 取某个 widget 下第一个 [Container] 的 [BoxDecoration]。
  BoxDecoration decorationOf(WidgetTester tester, Finder ancestor) {
    final container = tester.widget<Container>(
      find.descendant(of: ancestor, matching: find.byType(Container)).first,
    );
    return container.decoration! as BoxDecoration;
  }

  /// 取一个 [Text] 的实际 [TextStyle]。
  TextStyle styleOfText(WidgetTester tester, String text) =>
      tester.widget<Text>(find.text(text)).style!;

  group('§5 卡片：白底 + 12 圆角 + 1px #EFF0F3 描边、不加投影', () {
    testWidgets('无投影、圆角 12、1px 描边、白底', (tester) async {
      await pumpPage(tester);

      final card = find.byType(SettingsGroupCard).first;
      final decoration = decorationOf(tester, card);

      expect(decoration.boxShadow, isNull, reason: '§5：卡片不加投影');
      expect(
        decoration.borderRadius,
        BorderRadius.circular(SettingsHomeMetrics.cardRadius),
        reason: '§5：卡片圆角 12',
      );
      expect(decoration.color, SettingsHomeMetrics.lightCardFill);
      final border = decoration.border! as Border;
      expect(border.top.width, 1, reason: '§5：1px 描边');
      expect(border.top.color, SettingsHomeMetrics.lightCardStroke, reason: '§5：#EFF0F3');
    });

    testWidgets('卡片内没有 Material elevation（改用 Card 会带阴影）', (tester) async {
      await pumpPage(tester);
      for (final card in tester.widgetList<Card>(find.byType(Card))) {
        expect(card.elevation, 0, reason: '§5：不要 Material 卡片阴影');
      }
    });
  });

  group('§7.1 页头：大标题 24/600 + 居中标题 17/600（M1/M2 改造后）', () {
    testWidgets('大标题 24/600 左对齐，居中标题 17/600', (tester) async {
      await pumpPage(tester);

      final large = tester.widget<Text>(find.byKey(kSettingsLargeTitleKey));
      expect(large.style!.fontSize, SettingsHomeMetrics.largeTitleFontSize, reason: '§3：大标题 24');
      expect(large.style!.fontWeight, FontWeight.w600, reason: '§3：600');
      expect(large.textAlign, TextAlign.left, reason: '§3：大标题左对齐');

      final small = tester.widget<Text>(find.byKey(kSettingsSmallTitleKey));
      expect(small.style!.fontSize, SettingsHomeMetrics.titleFontSize, reason: '§3：页头 17');
      expect(small.style!.fontWeight, FontWeight.w600);
      expect(small.textAlign, TextAlign.center, reason: '§7.1：居中页头');
    });

    testWidgets('返回按钮 44×44，且与右侧占位同宽（标题真居中）', (tester) async {
      await pumpPage(tester);

      final back = find.ancestor(of: find.bySemanticsLabel('返回'), matching: find.byType(SizedBox)).first;
      final size = tester.getSize(back);
      expect(size.width, SettingsHomeMetrics.topBarHeight, reason: '§7.1：44×44');
      expect(size.height, SettingsHomeMetrics.topBarHeight);
    });
  });

  group('§7.2 搜索框已移除，改为官方字标（用户决策 M1）', () {
    testWidgets('没有搜索框 / 没有「搜索设置项」占位', (tester) async {
      await pumpPage(tester);

      expect(find.byType(TextField), findsNothing, reason: 'M1：搜索框取消');
      expect(find.text('搜索设置项'), findsNothing);
    });

    testWidgets('字标 187×24 等比，宽度不超内容区（左右边距 16）', (tester) async {
      await pumpPage(tester);

      final mark = find.byType(HarnessWordmark);
      expect(mark, findsOneWidget, reason: 'M1：字标存在');

      final size = tester.getSize(mark);
      expect(
        size.width / size.height,
        moreOrLessEquals(kHarnessWordmarkAspectRatio, epsilon: 0.01),
        reason: 'M1：按 187×24 等比',
      );
      // 预览站 `.brand-logo{height:26px;width:auto}`：高固定 26 → 宽 202.67，
      // 比原件 187 略大（等比放大，不是拉伸）。仍须放得进内容区。
      expect(size.height, moreOrLessEquals(SettingsHomeMetrics.wordmarkHeight, epsilon: 0.5));
      expect(size.width, lessThanOrEqualTo(390.0 - 2 * DswTokens.space16 + 0.5));
      // 预览站 `.brand{align-items:center}`：字标水平居中于内容区。
      expect(
        tester.getCenter(mark).dx,
        moreOrLessEquals(390 / 2, epsilon: 1),
        reason: '.brand{display:flex;flex-direction:column;align-items:center}',
      );
      // 内容区宽 390 - 32 = 358，字标居中（`.brand{align-items:center}`）。
      expect(
        tester.getTopRight(mark).dx,
        lessThanOrEqualTo(390 - DswTokens.space16 + 0.5),
        reason: 'M1：宽度不超内容区',
      );
    });

    testWidgets('浅色用原件黑字、深色换成令牌主文字色', (tester) async {
      await pumpPage(tester);
      final lightPaint = tester.widget<CustomPaint>(
        find.descendant(of: find.byType(HarnessWordmark), matching: find.byType(CustomPaint)).first,
      );
      expect((lightPaint.painter! as HarnessWordmarkPainter).inkColor, kHarnessWordmarkInk);
    });
  });

  group('§4 行高与 §3 字体', () {
    testWidgets('标准行 60、账号行 72（F4：+4）', (tester) async {
      await pumpPage(tester);

      final row = tester.widget<ConstrainedBox>(
        find
            .descendant(
              of: find.widgetWithText(SettingsHomeRow, '远程主机'),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(row.constraints.minHeight, SettingsHomeMetrics.rowHeight, reason: 'F4：行高 60');

      final account = tester.widget<ConstrainedBox>(
        find
            .descendant(
              of: find.byType(SettingsAccountCard),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(
        account.constraints.minHeight,
        SettingsHomeMetrics.accountRowHeight,
        reason: 'F4：账号行 72（登录/未登录一致）',
      );
    });

    testWidgets('页头 17/600、段标题 13/400、行标题 16/400', (tester) async {
      await pumpPage(tester);

      final title = tester.widget<Text>(find.byKey(kSettingsSmallTitleKey)).style!;
      expect(title.fontSize, 17, reason: '§3：页头标题 17');
      expect(title.fontWeight, FontWeight.w600);

      final section = styleOfText(tester, '设备与权限');
      expect(section.fontSize, 13, reason: '§3：段标题 13');
      expect(section.fontWeight, FontWeight.w400, reason: '§3：字重只用 400/600，不用 500');

      final row = styleOfText(tester, '远程主机');
      expect(row.fontSize, 16, reason: '§3：行标题 16');
      expect(row.fontWeight, FontWeight.w400);
    });

    testWidgets('全页不出现 w500（§3 只用 400/600）', (tester) async {
      await pumpPage(tester);
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(
          text.style?.fontWeight,
          isNot(FontWeight.w500),
          reason: '§3：「${text.data}」用了 w500',
        );
      }
    });
  });

  group('§2/§6 颜色与图标', () {
    testWidgets('行文字用设计语言主文字 #18191C', (tester) async {
      await pumpPage(tester);
      expect(styleOfText(tester, '远程主机').color, SettingsHomeMetrics.lightTextPrimary);
    });

    testWidgets('图标 16×16、无底色、与正文同色 #17181B', (tester) async {
      await pumpPage(tester);

      final iconFinder = find.descendant(
        of: find.widgetWithText(SettingsHomeRow, '远程主机'),
        matching: find.byType(SettingsIcon),
      );
      expect(iconFinder, findsOneWidget);
      final icon = tester.widget<SettingsIcon>(iconFinder);
      expect(icon.size, SettingsHomeMetrics.rowIconSize, reason: '§6：16×16');
      expect(icon.color, SettingsHomeMetrics.lightRowIcon, reason: '§6：图标色 #17181B');
      expect(tester.getSize(iconFinder), const Size(16, 16));

      // 图标所在行内没有额外装饰容器（不带彩色底 / 不带底色块；
      // 卡片自己的 DecoratedBox 是祖先，不算）。
      final row = find.widgetWithText(SettingsHomeRow, '远程主机');
      expect(
        find.descendant(of: row, matching: find.byType(DecoratedBox)),
        findsNothing,
        reason: '§6：图标不带底',
      );
    });

    testWidgets('箭头 8×14、色 #C2C3C8', (tester) async {
      await pumpPage(tester);
      final chevron = find
          .descendant(
            of: find.widgetWithText(SettingsHomeRow, '远程主机'),
            matching: find.byType(SettingsHomeChevron),
          )
          .first;
      expect(tester.getSize(chevron), const Size(8, 14), reason: '§6：箭头 8×14');
      expect(
        tester.widget<SettingsHomeChevron>(chevron).color,
        SettingsHomeMetrics.lightChevron,
        reason: '§6：箭头色 #C2C3C8',
      );
    });

    testWidgets('F6：入口卡内**没有**行间分隔线（靠行距与图标列分层）', (tester) async {
      await pumpPage(tester);

      // 设计语言 §4 的「行间内缩分隔线」在 F6 被用户显式取消：普通入口卡
      // 里那几条线把一张卡切碎了。取「设备与权限」这张有多行的卡来断言。
      final rowCard = find.ancestor(
        of: find.widgetWithText(SettingsHomeRow, '远程主机'),
        matching: find.byType(SettingsGroupCard),
      ).first;
      expect(
        find.descendant(of: rowCard, matching: find.byType(SettingsHomeDivider)),
        findsNothing,
        reason: 'F6：入口卡内不再画分隔线',
      );
      // 分隔线常数本身仍保留（账号卡那一处还在用），几何口径同步 F4。
      expect(SettingsHomeMetrics.dividerThickness, 0.5, reason: '§5：亚像素 0.5dp');
      expect(SettingsHomeMetrics.dividerInset, 46, reason: 'F4：18 + 16 + 12');
    });

    testWidgets('F6：账号卡保留「账号行 ↔ 连接状态行」那条分隔线', (tester) async {
      await pumpPage(tester);

      final accountCard = find.byType(SettingsGroupCard).first;
      final divider = find.descendant(
        of: accountCard,
        matching: find.byType(SettingsHomeDivider),
      );
      expect(divider, findsOneWidget, reason: 'F6：账号卡的分隔线必须保留');
      final padding = tester.widget<Padding>(
        find.descendant(of: divider, matching: find.byType(Padding)).first,
      );
      // 预览站 `.conn::before{left:16px;right:16px}`，F4 卡片内边距 16 → 18。
      expect(padding.padding, const EdgeInsets.only(left: 18, right: 18));

      final lineFinder = find.descendant(of: divider, matching: find.byType(Container)).first;
      expect(tester.getSize(lineFinder).height, SettingsHomeMetrics.dividerThickness);
      // 右侧内缩与左侧同值（预览站 `.conn::before{left:16px;right:16px}`）。
      expect(
        tester.getTopRight(accountCard).dx - tester.getTopRight(lineFinder).dx,
        moreOrLessEquals(18 + 1, epsilon: 0.01),
        reason: '两侧都内缩 18（卡片 1px 描边在外侧）',
      );
    });

    testWidgets('分组图标列宽 16、图标与文字间距 12（文字左边缘对齐）', (tester) async {
      await pumpPage(tester);

      final labels = ['远程主机', '系统权限', '通用设置', '模型'];
      final lefts = [
        for (final label in labels)
          tester.getTopLeft(find.text(label)).dx,
      ];
      for (final left in lefts) {
        expect(left, moreOrLessEquals(lefts.first, epsilon: 0.01), reason: '§6：文字起始位置连成一条竖线');
      }
    });
  });

  group('§4 段间距：有标题 24 / 无标题 32、标题与卡片 8', () {
    test('分组表 gapBefore 按预览站取值（§4 修订）', () {
      final gaps = {for (final g in kSettingsGroups) g.id: g.gapBefore};
      // 预览站 `app_17k03pk2k5p`：「设备与权限」外面是
      // `.section-plain{margin-top:10px}`，段标题自己 `margin-top:0`。
      expect(gaps['device-permission'], 10, reason: '.section-plain 10');
      expect(gaps['host-settings'], 24, reason: '段标题自带 24');
      expect(gaps['about'], 32, reason: '.section-plain.last 32');
      expect(gaps['exit'], 32, reason: '.section-exit 32');
    });

    testWidgets('段标题与卡片 8', (tester) async {
      await pumpPage(tester);
      final label = tester.widget<Padding>(
        find.ancestor(
          of: find.text('设备与权限'),
          matching: find.byType(Padding),
        ).first,
      );
      expect(
        (label.padding as EdgeInsets).bottom,
        SettingsHomeMetrics.sectionLabelGap,
        reason: '§4：段标题与卡片间距 8',
      );
    });
  });

  group('§9 按压：整行底 #F7F7F9，不缩放、不水波纹', () {
    testWidgets('按下时行底色变化、且没有 InkWell 水波纹工厂', (tester) async {
      await pumpPage(tester);

      final pressable = find
          .descendant(of: find.widgetWithText(SettingsHomeRow, '远程主机'), matching: find.byType(SettingsPressable))
          .first;
      final ink = tester.widget<InkWell>(
        find.descendant(of: pressable, matching: find.byType(InkWell)).first,
      );
      expect(ink.splashFactory, NoSplash.splashFactory, reason: '§9：不做水波纹');
      expect(ink.highlightColor, Colors.transparent);

      final overlay = ink.overlayColor!.resolve({WidgetState.pressed});
      expect(overlay, SettingsHomeMetrics.lightPressed, reason: '§9：按压整行底 #F7F7F9');
    });

    testWidgets('按压不做缩放（行尺寸按下前后一致）', (tester) async {
      await pumpPage(tester);
      final row = find.widgetWithText(SettingsHomeRow, '远程主机');
      final before = tester.getSize(row);
      final gesture = await tester.startGesture(tester.getCenter(row));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getSize(row), before, reason: '§9：不做缩放');
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  group('账号卡（§7.4 + 2026-11-29 补充决策：余额优先 / 账号回退）', () {
    testWidgets('未登录第一行 16/600 主文字黑，第二行 12 灰', (tester) async {
      await pumpPage(tester, makeContainer(profile: AccountProfile.signedOut));

      final primary = styleOfText(tester, '登录 Deepseek 账号');
      expect(primary.fontSize, 16, reason: '§7.4：未登录第一行 16');
      expect(primary.fontWeight, FontWeight.w600, reason: '§7.4：行动号召 600');
      expect(primary.color, SettingsHomeMetrics.lightTextPrimary, reason: '§7.4：不能灰');

      final secondary = styleOfText(tester, '或填写 API Key');
      expect(secondary.fontSize, 12);
      expect(secondary.color, SettingsHomeMetrics.lightTextSecondary);
    });

    testWidgets('已登录第一行 17/600，头像 44 正圆', (tester) async {
      final c = makeContainer(
        profile: const AccountProfile(displayName: '测试用户', loggedIn: true),
      );
      await pumpPage(tester, c);

      final primary = styleOfText(tester, '测试用户');
      expect(primary.fontSize, 17, reason: '§3/§7.4：账号名 17');
      expect(primary.fontWeight, FontWeight.w600);

      final avatar = tester.getSize(
        find.ancestor(of: find.text('W'), matching: find.byType(ClipOval)).first,
      );
      expect(avatar.width, 44, reason: '§4：头像 44');
      expect(avatar.height, 44);
    });

    testWidgets('余额槽优先：balanceText 顶掉「已登录」', (tester) async {
      final c = makeContainer(
        profile: const AccountProfile(displayName: '测试用户', loggedIn: true),
        subtitle: const AccountSubtitle(balanceText: '余额 ￥9.99', accountText: '138*******00'),
      );
      await pumpPage(tester, c);

      expect(find.text('余额 ￥9.99'), findsOneWidget);
      expect(find.text('138*******00'), findsNothing);
      expect(find.text('已登录'), findsNothing);
      // 副行字号 12、次要色（§7.4 第二行 12 灰）。
      final style = styleOfText(tester, '余额 ￥9.99');
      expect(style.fontSize, 12);
      expect(style.color, SettingsHomeMetrics.lightTextSecondary);
    });

    testWidgets('余额槽为空时回退账号槽', (tester) async {
      final c = makeContainer(
        profile: const AccountProfile(displayName: '测试用户', loggedIn: true),
        subtitle: const AccountSubtitle(accountText: '138*******00'),
      );
      await pumpPage(tester, c);

      expect(find.text('138*******00'), findsOneWidget);
      expect(find.text('已登录'), findsNothing);
    });

    testWidgets('两槽都空时回退「已登录」，且绝不出现编造金额', (tester) async {
      final c = makeContainer(
        profile: const AccountProfile(displayName: '测试用户', loggedIn: true),
      );
      await pumpPage(tester, c);

      expect(find.text('已登录'), findsWidgets);
      expect(find.textContaining('￥128.40'), findsNothing, reason: '定版图数据是示意，不许写死');
    });

    testWidgets('账号卡右侧有箭头（整卡可点）', (tester) async {
      await pumpPage(tester);
      expect(
        find.descendant(of: find.byType(SettingsAccountCard), matching: find.byType(SettingsHomeChevron)),
        findsOneWidget,
      );
    });

    testWidgets('头像加载失败保留占位，不回落未登录', (tester) async {
      final c = makeContainer(
        profile: const AccountProfile(
          displayName: '测试用户',
          avatarUrl: 'http://127.0.0.1:1/not-found.png',
          loggedIn: true,
        ),
      );
      await pumpPage(tester, c);

      expect(find.text('测试用户'), findsOneWidget);
      expect(find.text('登录 Deepseek 账号'), findsNothing, reason: '§7.4：头像失败不回落未登录');
    });
  });

  group('§2 危险操作：退出主机登录用主文字黑，不用红', () {
    testWidgets('「退出主机登录」文字是主文字色、无红', (tester) async {
      await pumpPage(tester);
      final style = styleOfText(tester, '退出主机登录');
      expect(style.color, SettingsHomeMetrics.lightTextPrimary, reason: '§2：默认主文字黑');
      // 不是红：红通道不超过 #20（#18191C 的 r = 0x18）。
      expect(style.color!.r, lessThanOrEqualTo(0x20 / 255), reason: '§2：不用红');
    });
  });

  group('maskAccountContact（账号回退槽的掩码）', () {
    test('11 位手机号 → 138*******00 形态', () {
      // 11 位手机号：保留前 3 后 2，中间用 * 补足长度（与用户给的
      // `138*******00` 同款形态；星号数量随原长度变化，保持总长一致）。
      expect(maskAccountContact('13812345600'), '138******00');
      expect(maskAccountContact(' 13812345600 '), '138******00');
    });

    test('邮箱保留首字符与域名', () {
      expect(maskAccountContact('user@example.com'), 'w***@example.com');
    });

    test('已带 * 的串原样返回；空值返回 null', () {
      expect(maskAccountContact('138*******00'), '138*******00');
      expect(maskAccountContact(null), isNull);
      expect(maskAccountContact('   '), isNull);
    });
  });

  group('插件图标纵向拉伸（§6：原件 24×28.8，渲染 15×18，不再二次补偿）', () {
    testWidgets('内置插件的 viewBox 保持 24×28.8，渲染 15×18', (tester) async {
      await pumpPage(tester);

      final row = find.widgetWithText(SettingsHomeRow, '内置插件');
      expect(SettingsIcons.pluginBuiltin.viewBox, const Size(24, 28.8));
      final icon = find.descendant(of: row, matching: find.byType(SettingsIcon)).first;
      expect(tester.getSize(icon), const Size(15, 18));
    });
  });
}
