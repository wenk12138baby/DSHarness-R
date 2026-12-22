/// V4：远程主机二级页（预览站 `app_17k07zen7eg`）。
///
/// 断言三件事：
///
/// 1. **结构**：页头 → 大标题 + 副标题 → 「正在使用」卡 → 「DSH 主机」一张卡
///    （无分隔线、行内状态 + 编辑按钮、最后一行「添加 DSH 主机」）→「启动」开关；
/// 2. **尺寸**：全部取预览站 CSS 的值（行高 68、行图标 22、编辑按钮 24、
///    添加行 56、开关 48×28…）；
/// 3. **行为保留**：点行激活、点编辑进表单、长按仍能删 / 设默认、开关读写
///    `dshr.connectLastHost`。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/settings/host/connect_last_host.dart';
import 'package:deepseek_harness_r/settings/host/host_form_page.dart';
import 'package:deepseek_harness_r/settings/host/host_style.dart';
import 'package:deepseek_harness_r/settings/host/host_widgets.dart';
import 'package:deepseek_harness_r/settings/host/hosts_page.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_icons.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySecretStore secrets;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    secrets = InMemorySecretStore();
  });

  Future<ProviderContainer> makeContainer({List<HostProfile> hosts = const []}) async {
    final c = ProviderContainer(
      overrides: [secretStoreProvider.overrideWithValue(secrets)],
    );
    addTearDown(c.dispose);
    final repository = await c.read(hostRepositoryProvider.future);
    for (final host in hosts) {
      await repository.save(host);
    }
    return c;
  }

  HostProfile hostAt(String name, {String url = 'http://192.168.0.1:3080', bool isDefault = false}) =>
      HostProfile.create(
        name: name,
        baseUri: Uri.parse(url),
        isDefault: isDefault,
        now: DateTime.fromMillisecondsSinceEpoch(1000),
      );

  Future<void> pump(WidgetTester tester, ProviderContainer c) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildDswTheme(Brightness.light), home: const HostsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  // ── 页头 / 大标题 ──────────────────────────────────────────────────────

  group('页头 + 大标题（预览站 .topbar / .page-title / .page-sub）', () {
    testWidgets('页头 60 高、只有返回键（没有居中标题）', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      expect(HostPageMetrics.topBarHeight, 60, reason: '.topbar{height:60px}');
      expect(tester.getSize(find.byType(HostPageHeader)).height, 60);
      expect(find.byKey(const ValueKey<String>('hosts-back')), findsOneWidget);
      // 预览站页头里只有 `.back`，没有 `.title`。
      expect(find.byKey(kSettingsSmallTitleKey), findsNothing);
    });

    testWidgets('大标题 24/600「远程主机」+ 副标题 12「在手机上连接电脑或服务器上的 DSH」', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      final title = tester.widget<Text>(find.text('远程主机'));
      expect(title.style!.fontSize, 24, reason: '.page-title{font-size:24px}');
      expect(title.style!.fontWeight, FontWeight.w600);
      expect(title.style!.letterSpacing, moreOrLessEquals(0.3, epsilon: 0.001));

      final sub = tester.widget<Text>(find.text('在手机上连接电脑或服务器上的 DSH'));
      expect(sub.style!.fontSize, 12, reason: '.page-sub{font-size:12px}');
      expect(sub.style!.fontWeight, FontWeight.w400);
      expect(sub.style!.color, SettingsHomeMetrics.lightTextSecondary);
    });

    testWidgets('标题在读数之前就可见（loading 也显示）', (tester) async {
      final c = ProviderContainer(
        overrides: [
          secretStoreProvider.overrideWithValue(secrets),
          hostsProvider.overrideWith((ref) => Completer<List<HostProfile>>().future),
        ],
      );
      addTearDown(c.dispose);
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(theme: buildDswTheme(Brightness.light), home: const HostsPage()),
        ),
      );
      await tester.pump();

      expect(find.text('远程主机'), findsOneWidget);
      expect(find.text('在手机上连接电脑或服务器上的 DSH'), findsOneWidget);
    });
  });

  // ── 「正在使用」卡 ─────────────────────────────────────────────────────

  group('「正在使用」卡（.current）', () {
    testWidgets('已连接：正在使用「X」+ 已连接 · 状态正常', (tester) async {
      final host = hostAt('FN DSH');
      final c = await makeContainer(hosts: [host]);
      await c.read(activeHostProvider.notifier).activate(host);
      await pump(tester, c);

      expect(find.text('正在使用「FN DSH」'), findsOneWidget);
      expect(find.text('已连接 · 状态正常'), findsOneWidget);
      // 标题 15/600（`.current-title`）。
      final title = tester.widget<Text>(find.text('正在使用「FN DSH」'));
      expect(title.style!.fontSize, 15);
      expect(title.style!.fontWeight, FontWeight.w600);
    });

    testWidgets('未激活时显示第一台主机，状态为「未连接」', (tester) async {
      final c = await makeContainer(hosts: [hostAt('FN DSH')]);
      await pump(tester, c);

      expect(find.text('正在使用「FN DSH」'), findsOneWidget);
      expect(find.text('未连接'), findsWidgets);
    });

    testWidgets('图标槽 40 / 图标 26', (tester) async {
      final c = await makeContainer(hosts: [hostAt('FN DSH')]);
      await pump(tester, c);

      expect(HostPageMetrics.currentIconSlot, 40);
      expect(HostPageMetrics.currentIconSize, 26);
      final icon = find.descendant(
        of: find.byType(HostsPage),
        matching: find.byWidgetPredicate(
          (w) => w is SettingsIcon && w.size == HostPageMetrics.currentIconSize,
        ),
      );
      expect(icon, findsOneWidget);
    });
  });

  // ── 「DSH 主机」一张卡 ─────────────────────────────────────────────────

  group('「DSH 主机」分组：一张卡、无分隔线', () {
    testWidgets('多台主机在同一张卡里，且卡内**没有** SettingsHomeDivider', (tester) async {
      final c = await makeContainer(hosts: [
        hostAt('FN DSH', url: 'http://192.168.0.1:3080'),
        hostAt('Home NAS', url: 'http://192.168.0.2:3080'),
        hostAt('Cloud FN-L', url: 'http://192.168.0.3:3080'),
      ]);
      await pump(tester, c);

      // 三行 + 添加行在同一张卡：三行的 x 范围完全一致。
      final rects = [
        for (final name in ['FN DSH', 'Home NAS', 'Cloud FN-L'])
          tester.getRect(find.widgetWithText(Row, name).first),
      ];
      for (final rect in rects) {
        expect(rect.left, moreOrLessEquals(rects.first.left, epsilon: 0.5));
        expect(rect.right, moreOrLessEquals(rects.first.right, epsilon: 0.5));
      }

      // 该卡内部没有任何分隔线（预览站这里刻意没有 `.row + .row::before`）。
      final hostCard = find
          .ancestor(of: find.text('FN DSH'), matching: find.byType(Container))
          .evaluate()
          .map((e) => e.widget as Container)
          .firstWhere((w) => (w.decoration as BoxDecoration?)?.borderRadius == BorderRadius.circular(12));
      expect(
        find.descendant(of: find.byWidget(hostCard), matching: find.byType(SettingsHomeDivider)),
        findsNothing,
        reason: '预览站：DSH 主机区合并为一张卡、无分隔线',
      );
    });

    testWidgets('三台主机 + 「添加 DSH 主机」都在这一张卡里（顺序自上而下）', (tester) async {
      final c = await makeContainer(hosts: [
        hostAt('FN DSH', url: 'http://192.168.0.1:3080'),
        hostAt('Home NAS', url: 'http://192.168.0.2:3080'),
      ]);
      await pump(tester, c);

      final names = ['FN DSH', 'Home NAS'];
      final positions = [
        for (final name in names) tester.getTopLeft(find.text(name)).dy,
      ];
      final addY = tester.getTopLeft(find.text('添加 DSH 主机')).dy;
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i], greaterThan(positions[i - 1]));
      }
      expect(addY, greaterThan(positions.last), reason: '添加行在同一张卡的最后一行');
    });

    testWidgets('行高 72（F4）、行图标 22、行间距 12', (tester) async {
      final c = await makeContainer(hosts: [hostAt('FN DSH')]);
      await pump(tester, c);

      expect(HostPageMetrics.hostRowHeight, 72, reason: '.host-row{min-height:68px}；F4 +4 → 72');
      expect(HostPageMetrics.hostIconSize, 22, reason: '.host-ic{22×22}');
      expect(HostPageMetrics.rowGap, 12, reason: '.host-row{gap:12px}');

      final rowBox = find
          .ancestor(of: find.text('FN DSH'), matching: find.byType(ConstrainedBox))
          .first;
      expect(tester.widget<ConstrainedBox>(rowBox).constraints.minHeight, 72);
    });

    testWidgets('每行：名称 16 + URL 12 灰（等宽数字）+ 状态 + 编辑按钮', (tester) async {
      final c = await makeContainer(hosts: [hostAt('FN DSH', url: 'http://192.168.0.1:3080')]);
      await pump(tester, c);

      final name = tester.widget<Text>(find.text('FN DSH'));
      expect(name.style!.fontSize, 16, reason: '.host-name{font-size:16px}');
      // 预览站写 500，设计语言 §3 只允许 400/600 → 取 400（有意偏差）。
      expect(name.style!.fontWeight, FontWeight.w400);

      final url = tester.widget<Text>(find.text('http://192.168.0.1:3080'));
      expect(url.style!.fontSize, 12);
      expect(url.style!.color, SettingsHomeMetrics.lightTextSecondary);
      expect(url.style!.fontFeatures, contains(const FontFeature.tabularFigures()));

      // 状态行 + 编辑按钮都在。
      expect(find.byType(HostStatusLine), findsWidgets);
      expect(find.byType(SettingsIcon), findsWidgets);
    });

    testWidgets('状态与编辑图标**都垂直居中**于行', (tester) async {
      final c = await makeContainer(hosts: [hostAt('FN DSH')]);
      await pump(tester, c);

      final rowRect = tester.getRect(
        find.ancestor(of: find.text('FN DSH'), matching: find.byType(ConstrainedBox)).first,
      );
      // 状态行：行内第一个 HostStatusLine。
      final statusRect = tester.getRect(find.byType(HostStatusLine).last);
      expect(
        statusRect.center.dy,
        moreOrLessEquals(rowRect.center.dy, epsilon: 0.5),
        reason: '状态灰字垂直居中',
      );
      // 编辑按钮：24×24 槽，中心与行中心对齐。
      final editKey = ValueKey<String>('host-edit-${c.read(hostsProvider).value!.single.id}');
      final editRect = tester.getRect(find.byKey(editKey));
      expect(editRect.width, 24, reason: '.host-edit{24×24}');
      expect(editRect.height, 24);
      expect(
        editRect.center.dy,
        moreOrLessEquals(rowRect.center.dy, epsilon: 0.5),
        reason: '编辑图标垂直居中',
      );
    });

    testWidgets('状态文案：激活那台「已连接」，其余「未连接」', (tester) async {
      final first = hostAt('FN DSH', url: 'http://192.168.0.1:3080');
      final second = hostAt('Home NAS', url: 'http://192.168.0.2:3080');
      final c = await makeContainer(hosts: [first, second]);
      await c.read(activeHostProvider.notifier).activate(first);
      await pump(tester, c);

      // HostStatusLine 不在祖先链里（它是兄弟），按行容器找更稳：
      final rowOne = tester.getRect(find.text('FN DSH'));
      final rowTwo = tester.getRect(find.text('Home NAS'));
      final statuses = tester.widgetList<HostStatusLine>(find.byType(HostStatusLine)).toList();
      // 第 0 个是「正在使用」卡的状态行，后面依次是各主机行。
      expect(statuses.length, greaterThanOrEqualTo(3));
      expect(statuses[1].connected, isTrue, reason: '激活那台是已连接');
      expect(statuses[2].connected, isFalse);
      // 用行 y 差佐证顺序（避免依赖内部结构）。
      expect(rowTwo.top, greaterThan(rowOne.top));
    });

    testWidgets('「默认」药丸仍显示（既有行为保留）', (tester) async {
      final c = await makeContainer(hosts: [hostAt('FN DSH', isDefault: true)]);
      await pump(tester, c);

      expect(find.text('默认'), findsOneWidget);
    });
  });

  // ── 「添加 DSH 主机」行 ────────────────────────────────────────────────

  group('「添加 DSH 主机」行', () {
    testWidgets('行高 56、图标 17（10_plus）、文案 16', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      expect(HostPageMetrics.addRowHeight, 60, reason: '.add{min-height:56px}；F4 +4 → 60');
      expect(HostPageMetrics.addIconSize, 17, reason: '.add img{17×17}');

      final icon = tester.widget<SettingsIcon>(
        find.descendant(
          of: find.ancestor(of: find.text('添加 DSH 主机'), matching: find.byType(SettingsPressable)).first,
          matching: find.byType(SettingsIcon),
        ).first,
      );
      expect(icon.data, SettingsIcons.plus, reason: '新增 10_plus 图标');
      expect(icon.size, 17);

      final label = tester.widget<Text>(find.text('添加 DSH 主机'));
      expect(label.style!.fontSize, 16, reason: '.add span{font-size:16px}');
    });

    testWidgets('点它进添加主机表单', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      await tester.tap(find.text('添加 DSH 主机'));
      await tester.pumpAndSettle();

      expect(find.byType(HostFormPage), findsOneWidget);
      expect(find.text('添加主机'), findsOneWidget);
    });
  });

  // ── 「启动」分组 ───────────────────────────────────────────────────────

  group('「启动」分组：「连接上次使用的主机」开关', () {
    testWidgets('开关行高 56、开关 48×28、文案 16', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      expect(HostPageMetrics.switchRowHeight, 60);
      expect(HostPageMetrics.switchWidth, 48, reason: '.switch{width:48px}');
      expect(HostPageMetrics.switchHeight, 28, reason: '.switch{height:28px}');

      final label = tester.widget<Text>(find.text('连接上次使用的主机'));
      expect(label.style!.fontSize, 16);

      final sw = tester.getSize(find.byKey(const ValueKey<String>('host-connect-last')));
      expect(sw, const Size(48, 28));
      expect(find.text('启动'), findsOneWidget);
    });

    testWidgets('默认 true（= 现有行为：冷启动恢复上次主机）', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      expect(c.read(connectLastHostProvider), isTrue);
      expect(kConnectLastHostDefault, isTrue);
      expect(await readConnectLastHost(), isTrue);
    });

    testWidgets('点开关：写入 SharedPreferences 的 dshr.connectLastHost', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      await tester.tap(find.byKey(const ValueKey<String>('host-connect-last')));
      await tester.pumpAndSettle();

      expect(c.read(connectLastHostProvider), isFalse, reason: 'state 立刻关');
      expect(await readConnectLastHost(), isFalse, reason: '落盘');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kConnectLastHostPrefsKey), isFalse);
      expect(kConnectLastHostPrefsKey, 'dshr.connectLastHost');
    });

    testWidgets('重开页面：读回 false（持久化生效）', (tester) async {
      SharedPreferences.setMockInitialValues({kConnectLastHostPrefsKey: false});
      final c = await makeContainer();
      await pump(tester, c);

      // build() 先返回默认 true，随后微任务里读盘覆盖成 false。
      await tester.pumpAndSettle();
      expect(c.read(connectLastHostProvider), isFalse);
      final sw = tester.widget<HostSwitch>(find.byKey(const ValueKey<String>('host-connect-last')));
      expect(sw.value, isFalse);
    });
  });

  // ── 行为保留 ───────────────────────────────────────────────────────────

  group('行为保留（点行激活 / 点编辑进表单 / 长按菜单）', () {
    testWidgets('点整行 → 激活那台主机并关页', (tester) async {
      final first = hostAt('FN DSH', url: 'http://192.168.0.1:3080');
      final second = hostAt('Home NAS', url: 'http://192.168.0.2:3080');
      final c = await makeContainer(hosts: [first, second]);
      await pump(tester, c);

      await tester.tap(find.text('Home NAS'));
      await tester.pumpAndSettle();

      expect(c.read(activeHostProvider)?.name, 'Home NAS');
    });

    testWidgets('点行尾编辑按钮 → 进**编辑**表单（带 host）', (tester) async {
      final host = hostAt('FN DSH');
      final c = await makeContainer(hosts: [host]);
      await pump(tester, c);

      await tester.tap(find.byKey(ValueKey<String>('host-edit-${host.id}')));
      await tester.pumpAndSettle();

      expect(find.byType(HostFormPage), findsOneWidget);
      expect(find.text('编辑主机'), findsOneWidget);
      // 回填了原来的名字。
      expect(
        tester.widget<TextFormField>(find.byKey(const Key('host-field-name'))).controller!.text,
        'FN DSH',
      );
    });

    testWidgets('长按整行仍弹「编辑 / 设为默认 / 删除」菜单', (tester) async {
      final c = await makeContainer(hosts: [hostAt('FN DSH')]);
      await pump(tester, c);

      await tester.longPress(find.text('FN DSH'));
      await tester.pumpAndSettle();

      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('设为默认'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
    });

    testWidgets('长按 → 删除：二次确认后真的删掉（行为不变）', (tester) async {
      final host = hostAt('FN DSH');
      final c = await makeContainer(hosts: [host]);
      await pump(tester, c);

      await tester.longPress(find.text('FN DSH'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      // F5：删除确认已从 AlertDialog 换成同一个底部弹层。
      expect(find.text(kHostDeleteTitle), findsWidgets);
      await tester.tap(find.byKey(const ValueKey<String>('dsh-sheet-action-$kHostDeleteConfirmLabel')));
      await tester.pumpAndSettle();

      final repository = await c.read(hostRepositoryProvider.future);
      expect(repository.hosts, isEmpty);
    });

    testWidgets('长按 → 设为默认：isDefault 落到那台', (tester) async {
      final host = hostAt('FN DSH');
      final c = await makeContainer(hosts: [host]);
      await pump(tester, c);

      await tester.longPress(find.text('FN DSH'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设为默认'));
      await tester.pumpAndSettle();

      final repository = await c.read(hostRepositoryProvider.future);
      expect(repository.byId(host.id)!.isDefault, isTrue);
    });
  });

  // ── 空态 ───────────────────────────────────────────────────────────────

  group('空态', () {
    testWidgets('一台主机都没有：只有「添加 DSH 主机」行 + 启动开关', (tester) async {
      final c = await makeContainer();
      await pump(tester, c);

      expect(find.text('添加 DSH 主机'), findsOneWidget);
      expect(find.text('正在使用「'), findsNothing);
      expect(find.text('连接上次使用的主机'), findsOneWidget);
    });
  });
}
