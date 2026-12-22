/// 官方面板桥的 provider 层：把 `lib/chat/` 的 controller 接给
/// `official_settings_bridge.dart` 的 [OfficialSettingsBridge]。
///
/// ## 为什么要单独一个文件
///
/// `official_settings_bridge.dart` 是**纯 DOM 操作 + 状态模型**（可以在没有
/// Riverpod 容器的地方单测），而 `chat_page.dart` 也要用桥里的
/// [OfficialSettingsHeader] / 场景状态 —— 若让 `official_settings_bridge.dart`
/// 直接 import `chat_page.dart`，两边就形成 import 环。所以：
///
/// ```
/// official_settings_bridge.dart   （模型 / JS / Widget，不依赖 chat）
///        ↑                      ↑
/// official_settings_providers.dart  （Provider，依赖 chat 的 controller）
///        ↑
/// chat_page.dart / app_shell.dart / settings_page.dart
/// ```
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/chat_page.dart' show chatControllerProvider, webViewReadyProvider;
import 'official_settings_bridge.dart';

/// 官方面板桥；未连接（没有 controller）时为 `null`。
///
/// 换主机 / 重连时 `chatControllerProvider` 重建 → 本 provider 跟着重建 →
/// 旧的桥（含 `panelMounted` 标记）一起作废。
final officialSettingsBridgeProvider = Provider<OfficialSettingsBridge?>((ref) {
  final controller = ref.watch(chatControllerProvider);
  if (controller == null) return null;
  final hub = ref.watch(settingsChannelHubProvider);
  return OfficialSettingsBridge(controller: controller, hub: hub);
});

/// 是否**现在就能**打开官方设置页：controller 有了、页面也 `onPageFinished` 了。
///
/// 一级页 / 第三方插件页的按钮据此禁用（规格 A 的「就绪判定」）。
final officialSettingsAvailableProvider = Provider<bool>((ref) {
  final bridge = ref.watch(officialSettingsBridgeProvider);
  if (bridge == null) return false;
  return ref.watch(webViewReadyProvider);
});

/// 「等官方设置页就绪」的最长时间（F5：最多等 3s）。
///
/// 真机上用户经常在 `onPageFinished` 之前就点了一级页的「通用设置」：
/// 旧逻辑直接判「未就绪」并弹提示，体验上是「点了打不开」。现在改成
/// **等它就绪再执行**，最多 [kOfficialSettingsReadyTimeout]。
const Duration kOfficialSettingsReadyTimeout = Duration(seconds: 3);

/// 等官方设置页就绪（最多 [timeout]），返回最终是否就绪。
///
/// 实现要点（F5）：
/// - **事件驱动**而不是忙轮询：`container.listen` 监听
///   [officialSettingsAvailableProvider]，`webViewReadyProvider` 一置 true 立刻返回；
/// - 有超时兜底：到点仍未就绪返回 `false`，调用方据此弹「聊天页尚未就绪」；
/// - 订阅与定时器**一定**在结束时释放（`whenComplete`），不会把
///   `ProviderSubscription` 泄漏到下一次点击。
///
/// 用 [ProviderContainer] 而不是 `WidgetRef`：`WidgetRef.listen` 只允许在 build
/// 里调，而这里是从 `onTap` 进来的。
Future<bool> waitForOfficialSettingsReady(
  ProviderContainer container, {
  Duration timeout = kOfficialSettingsReadyTimeout,
}) {
  if (container.read(officialSettingsAvailableProvider)) return Future<bool>.value(true);

  final completer = Completer<bool>();
  ProviderSubscription<bool>? subscription;
  Timer? timer;

  void finish(bool ready) {
    if (completer.isCompleted) return;
    completer.complete(ready);
  }

  subscription = container.listen<bool>(officialSettingsAvailableProvider, (
    bool? previous,
    bool next,
  ) {
    if (next) finish(true);
  });
  // 订阅建立前后可能已经就绪（listen 默认不 fireImmediately），补一次读。
  if (container.read(officialSettingsAvailableProvider)) finish(true);
  timer = Timer(timeout, () => finish(false));

  return completer.future.whenComplete(() {
    timer?.cancel();
    subscription?.close();
  });
}
