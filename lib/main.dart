/// DSH R 应用根：主题模式 + ProviderScope + 连接接线。
///
/// 本文件只做「组装」，不放业务：
/// - 主题模式（跟随系统 / 浅 / 深）由 `themeModeProvider` 持久化
/// - api 层的 `dshClientProvider` 在这里用 `dshClientOverride` 接到真实连接
/// - 冷启动恢复上次主机
/// - 具体 shell / 侧边栏 / 聊天页 / 设置页由 `lib/shell/`、`lib/sidebar/`、`lib/chat/`、`lib/settings/` 提供
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings/widgets/page_transitions.dart';
import 'shell/app_connection.dart';
import 'shell/diag.dart'
    show installFlutterErrorLogging, onZoneError, rotateLogs;
import 'shell/app_shell.dart';
import 'theme/dsw_theme.dart';

/// 主题模式持久化 key。
const kThemeModePrefsKey = 'dshr.themeMode';

/// 主题模式：跟随系统（默认）/ 浅色 / 深色（用户 2026-11-27 确认）。
final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    Future.microtask(_restore);
    return ThemeMode.system;
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(kThemeModePrefsKey);
    if (raw == null) return;
    state = ThemeMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kThemeModePrefsKey, mode.name);
  }

  /// 供设置页三态切换使用。
  static const cycle = [ThemeMode.system, ThemeMode.light, ThemeMode.dark];
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 日志轮转（旁路，失败静默）：只留最近 3 份，避免长期占用存储。
  unawaited(rotateLogs());
  // 把框架异常与 Zone 异步异常都接进可下载日志（真机「主机设置打不开」取证）。
  installFlutterErrorLogging();
  runZonedGuarded(
    () => runApp(
      ProviderScope(
        overrides: [dshClientOverride],
        child: const DshRApp(),
      ),
    ),
    onZoneError,
  );
}

/// 根 Widget：主题 + 冷启动恢复主机 + 壳。
class DshRApp extends ConsumerStatefulWidget {
  const DshRApp({super.key});

  @override
  ConsumerState<DshRApp> createState() => _DshRAppState();
}

class _DshRAppState extends ConsumerState<DshRApp> {
  @override
  void initState() {
    super.initState();
    bootstrapActiveHost(ref);
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'DS Harness R',
      debugShowCheckedModeBanner: false,
      // M4：二级页 iOS 式右滑转场 —— 新页从右侧滑入、下层左移 1/4 并轻微
      // 变暗、支持左缘手势返回。builder 见 `lib/settings/widgets/page_transitions.dart`，
      // 时长 / 缓动照抄 dsh-Go 的 `AppMotion`（push = 300ms、glide）。
      // 只改转场，不动各行的 onTap。
      theme: buildDswTheme(Brightness.light).copyWith(
        pageTransitionsTheme: kDswPageTransitionsTheme,
      ),
      darkTheme: buildDswTheme(Brightness.dark).copyWith(
        pageTransitionsTheme: kDswPageTransitionsTheme,
      ),
      themeMode: mode,
      // P2（真机反馈「进聊天页中间闪一次黑屏」）：`Navigator` 的每个路由下面
      // 都垫一层当前主题的底面（= `scaffoldBackgroundColor` = `bgPrimary`）。
      // 页面切换 / WebView 平台视图首帧之前露出来的就是这一层，不是系统默认黑。
      // 这是 `lib/main.dart` 的唯一改动（一行 builder）。
      builder: (BuildContext context, Widget? child) => ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: child ?? const SizedBox.shrink(),
      ),
      // 横屏不锁死（用户确认），但首版按竖屏手机设计。
      home: const AppShell(),
    );
  }
}
