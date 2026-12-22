/// V1：设置一级页「账号卡下方半行连接状态」。
///
/// 预览站 `app_17k03pk2k5p` 的 `.conn` / `.conn-dot` / `.conn-text` 是 ground truth：
///
/// - 已登录 · 已连接 → `远程连接 · 已连接 · FNos DSH`（主机名来自 `activeHostProvider`）；
/// - 未登录 · 未连接 → `远程连接 · 未连接 · 请连接主机`。
///
/// 连接状态**只读** `connectionStateProvider`（`lib/shell/app_connection.dart`），
/// 本测试用覆盖的方式喂固定状态，不建任何真实连接。
library;

import 'package:dsh_client/dsh_client.dart' show DshClient, MuxOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// 屏蔽 material 里的 `ConnectionState`（与 shell 的连接状态同名）。
import 'package:material_ui/material_ui.dart' hide ConnectionState;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:deepseek_harness_r/api/account_repository.dart';
import 'package:deepseek_harness_r/api/api_providers.dart';
import 'package:deepseek_harness_r/host/host_profile.dart';
import 'package:deepseek_harness_r/host/host_providers.dart';
import 'package:deepseek_harness_r/host/secret_store.dart';
import 'package:deepseek_harness_r/settings/settings_page.dart';
import 'package:deepseek_harness_r/settings/widgets/harness_wordmark.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_home.dart';
import 'package:deepseek_harness_r/shell/app_connection.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

import '../api/support/fake_carrier.dart';

/// 固定状态的 `connectionStateProvider` 替身：构造后把 state 写成给定值，
/// 之后不再跟随真实 provider（测试只用它读 UI）。
class _FixedConnectionNotifier extends ConnectionStateNotifier {
  _FixedConnectionNotifier(super.ref, ConnectionState initial) {
    state = initial;
  }
}

const MuxOptions _fastMux = MuxOptions(
  readyTimeout: Duration(seconds: 2),
  retryCaps: [Duration(milliseconds: 20)],
);

/// 一个能塞进 `Connected` 的真 `DshClient`（链路走内存 [FakeCarrier]，不打网络）。
Future<DshClient> _fakeClient() => DshClient.connectCarrier(
  FakeCarrier(onCall: (endpoint, args) async => {'result': null}),
  muxOptions: _fastMux,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final HostProfile fnosHost = HostProfile.create(
    name: 'FNos DSH',
    baseUri: Uri.parse('http://192.168.0.1:3080'),
    now: DateTime.fromMillisecondsSinceEpoch(1000),
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// 说明：**不覆盖 `activeHostProvider`**。`ConnectionStateNotifier` 自己在构造里
  /// 监听它，覆盖成替身会触发那个监听把 state 改回 `Connecting`；
  /// 而 `Connected` 自己就带着主机名，连接状态行不需要再读 activeHost。
  ProviderContainer makeContainer({
    required ConnectionState connection,
    AccountProfile? profile,
  }) {
    final c = ProviderContainer(
      overrides: [
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        settingsDescriptionProvider.overrideWith((ref) async => throw UnimplementedError()),
        connectionStateProvider.overrideWith((ref) => _FixedConnectionNotifier(ref, connection)),
        if (profile != null) accountProvider.overrideWith((ref) async => profile),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> pump(WidgetTester tester, ProviderContainer c) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildDswTheme(Brightness.light), home: const SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  String connText(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(kSettingsConnTextKey)).data!;

  // ── 两态文案 ────────────────────────────────────────────────────────────

  group('两态文案（预览站原文）', () {
    testWidgets('已连接 → 远程连接 · 已连接 · <主机名>', (tester) async {
      final client = await _fakeClient();
      addTearDown(client.close);
      final c = makeContainer(
        connection: Connected(fnosHost, client),
        profile: const AccountProfile(displayName: '测试用户', loggedIn: true),
      );
      await pump(tester, c);

      expect(
        find.text('远程连接 · 已连接 · FNos DSH'),
        findsOneWidget,
        reason: '已连接态：主机名来自 activeHostProvider',
      );
      expect(find.text(SettingsConnectionStatusRow.disconnectedText), findsNothing);
      expect(connText(tester), '远程连接 · 已连接 · FNos DSH');
    });

    testWidgets('未连接（NoHost）→ 远程连接 · 未连接 · 请连接主机', (tester) async {
      final c = makeContainer(connection: const NoHost(), profile: AccountProfile.signedOut);
      await pump(tester, c);

      expect(find.text('远程连接 · 未连接 · 请连接主机'), findsOneWidget);
      expect(find.textContaining('已连接 ·'), findsNothing);
      expect(find.text('登录 Deepseek 账号'), findsOneWidget, reason: '未登录账号卡同时成立');
    });

    test('文案常量与预览站逐字一致', () {
      expect(SettingsConnectionStatusRow.disconnectedText, '远程连接 · 未连接 · 请连接主机');
      expect(SettingsConnectionStatusRow.connectedText('FNos DSH'), '远程连接 · 已连接 · FNos DSH');
    });
  });

  // ── 只有 Connected 才算已连接 ───────────────────────────────────────────

  group('读 connectionStateProvider（只读，四个分支）', () {
    testWidgets('Connecting → 未连接文案', (tester) async {
      final c = makeContainer(connection: Connecting(fnosHost));
      await pump(tester, c);
      expect(connText(tester), SettingsConnectionStatusRow.disconnectedText);
    });

    testWidgets('ConnectionFailed → 未连接文案', (tester) async {
      final c = makeContainer(
        connection: ConnectionFailed(fnosHost, StateError('boom'), StackTrace.current),
      );
      await pump(tester, c);
      expect(connText(tester), SettingsConnectionStatusRow.disconnectedText);
    });

    testWidgets('NoHost → 未连接文案', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);
      expect(connText(tester), SettingsConnectionStatusRow.disconnectedText);
    });

    testWidgets('Connected → 已连接文案（四分支里唯一一个）', (tester) async {
      final client = await _fakeClient();
      addTearDown(client.close);
      final c = makeContainer(
        connection: Connected(fnosHost, client),
      );
      await pump(tester, c);
      expect(connText(tester), SettingsConnectionStatusRow.connectedText('FNos DSH'));
    });

    testWidgets('未登录也能显示已连接（连接状态与登录态互相独立）', (tester) async {
      final client = await _fakeClient();
      addTearDown(client.close);
      final c = makeContainer(
        connection: Connected(fnosHost, client),
        profile: AccountProfile.signedOut,
      );
      await pump(tester, c);
      expect(connText(tester), '远程连接 · 已连接 · FNos DSH');
      expect(find.text('登录 Deepseek 账号'), findsOneWidget);
    });
  });

  // ── 尺寸 / 位置（预览站 CSS） ──────────────────────────────────────────

  group('尺寸 / 位置（预览站 CSS）', () {
    testWidgets('半行最小高 34、圆点 6、文字 12 灰 + 字距 .2', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);

      expect(tester.getSize(find.byType(SettingsConnectionStatusRow)).height, 34);
      expect(SettingsHomeMetrics.connRowHeight, 34, reason: '.conn{min-height:34px}');
      expect(SettingsHomeMetrics.connDotSize, 6, reason: '.conn-dot{6×6}');
      expect(SettingsHomeMetrics.connDotLeft, 32, reason: '.conn-dot{left:32px}');

      final style = tester.widget<Text>(find.byKey(kSettingsConnTextKey)).style!;
      expect(style.fontSize, 12, reason: '.conn-text{font-size:12px}');
      expect(style.color, SettingsHomeMetrics.lightTextSecondary, reason: 'color:var(--sub)');
      expect(style.letterSpacing, moreOrLessEquals(0.2, epsilon: 0.001));
      expect(style.fontWeight, FontWeight.w400, reason: '§3：只用 400/600');
    });

    testWidgets('文字水平居中（.conn{justify-content:center}）', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);

      final rowRect = tester.getRect(find.byType(SettingsConnectionStatusRow));
      final textRect = tester.getRect(find.byKey(kSettingsConnTextKey));
      expect(
        textRect.center.dx,
        moreOrLessEquals(rowRect.center.dx, epsilon: 0.5),
        reason: '.conn{justify-content:center}',
      );
    });

    testWidgets('与账号行同属一张卡，紧贴账号卡下沿', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);

      final card = find.byType(SettingsGroupCard).first;
      expect(
        find.ancestor(
          of: find.byType(SettingsConnectionStatusRow),
          matching: find.byType(SettingsGroupCard),
        ),
        findsWidgets,
        reason: '预览站 `.conn` 与账号行在同一个 `.group` 里',
      );
      expect(
        tester.getBottomLeft(find.byType(SettingsConnectionStatusRow)).dy,
        moreOrLessEquals(tester.getBottomLeft(card).dy - 1, epsilon: 0.5),
        reason: '半行贴在卡片内容区下沿（1px 描边在外侧）',
      );
    });

    testWidgets('分隔线内缩 = 卡片内边距 18（不是图标列的 46）', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);

      final card = find.byType(SettingsGroupCard).first;
      final divider = find.descendant(of: card, matching: find.byType(SettingsHomeDivider)).first;
      final padding = tester.widget<Padding>(
        find.descendant(of: divider, matching: find.byType(Padding)).first,
      );
      expect(
        padding.padding,
        const EdgeInsets.only(left: 18, right: 18),
        reason: '.conn::before{left:16px;right:16px}；F4 卡片内边距 16 → 18 后同比',
      );
    });

    testWidgets('圆点垂直居中于半行（.conn-dot{top:50%}）', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);

      final rowRect = tester.getRect(find.byType(SettingsConnectionStatusRow));
      final dots = find
          .descendant(of: find.byType(SettingsConnectionStatusRow), matching: find.byType(Container))
          .evaluate()
          .where((e) => (e.widget as Container).constraints?.maxWidth == 6);
      expect(dots, isNotEmpty, reason: '圆点存在');
      final dotRect = tester.getRect(find.byWidget(dots.first.widget));
      expect(
        dotRect.center.dy,
        moreOrLessEquals(rowRect.center.dy, epsilon: 0.5),
        reason: '.conn-dot{top:50%;transform:translateY(-50%)}',
      );
      expect(dotRect.left - rowRect.left, moreOrLessEquals(32, epsilon: 0.5), reason: 'left:32px');
    });
  });

  // ── V1：字标下方不再有文字 ──────────────────────────────────────────────

  group('字标下方不再有文字（V1）', () {
    testWidgets('字标与账号卡之间没有 Text', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);

      final markRect = tester.getRect(find.byType(HarnessWordmark));
      final cardRect = tester.getRect(find.byType(SettingsGroupCard).first);
      expect(cardRect.top, greaterThan(markRect.bottom), reason: '字标在账号卡上方');

      for (final element in find.byType(Text).evaluate()) {
        final box = element.renderObject as RenderBox?;
        if (box == null || !box.hasSize) continue;
        final top = box.localToGlobal(Offset.zero).dy;
        final bottom = top + box.size.height;
        final insideGap = top >= markRect.bottom - 0.5 && bottom <= cardRect.top + 0.5;
        expect(
          insideGap,
          isFalse,
          reason: '字标下方不该再有文字：「${(element.widget as Text).data}」',
        );
      }
    });

    testWidgets('字标高 26、宽 202.67（.brand-logo{height:26px;width:auto}）', (tester) async {
      final c = makeContainer(connection: const NoHost());
      await pump(tester, c);

      // 页面把字标包在 SizedBox(宽=wordmarkWidth, 高=wordmarkHeight) + FittedBox
      // 里，FittedBox 等比缩到高度刚好 26 —— 原字标 widget 自己报的还是
      // 原件尺寸（187×24），所以量外层 SizedBox。
      expect(SettingsHomeMetrics.wordmarkHeight, 26, reason: '.brand-logo{height:26px}');
      expect(
        SettingsHomeMetrics.wordmarkWidth,
        moreOrLessEquals(26 * kHarnessWordmarkAspectRatio, epsilon: 0.01),
      );
      final box = find
          .ancestor(of: find.byType(HarnessWordmark), matching: find.byType(SizedBox))
          .evaluate()
          .map((e) => e.widget as SizedBox)
          .firstWhere((w) => w.height == SettingsHomeMetrics.wordmarkHeight);
      expect(box.height, 26);
      expect(box.width, moreOrLessEquals(SettingsHomeMetrics.wordmarkWidth, epsilon: 0.01));
      // 等比：宽 / 高仍是原件的 187:24。
      expect(
        box.width! / box.height!,
        moreOrLessEquals(kHarnessWordmarkAspectRatio, epsilon: 0.01),
      );
    });
  });
}
