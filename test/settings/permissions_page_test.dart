/// 「系统权限」页（0.2.0 真实实现）：四行三态显示 + 点击行为。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:deepseek_harness_r/settings/permissions/permission_state.dart';
import 'package:deepseek_harness_r/settings/permissions/permissions_page.dart';
import 'package:deepseek_harness_r/settings/widgets/settings_ui.dart';
import 'package:deepseek_harness_r/theme/dsw_theme.dart';

import 'support/test_kit.dart';

/// 假 bridge：所有状态可控。
class FakePermissionBridge extends PermissionBridge {
  FakePermissionBridge({
    this.notification = PermissionTriState.granted,
    this.storage = PermissionTriState.denied,
    this.batteryIgnored = false,
    this.keepAliveRunning = false,
  });

  PermissionTriState notification;
  PermissionTriState storage;
  bool batteryIgnored;
  bool keepAliveRunning;

  @override
  Future<PermissionTriState> check(String permission) async =>
      permission == kPermNotification ? notification : storage;

  @override
  Future<PermissionTriState> request(String permission) async {
    final next = permission == kPermNotification
        ? PermissionTriState.granted
        : PermissionTriState.neverAsk;
    if (permission == kPermNotification) notification = next;
    if (permission == kPermStorage) storage = next;
    return next;
  }

  @override
  Future<bool> isBatteryIgnored() async => batteryIgnored;

  @override
  Future<bool> isKeepAliveRunning() async => keepAliveRunning;

  @override
  Future<bool> startKeepAlive() async {
    keepAliveRunning = true;
    return true;
  }

  @override
  Future<bool> stopKeepAlive() async {
    keepAliveRunning = false;
    return false;
  }

  @override
  Future<void> openBatterySettings() async {}

  @override
  Future<void> openAppSettings() async {}
}

Widget pumpPage(FakePermissionBridge bridge) => ProviderScope(
      overrides: [permissionBridgeProvider.overrideWithValue(bridge)],
      child: MaterialApp(
        theme: buildDswTheme(Brightness.light),
        home: const PermissionsPage(),
      ),
    );

void main() {
  testWidgets('页头 + 四行 + 三态圆点（绿/橙）', (tester) async {
    usePhoneScreen(tester);
    final bridge = FakePermissionBridge(
      notification: PermissionTriState.granted,
      storage: PermissionTriState.denied,
      batteryIgnored: false,
      keepAliveRunning: false,
    );
    await tester.pumpWidget(pumpPage(bridge));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScaffold), findsOneWidget);
    expect(find.text(kPermissionsPageTitle), findsWidgets);
    expect(find.text(kPermRowNotification), findsOneWidget);
    expect(find.text(kPermRowStorage), findsOneWidget);
    expect(find.text(kPermRowKeepAlive), findsOneWidget);
    expect(find.text(kPermRowBattery), findsOneWidget);
    expect(find.text(kPermGranted), findsWidgets);
    expect(find.text(kPermDenied), findsWidgets);
    expect(find.byTooltip('返回'), findsOneWidget);
  });

  testWidgets('红点：权限被永久限制时显示「已限制」', (tester) async {
    usePhoneScreen(tester);
    final bridge = FakePermissionBridge(storage: PermissionTriState.neverAsk);
    await tester.pumpWidget(pumpPage(bridge));
    await tester.pumpAndSettle();

    expect(find.text(kPermNeverAsk), findsOneWidget);
  });

  test('parseTriState 四种输入', () {
    expect(parseTriState('granted'), PermissionTriState.granted);
    expect(parseTriState('denied'), PermissionTriState.denied);
    expect(parseTriState('never_ask'), PermissionTriState.neverAsk);
    expect(parseTriState('else'), PermissionTriState.unknown);
  });

  testWidgets('点系统通知行 → 请求权限 → 状态变已允许', (tester) async {
    usePhoneScreen(tester);
    final bridge = FakePermissionBridge(notification: PermissionTriState.denied);
    await tester.pumpWidget(pumpPage(bridge));
    await tester.pumpAndSettle();

    expect(bridge.notification, PermissionTriState.denied);
    await tester.tap(find.text(kPermRowNotification));
    await tester.pumpAndSettle();
    expect(bridge.notification, PermissionTriState.granted);
  });

  testWidgets('点后台保持连接行 → 启动前台服务', (tester) async {
    usePhoneScreen(tester);
    final bridge = FakePermissionBridge(keepAliveRunning: false);
    await tester.pumpWidget(pumpPage(bridge));
    await tester.pumpAndSettle();

    await tester.tap(find.text(kPermRowKeepAlive));
    await tester.pumpAndSettle();
    expect(bridge.keepAliveRunning, isTrue);
  });
}
