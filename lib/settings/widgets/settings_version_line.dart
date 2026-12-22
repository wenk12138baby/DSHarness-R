/// 设置一级页底部版本号（0.2.0）。
///
/// 独立 StatefulWidget：自身发 PackageInfo 请求，异步回来只 setState 自己的
/// 一行 Text，不触发 SettingsPage 或滚动骨架重建（settings_motion_test 对
/// 大标题卸载有回归断言）。
library;

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../about/about_page.dart' show appVersionDisplay;

/// 底部第二行：`版本 x.y.z`（异步未就绪时显示 `--`）。
class SettingsVersionLine extends StatefulWidget {
  const SettingsVersionLine({super.key});

  @override
  State<SettingsVersionLine> createState() => _SettingsVersionLineState();
}

class _SettingsVersionLineState extends State<SettingsVersionLine> {
  String _display = '--';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final String value = appVersionDisplay(info.version);
      if (mounted) setState(() => _display = value);
    } on Object {
      // 测试环境 / 平台不支持：保持 '--'，不影响页面。
    }
  }

  @override
  Widget build(BuildContext context) => Text('版本 $_display', textAlign: TextAlign.center);
}
