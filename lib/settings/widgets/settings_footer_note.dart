/// 设置页 / 关于页底部居中小字（0.2.0 抽出公共组件）。
///
/// 规格：次要色、字距 0.3、居中。字号 / 行高 / 上间距由参数控制：
/// - 关于页传 12 / 1.85 / 36（保持原 `_AboutFoot` 逐像素不变）；
/// - 设置一级页用默认 13 / 1.8 / 28（用户 0.2.0 确认）。
/// 内容由调用方给两行：关于页是 `Built with Flutter` + 非官方声明；
/// 设置一级页是应用名 + 版本号（运行时读，不写死）。
library;

import 'package:material_ui/material_ui.dart';

import 'settings_home.dart' show SettingsHomeColors;

/// 两行底部小字。
class SettingsFooterNote extends StatelessWidget {
  const SettingsFooterNote({
    super.key,
    required this.line1,
    required this.line2,
    this.topGap = 28,
    this.lineHeight = 1.8,
    this.fontSize = 13,
    this.line2Widget,
  });

  final String line1;
  final String line2;

  /// 可选：用自定义 widget 替代 line2（设置页的版本号异步读取时用）。
  final Widget? line2Widget;

  /// 顶部留白（关于页传 36，设置一级页用默认 28）。
  final double topGap;

  /// 行高（关于页传 1.85，设置一级页用默认 1.8）。
  final double lineHeight;

  /// 字号（关于页传 12，设置一级页用默认 13）。
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final TextStyle style = TextStyle(
      fontSize: fontSize,
      height: lineHeight,
      color: SettingsHomeColors.of(context).textSecondary,
      letterSpacing: 0.3,
    );
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: Column(
        children: [
          Text(line1, textAlign: TextAlign.center, style: style),
          if (line2Widget case final Widget widget)
            DefaultTextStyle(style: style, textAlign: TextAlign.center, child: widget)
          else
            Text(line2, textAlign: TextAlign.center, style: style),
        ],
      ),
    );
  }
}
