/// 设置页的 10 个官方图标（24×24 描边 SVG → Dart `Path`）。
///
/// 数据来源：`assets/settings-icons/*.svg`（用户定版图同一份原件，与预览站
/// `icons/` 同名同内容，sha256 逐一核对过）。**不引入 `flutter_svg`**：
/// 这里把 SVG 的 `path` / `circle` / `ellipse` / `rect` / `line` / `polyline`
/// 全部规范化成 `Path` 的 `moveTo` / `lineTo` / `cubicTo` / `addOval` /
/// `addRRect`，圆弧按 SVG 端点参数化转三次贝塞尔（每段 ≤ 90°），
/// `<g transform="scale">` 直接乘进坐标 —— 与 `lib/theme/dsw_icons.dart` 的
/// `DswIconData` 同一套思路。
///
/// 因此**不需要**在 `pubspec.yaml` 的 assets 段声明 `assets/settings-icons/`：
/// SVG 只在开发期被生成脚本读过一次，运行期不再读文件。
///
/// 画布：全部按 SVG 原始 `viewBox` —— `plugin-builtin` / `plugin-third-party`
/// 是 24×28.8，因为原件里 `transform="scale(1,1.2)"` 把纵向拉伸了 1.2 倍
/// （用户说「图标已经拉伸过了」，这里照原件保留，不再二次处理）。
/// 描边宽度取原件的 `stroke-width=1.5`（画布单位，随尺寸等比缩放）。
library;

import 'package:material_ui/material_ui.dart';

/// 一个设置图标的矢量数据（几何已按 `viewBox` 归一）。
@immutable
class SettingsIconData {
  const SettingsIconData({
    required this.name,
    required this.viewBox,
    required this.strokedPath,
    this.filledPath,
    this.strokeWidth = 1.5,
  });

  /// 语义名，与 [SettingsIcons] 的字段名一致。
  final String name;

  /// 原始 SVG `viewBox` 的宽高（多数是 24×24）。
  final Size viewBox;

  /// 描边路径（对应 SVG 的 `stroke="currentColor"`）。
  final Path Function() strokedPath;

  /// 填充路径（对应 SVG 里 `fill="currentColor"` 的小圆点：关于的叹号点、
  /// 远程主机的指示灯）。
  final Path Function()? filledPath;

  /// 原件 `stroke-width`（画布单位）。
  final double strokeWidth;
}

/// 按图标数据的 `viewBox` 绘制。
///
/// 与 `DswIcon` 的差别：设置图标是 **24 画布 + 1.5 线宽**，且有两个非等比
/// 画布（24×28.8），所以这里按 [SettingsIconData.viewBox] 的宽高分别算绘制
/// 尺寸，而不是强制正方形。
class SettingsIcon extends StatelessWidget {
  const SettingsIcon(this.data, {super.key, this.size = 20, this.color});

  /// 图标数据，取自 [SettingsIcons]。
  final SettingsIconData data;

  /// 宽边尺寸（高边按 `viewBox` 比例算）。
  final double size;

  /// 线色；为空时取 [IconTheme] 的 color，再退回主题的 onSurface。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final Color resolved =
        color ?? IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
    final double height = size * data.viewBox.height / data.viewBox.width;
    return SizedBox(
      width: size,
      height: height,
      child: CustomPaint(painter: SettingsIconPainter(data: data, color: resolved)),
    );
  }
}

/// [SettingsIcon] 的画笔。
class SettingsIconPainter extends CustomPainter {
  const SettingsIconPainter({required this.data, required this.color});

  final SettingsIconData data;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = size.width / data.viewBox.width;
    canvas.save();
    canvas.scale(scale);
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = data.strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final Path stroked = data.strokedPath();
    if (stroked.getBounds().isEmpty == false) canvas.drawPath(stroked, stroke);
    final Path Function()? fill = data.filledPath;
    if (fill != null) {
      final Path filled = fill();
      if (filled.getBounds().isEmpty == false) {
        canvas.drawPath(filled, Paint()..color = color..isAntiAlias = true);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SettingsIconPainter old) => old.data != data || old.color != color;
}


Path _pathAccount() {
  final p = Path();
  p.addOval(Rect.fromLTRB(8, 3, 16, 11));
  p.moveTo(4, 20);
  p.cubicTo(4, 15.5817, 7.5817, 12, 12, 12);
  p.cubicTo(16.4183, 12, 20, 15.5817, 20, 20);
  return p;
}

Path _pathRemoteHost() {
  final p = Path();
  p.addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(2, 3.5, 15, 13), Radius.circular(1.5)));
  p.moveTo(8.5, 13);
  p.lineTo(8.5, 15.5);
  p.moveTo(6, 15.5);
  p.lineTo(11, 15.5);
  p.addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(15, 10.5, 22, 21), Radius.circular(1.5)));
  return p;
}

Path _fillRemoteHost() {
  final p = Path();
  p.addOval(Rect.fromLTRB(18, 18.2, 19, 19.2));
  return p;
}

Path _pathSystemPermission() {
  final p = Path();
  p.moveTo(20, 13);
  p.cubicTo(20, 18, 16.5, 20.5, 12.34, 21.95);
  p.cubicTo(12.1222, 22.0238, 11.8855, 22.0203, 11.67, 21.94);
  p.cubicTo(7.5, 20.5, 4, 18, 4, 13);
  p.lineTo(4, 6);
  p.cubicTo(4, 5.4477, 4.4477, 5, 5, 5);
  p.cubicTo(7, 5, 9.5, 3.8, 11.24, 2.28);
  p.cubicTo(11.6777, 1.9061, 12.3223, 1.9061, 12.76, 2.28);
  p.cubicTo(14.51, 3.81, 17, 5, 19, 5);
  p.cubicTo(19.5523, 5, 20, 5.4477, 20, 6);
  p.close();
  p.moveTo(9, 12);
  p.lineTo(11, 14);
  p.lineTo(15, 10);
  return p;
}

Path _pathGeneralSettings() {
  final p = Path();
  p.moveTo(19.5, 12);
  p.lineTo(19.455, 12.326);
  p.lineTo(19.325, 12.641);
  p.lineTo(19.116, 12.937);
  p.lineTo(18.844, 13.207);
  p.lineTo(18.526, 13.447);
  p.lineTo(18.182, 13.656);
  p.lineTo(17.832, 13.839);
  p.lineTo(17.497, 14.001);
  p.lineTo(17.194, 14.152);
  p.lineTo(16.937, 14.302);
  p.lineTo(16.734, 14.465);
  p.lineTo(16.59, 14.65);
  p.lineTo(16.502, 14.868);
  p.lineTo(16.462, 15.124);
  p.lineTo(16.46, 15.423);
  p.lineTo(16.481, 15.76);
  p.lineTo(16.509, 16.131);
  p.lineTo(16.525, 16.525);
  p.lineTo(16.516, 16.928);
  p.lineTo(16.467, 17.324);
  p.lineTo(16.37, 17.695);
  p.lineTo(16.217, 18.023);
  p.lineTo(16.01, 18.294);
  p.lineTo(15.75, 18.495);
  p.lineTo(15.446, 18.619);
  p.lineTo(15.107, 18.664);
  p.lineTo(14.747, 18.631);
  p.lineTo(14.377, 18.531);
  p.lineTo(14.01, 18.375);
  p.lineTo(13.656, 18.182);
  p.lineTo(13.324, 17.97);
  p.lineTo(13.016, 17.761);
  p.lineTo(12.734, 17.574);
  p.lineTo(12.475, 17.427);
  p.lineTo(12.233, 17.332);
  p.lineTo(12, 17.3);
  p.lineTo(11.767, 17.332);
  p.lineTo(11.525, 17.427);
  p.lineTo(11.266, 17.574);
  p.lineTo(10.984, 17.761);
  p.lineTo(10.676, 17.97);
  p.lineTo(10.344, 18.182);
  p.lineTo(9.99, 18.375);
  p.lineTo(9.623, 18.531);
  p.lineTo(9.253, 18.631);
  p.lineTo(8.893, 18.664);
  p.lineTo(8.554, 18.619);
  p.lineTo(8.25, 18.495);
  p.lineTo(7.99, 18.294);
  p.lineTo(7.783, 18.023);
  p.lineTo(7.63, 17.695);
  p.lineTo(7.533, 17.324);
  p.lineTo(7.484, 16.928);
  p.lineTo(7.475, 16.525);
  p.lineTo(7.491, 16.131);
  p.lineTo(7.519, 15.76);
  p.lineTo(7.54, 15.423);
  p.lineTo(7.538, 15.124);
  p.lineTo(7.498, 14.868);
  p.lineTo(7.41, 14.65);
  p.lineTo(7.266, 14.465);
  p.lineTo(7.063, 14.302);
  p.lineTo(6.806, 14.152);
  p.lineTo(6.503, 14.001);
  p.lineTo(6.168, 13.839);
  p.lineTo(5.818, 13.656);
  p.lineTo(5.474, 13.447);
  p.lineTo(5.156, 13.207);
  p.lineTo(4.884, 12.937);
  p.lineTo(4.675, 12.641);
  p.lineTo(4.545, 12.326);
  p.lineTo(4.5, 12);
  p.lineTo(4.545, 11.674);
  p.lineTo(4.675, 11.359);
  p.lineTo(4.884, 11.063);
  p.lineTo(5.156, 10.793);
  p.lineTo(5.474, 10.553);
  p.lineTo(5.818, 10.344);
  p.lineTo(6.168, 10.161);
  p.lineTo(6.503, 9.999);
  p.lineTo(6.806, 9.848);
  p.lineTo(7.063, 9.698);
  p.lineTo(7.266, 9.535);
  p.lineTo(7.41, 9.35);
  p.lineTo(7.498, 9.132);
  p.lineTo(7.538, 8.876);
  p.lineTo(7.54, 8.577);
  p.lineTo(7.519, 8.24);
  p.lineTo(7.491, 7.869);
  p.lineTo(7.475, 7.475);
  p.lineTo(7.484, 7.072);
  p.lineTo(7.533, 6.676);
  p.lineTo(7.63, 6.305);
  p.lineTo(7.783, 5.977);
  p.lineTo(7.99, 5.706);
  p.lineTo(8.25, 5.505);
  p.lineTo(8.554, 5.381);
  p.lineTo(8.893, 5.336);
  p.lineTo(9.253, 5.369);
  p.lineTo(9.623, 5.469);
  p.lineTo(9.99, 5.625);
  p.lineTo(10.344, 5.818);
  p.lineTo(10.676, 6.03);
  p.lineTo(10.984, 6.239);
  p.lineTo(11.266, 6.426);
  p.lineTo(11.525, 6.573);
  p.lineTo(11.767, 6.668);
  p.lineTo(12, 6.7);
  p.lineTo(12.233, 6.668);
  p.lineTo(12.475, 6.573);
  p.lineTo(12.734, 6.426);
  p.lineTo(13.016, 6.239);
  p.lineTo(13.324, 6.03);
  p.lineTo(13.656, 5.818);
  p.lineTo(14.01, 5.625);
  p.lineTo(14.377, 5.469);
  p.lineTo(14.747, 5.369);
  p.lineTo(15.107, 5.336);
  p.lineTo(15.446, 5.381);
  p.lineTo(15.75, 5.505);
  p.lineTo(16.01, 5.706);
  p.lineTo(16.217, 5.977);
  p.lineTo(16.37, 6.305);
  p.lineTo(16.467, 6.676);
  p.lineTo(16.516, 7.072);
  p.lineTo(16.525, 7.475);
  p.lineTo(16.509, 7.869);
  p.lineTo(16.481, 8.24);
  p.lineTo(16.46, 8.577);
  p.lineTo(16.462, 8.876);
  p.lineTo(16.502, 9.132);
  p.lineTo(16.59, 9.35);
  p.lineTo(16.734, 9.535);
  p.lineTo(16.937, 9.698);
  p.lineTo(17.194, 9.848);
  p.lineTo(17.497, 9.999);
  p.lineTo(17.832, 10.161);
  p.lineTo(18.182, 10.344);
  p.lineTo(18.526, 10.553);
  p.lineTo(18.844, 10.793);
  p.lineTo(19.116, 11.063);
  p.lineTo(19.325, 11.359);
  p.lineTo(19.455, 11.674);
  p.close();
  p.addOval(Rect.fromLTRB(9.4, 9.4, 14.6, 14.6));
  return p;
}

Path _pathModel() {
  final p = Path();
  p.addOval(Rect.fromLTRB(4, 2, 20, 8));
  p.moveTo(4, 5);
  p.lineTo(4, 19);
  p.cubicTo(4, 20.66, 7.58, 22, 12, 22);
  p.cubicTo(12.85, 22, 13.65, 21.93, 14.4, 21.8);
  p.moveTo(20, 5);
  p.lineTo(20, 15);
  p.moveTo(4, 12);
  p.cubicTo(4, 13.66, 7.58, 15, 12, 15);
  p.cubicTo(13.5, 15, 14.9, 14.83, 16.05, 14.53);
  p.moveTo(20.05, 18.7);
  p.lineTo(20.029, 18.815);
  p.lineTo(19.967, 18.925);
  p.lineTo(19.868, 19.025);
  p.lineTo(19.739, 19.112);
  p.lineTo(19.589, 19.185);
  p.lineTo(19.428, 19.244);
  p.lineTo(19.267, 19.289);
  p.lineTo(19.115, 19.324);
  p.lineTo(18.981, 19.355);
  p.lineTo(18.872, 19.386);
  p.lineTo(18.791, 19.424);
  p.lineTo(18.742, 19.475);
  p.lineTo(18.723, 19.543);
  p.lineTo(18.73, 19.631);
  p.lineTo(18.757, 19.742);
  p.lineTo(18.798, 19.873);
  p.lineTo(18.843, 20.023);
  p.lineTo(18.885, 20.185);
  p.lineTo(18.915, 20.353);
  p.lineTo(18.927, 20.519);
  p.lineTo(18.915, 20.675);
  p.lineTo(18.878, 20.81);
  p.lineTo(18.814, 20.919);
  p.lineTo(18.725, 20.995);
  p.lineTo(18.615, 21.034);
  p.lineTo(18.489, 21.035);
  p.lineTo(18.352, 20.999);
  p.lineTo(18.212, 20.932);
  p.lineTo(18.074, 20.839);
  p.lineTo(17.944, 20.728);
  p.lineTo(17.824, 20.611);
  p.lineTo(17.717, 20.497);
  p.lineTo(17.623, 20.396);
  p.lineTo(17.542, 20.318);
  p.lineTo(17.468, 20.267);
  p.lineTo(17.4, 20.25);
  p.lineTo(17.332, 20.267);
  p.lineTo(17.258, 20.318);
  p.lineTo(17.177, 20.396);
  p.lineTo(17.083, 20.497);
  p.lineTo(16.976, 20.611);
  p.lineTo(16.856, 20.728);
  p.lineTo(16.726, 20.839);
  p.lineTo(16.588, 20.932);
  p.lineTo(16.448, 20.999);
  p.lineTo(16.311, 21.035);
  p.lineTo(16.185, 21.034);
  p.lineTo(16.075, 20.995);
  p.lineTo(15.986, 20.919);
  p.lineTo(15.922, 20.81);
  p.lineTo(15.885, 20.675);
  p.lineTo(15.873, 20.519);
  p.lineTo(15.885, 20.353);
  p.lineTo(15.915, 20.185);
  p.lineTo(15.957, 20.023);
  p.lineTo(16.002, 19.873);
  p.lineTo(16.043, 19.742);
  p.lineTo(16.07, 19.631);
  p.lineTo(16.077, 19.543);
  p.lineTo(16.058, 19.475);
  p.lineTo(16.009, 19.424);
  p.lineTo(15.928, 19.386);
  p.lineTo(15.819, 19.355);
  p.lineTo(15.685, 19.324);
  p.lineTo(15.533, 19.289);
  p.lineTo(15.372, 19.244);
  p.lineTo(15.211, 19.185);
  p.lineTo(15.061, 19.112);
  p.lineTo(14.932, 19.025);
  p.lineTo(14.833, 18.925);
  p.lineTo(14.771, 18.815);
  p.lineTo(14.75, 18.7);
  p.lineTo(14.771, 18.585);
  p.lineTo(14.833, 18.475);
  p.lineTo(14.932, 18.375);
  p.lineTo(15.061, 18.288);
  p.lineTo(15.211, 18.215);
  p.lineTo(15.372, 18.156);
  p.lineTo(15.533, 18.111);
  p.lineTo(15.685, 18.076);
  p.lineTo(15.819, 18.045);
  p.lineTo(15.928, 18.014);
  p.lineTo(16.009, 17.976);
  p.lineTo(16.058, 17.925);
  p.lineTo(16.077, 17.857);
  p.lineTo(16.07, 17.769);
  p.lineTo(16.043, 17.658);
  p.lineTo(16.002, 17.527);
  p.lineTo(15.957, 17.377);
  p.lineTo(15.915, 17.215);
  p.lineTo(15.885, 17.047);
  p.lineTo(15.873, 16.881);
  p.lineTo(15.885, 16.725);
  p.lineTo(15.922, 16.59);
  p.lineTo(15.986, 16.481);
  p.lineTo(16.075, 16.405);
  p.lineTo(16.185, 16.366);
  p.lineTo(16.311, 16.365);
  p.lineTo(16.448, 16.401);
  p.lineTo(16.588, 16.468);
  p.lineTo(16.726, 16.561);
  p.lineTo(16.856, 16.672);
  p.lineTo(16.976, 16.789);
  p.lineTo(17.083, 16.903);
  p.lineTo(17.177, 17.004);
  p.lineTo(17.258, 17.082);
  p.lineTo(17.332, 17.133);
  p.lineTo(17.4, 17.15);
  p.lineTo(17.468, 17.133);
  p.lineTo(17.542, 17.082);
  p.lineTo(17.623, 17.004);
  p.lineTo(17.717, 16.903);
  p.lineTo(17.824, 16.789);
  p.lineTo(17.944, 16.672);
  p.lineTo(18.074, 16.561);
  p.lineTo(18.212, 16.468);
  p.lineTo(18.352, 16.401);
  p.lineTo(18.489, 16.365);
  p.lineTo(18.615, 16.366);
  p.lineTo(18.725, 16.405);
  p.lineTo(18.814, 16.481);
  p.lineTo(18.878, 16.59);
  p.lineTo(18.915, 16.725);
  p.lineTo(18.927, 16.881);
  p.lineTo(18.915, 17.047);
  p.lineTo(18.885, 17.215);
  p.lineTo(18.843, 17.377);
  p.lineTo(18.798, 17.527);
  p.lineTo(18.757, 17.658);
  p.lineTo(18.73, 17.769);
  p.lineTo(18.723, 17.857);
  p.lineTo(18.742, 17.925);
  p.lineTo(18.791, 17.976);
  p.lineTo(18.872, 18.014);
  p.lineTo(18.981, 18.045);
  p.lineTo(19.115, 18.076);
  p.lineTo(19.267, 18.111);
  p.lineTo(19.428, 18.156);
  p.lineTo(19.589, 18.215);
  p.lineTo(19.739, 18.288);
  p.lineTo(19.868, 18.375);
  p.lineTo(19.967, 18.475);
  p.lineTo(20.029, 18.585);
  p.close();
  p.addOval(Rect.fromLTRB(16.1, 17.4, 18.7, 20));
  return p;
}

Path _pathAgentPreset() {
  final p = Path();
  p.addOval(Rect.fromLTRB(15, 2, 21, 8));
  p.addOval(Rect.fromLTRB(3, 9, 9, 15));
  p.addOval(Rect.fromLTRB(15, 16, 21, 22));
  p.moveTo(8.59, 13.51);
  p.lineTo(15.42, 17.49);
  p.moveTo(15.41, 6.51);
  p.lineTo(8.59, 10.49);
  return p;
}

Path _pathPluginBuiltin() {
  final p = Path();
  p.moveTo(3, 8.4);
  p.lineTo(12.5, 8.4);
  p.moveTo(17.5, 8.4);
  p.lineTo(21, 8.4);
  p.addOval(Rect.fromLTRB(12.5, 5.4, 17.5, 11.4));
  p.moveTo(3, 14.4);
  p.lineTo(4.5, 14.4);
  p.moveTo(9.5, 14.4);
  p.lineTo(21, 14.4);
  p.addOval(Rect.fromLTRB(4.5, 11.4, 9.5, 17.4));
  p.moveTo(3, 20.4);
  p.lineTo(12.5, 20.4);
  p.moveTo(17.5, 20.4);
  p.lineTo(21, 20.4);
  p.addOval(Rect.fromLTRB(12.5, 17.4, 17.5, 23.4));
  return p;
}

Path _pathPluginThirdParty() {
  final p = Path();
  p.moveTo(3, 8.4);
  p.lineTo(12.5, 8.4);
  p.moveTo(17.5, 8.4);
  p.lineTo(21, 8.4);
  p.addOval(Rect.fromLTRB(12.5, 5.4, 17.5, 11.4));
  p.moveTo(3, 14.4);
  p.lineTo(4.5, 14.4);
  p.moveTo(9.5, 14.4);
  p.lineTo(21, 14.4);
  p.addOval(Rect.fromLTRB(4.5, 11.4, 9.5, 17.4));
  p.moveTo(3, 20.4);
  p.lineTo(12.5, 20.4);
  p.moveTo(17.5, 20.4);
  p.lineTo(21, 20.4);
  p.addOval(Rect.fromLTRB(12.5, 17.4, 17.5, 23.4));
  return p;
}

Path _pathAbout() {
  final p = Path();
  p.addOval(Rect.fromLTRB(2.5, 2.5, 21.5, 21.5));
  p.moveTo(12, 16);
  p.lineTo(12, 12);
  return p;
}

Path _fillAbout() {
  final p = Path();
  p.addOval(Rect.fromLTRB(11.5, 7.5, 12.5, 8.5));
  return p;
}

Path _pathLogout() {
  final p = Path();
  p.moveTo(9, 21);
  p.lineTo(5, 21);
  p.cubicTo(3.8954, 21, 3, 20.1046, 3, 19);
  p.lineTo(3, 5);
  p.cubicTo(3, 3.8954, 3.8954, 3, 5, 3);
  p.lineTo(9, 3);
  p.moveTo(16, 17);
  p.lineTo(21, 12);
  p.lineTo(16, 7);
  p.moveTo(21, 12);
  p.lineTo(9, 12);
  return p;
}

/// 添加（`assets/settings-icons-v2/svg/10_plus.svg`，24×24、`stroke-width=1.6`）。
///
/// 远程主机二级页「添加 DSH 主机」那一行用；原件就是一根竖线 + 一根横线。
Path _pathPlus() {
  final p = Path();
  p.moveTo(12, 5);
  p.lineTo(12, 19);
  p.moveTo(5, 12);
  p.lineTo(19, 12);
  return p;
}

/// 编辑（`assets/settings-icons-v2/svg/11_edit.svg`，24×24、`stroke-width=1.6`）。
///
/// 远程主机页每行右侧的编辑按钮用。原件是「一条下划线 + 一支斜放的铅笔」，
/// 铅笔头部是两个圆弧，这里已按 SVG 端点参数化转成三次贝塞尔（每段 ≤ 90°）。
Path _pathEdit() {
  final p = Path();
  p.moveTo(12, 20);
  p.lineTo(21, 20);
  p.moveTo(16.5, 3.5);
  p.cubicTo(17.3284, 2.6716, 18.6716, 2.6716, 19.5, 3.5);
  p.cubicTo(20.3284, 4.3284, 20.3284, 5.6716, 19.5, 6.5);
  p.lineTo(7, 19);
  p.lineTo(3, 20);
  p.lineTo(4, 16);
  p.close();
  return p;
}



/// 设置页用到的全部图标。
///
/// 数据源：`assets/settings-icons-v2/svg/` 的 11 个原件（用户 2026-11-29 发的
/// 新版图标包，哈希已逐一核对）。其中 8 个与 0.1.8 用的
/// `assets/settings-icons/` 内容**完全相同**（`01_account` / `02_settings` /
/// `03_data_management` / `05_agent_preset` / `06_remote_host` / `07_permission` /
/// `08_about` / `09_logout`），所以路径沿用旧的、没有重算。
///
/// 真正变的只有三处：
///
/// 1. `04_plugins.svg` 换成新版（382 B）。它的几何与 0.1.8 的
///    `plugin-builtin.svg` / `plugin-third-party.svg` **归一后完全一致**
///    （同样是「三组滑杆 + 三个圆钮」），差别只在原件把纵向拉伸
///    `transform="scale(1,1.2)"` 直接烘进了 `viewBox="0 0 24 28.8"`。
///    所以绘制坐标不变、[SettingsIconData.viewBox] 仍是 24×28.8；
///    内置插件与第三方插件**共用这一个图标**。
/// 2. `10_plus.svg`（添加主机）→ [plus]，`stroke-width=1.6`。
/// 3. `11_edit.svg`（编辑）→ [edit]，`stroke-width=1.6`。
///
/// 10 号、11 号是远程主机二级页新增的，所以 [all] 从 10 个涨到 12 个；
/// 一级页仍然只用前 10 个（见 [settingsRows]）。
abstract final class SettingsIcons {

  /// 账号（`01_account.svg`）。
  static const SettingsIconData account = SettingsIconData(
    name: 'account',
    viewBox: Size(24, 24),
    strokedPath: _pathAccount,
  );

  /// 远程主机（`06_remote_host.svg`）。
  static const SettingsIconData remoteHost = SettingsIconData(
    name: 'remoteHost',
    viewBox: Size(24, 24),
    strokedPath: _pathRemoteHost,
    filledPath: _fillRemoteHost,
  );

  /// 系统权限（`07_permission.svg`）。
  static const SettingsIconData systemPermission = SettingsIconData(
    name: 'systemPermission',
    viewBox: Size(24, 24),
    strokedPath: _pathSystemPermission,
  );

  /// 通用设置（`02_settings.svg`）。
  static const SettingsIconData generalSettings = SettingsIconData(
    name: 'generalSettings',
    viewBox: Size(24, 24),
    strokedPath: _pathGeneralSettings,
  );

  /// 模型（`03_data_management.svg`）。
  static const SettingsIconData model = SettingsIconData(
    name: 'model',
    viewBox: Size(24, 24),
    strokedPath: _pathModel,
  );

  /// Agent 预设（`05_agent_preset.svg`）。
  static const SettingsIconData agentPreset = SettingsIconData(
    name: 'agentPreset',
    viewBox: Size(24, 24),
    strokedPath: _pathAgentPreset,
  );

  /// 内置插件（`04_plugins.svg` 新版，纵向拉伸 1.2 倍）。
  static const SettingsIconData pluginBuiltin = SettingsIconData(
    name: 'pluginBuiltin',
    viewBox: Size(24, 28.8),
    strokedPath: _pathPluginBuiltin,
  );

  /// 第三方插件（与内置插件**共用**新版 `04_plugins.svg`）。
  static const SettingsIconData pluginThirdParty = SettingsIconData(
    name: 'pluginThirdParty',
    viewBox: Size(24, 28.8),
    strokedPath: _pathPluginThirdParty,
  );

  /// 关于（`08_about.svg`）。
  static const SettingsIconData about = SettingsIconData(
    name: 'about',
    viewBox: Size(24, 24),
    strokedPath: _pathAbout,
    filledPath: _fillAbout,
  );

  /// 退出主机登录（`09_logout.svg`）。
  static const SettingsIconData logout = SettingsIconData(
    name: 'logout',
    viewBox: Size(24, 24),
    strokedPath: _pathLogout,
  );

  /// 添加（`10_plus.svg`，远程主机页专用）。
  static const SettingsIconData plus = SettingsIconData(
    name: 'plus',
    viewBox: Size(24, 24),
    strokedPath: _pathPlus,
    strokeWidth: 1.6,
  );

  /// 编辑（`11_edit.svg`，远程主机页行尾按钮专用）。
  static const SettingsIconData edit = SettingsIconData(
    name: 'edit',
    viewBox: Size(24, 24),
    strokedPath: _pathEdit,
    strokeWidth: 1.6,
  );

  /// 按语义名索引的图标表（12 个，供测试遍历）。
  static const List<SettingsIconData> all = <SettingsIconData>[
    account,
    remoteHost,
    systemPermission,
    generalSettings,
    model,
    agentPreset,
    pluginBuiltin,
    pluginThirdParty,
    about,
    logout,
    plus,
    edit,
  ];

  /// 一级页（设置首页）用到的 10 个图标，顺序即定版图的行序。
  static const List<SettingsIconData> settingsRows = <SettingsIconData>[
    account,
    remoteHost,
    systemPermission,
    generalSettings,
    model,
    agentPreset,
    pluginBuiltin,
    pluginThirdParty,
    about,
    logout,
  ];
}
