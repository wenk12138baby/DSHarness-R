/// DSH 官方 16×16 描边图标（`ICON_SYMBOLS`）的 Flutter 复刻。
///
/// 数据来源：`DeepSeekHarness/dsh/node_modules/@deepseek-ai/`
/// `dsh-web-frontend/dist/assets/index-Ciz7DZxv.js` 里压缩的图标对象（`Vw`）。
/// 官方 `dsh-client-ui-primitives` 包在安装目录里不存在（它是构建期依赖，
/// 未随产物发布），因此直接从构建产物的 SVG 字符串反推。
///
/// 提取方式：把 SVG 的 `path` / `rect` / `circle` 全部规范化为
/// moveTo / lineTo / cubicTo（圆弧用标准 SVG 端点参数化转三次贝塞尔，
/// 每段 ≤ 90°），再写成 `Path` 构建函数。**已用 sharp 把规范化后的图标
/// 与官方 SVG 逐像素对照，平均像素差 < 0.05/255**，形状一致。
///
/// 官方两档线宽：`ICON_REGULAR_STROKE = 1`、`ICON_MEDIUM_STROKE = 1.3`。
/// 图标几何按 16×16 画布给，绘制时按目标尺寸缩放。
library;

// material_ui 是 Flutter SDK 的传递依赖（不直接写在 pubspec 的 dependencies
// 里，由 flutter 自己引入），本目录不改 pubspec，故屏蔽该 lint。
// ignore_for_file: depend_on_referenced_packages

import 'package:material_ui/material_ui.dart';

/// 一个图标的矢量数据。
///
/// [strokedPath] 用当前颜色描边，[filledPath] 用当前颜色填充，
/// 与官方 SVG 的 `stroke="currentColor"` / `fill="currentColor"` 一一对应。
@immutable
class DswIconData {
  const DswIconData({
    required this.name,
    required this.viewBox,
    required this.cap,
    required this.join,
    required this.strokedPath,
    required this.filledPath,
    this.subtlePath,
    this.subtleOpacity = 1,
    this.eraserPath,
    this.eraserStrokeWidth = 4,
    this.overlayStrokedPath,
  });

  /// 语义名（与 [DswIcons] 的字段名一致）。
  final String name;

  /// 原始画布边长（官方 16×16，`info` / `cordis-plugin` 为 14×14）。
  final double viewBox;

  /// 官方 `stroke-linecap`。
  final StrokeCap cap;

  /// 官方 `stroke-linejoin`。
  final StrokeJoin join;

  /// 描边路径（可为空 Path）。
  final Path Function() strokedPath;

  /// 填充路径（可为空 Path）。
  final Path Function() filledPath;

  /// 半透明填充路径（可为空）。
  ///
  /// 个别官方图标在实色 `fill` 之外还有一层低不透明度填充（目前只有
  /// `folder-open` 的 `opacity="0.16"`）。与描边分开保存，绘制时按
  /// [subtleOpacity] 混合，避免同色叠加把图标画深。
  final Path Function()? subtlePath;

  /// [subtlePath] 的不透明度（对应官方 SVG 的 `opacity`）。
  final double subtleOpacity;

  /// 挖空路径（可为空）。
  ///
  /// 官方个别图标用 `<mask>` 把一条粗线从图形上「擦」掉（目前只有
  /// `archive-off-outline` 的斜杠）。这里存的是那条**中心线**，绘制时按
  /// [eraserStrokeWidth] 描边后用 [BlendMode.clear] 擦除，与官方 mask 等价。
  final Path Function()? eraserPath;

  /// [eraserPath] 的描边宽度（画布单位；官方 mask 里是 `stroke-width="4"`）。
  final double eraserStrokeWidth;

  /// 擦除之后再画一遍的描边路径（官方把斜杠本体画在 `</g>` 之后）。
  final Path Function()? overlayStrokedPath;
}


/// `settings-outline` — 设置。
Path _pathSettings() {
  final p = Path();
    p.moveTo(8, 9.7501);
    p.cubicTo(8.9665, 9.7501, 9.75, 8.9666, 9.75, 8.0001);
    p.cubicTo(9.75, 7.0336, 8.9665, 6.2501, 8, 6.2501);
    p.cubicTo(7.0335, 6.2501, 6.25, 7.0336, 6.25, 8.0001);
    p.cubicTo(6.25, 8.9666, 7.0335, 9.7501, 8, 9.7501);
    p.close();
    p.moveTo(13.0107, 7.7938);
    p.cubicTo(12.9505, 7.894, 12.9205, 7.9441, 12.9205, 7.9995);
    p.cubicTo(12.9205, 8.0549, 12.9505, 8.105, 13.0106, 8.2053);
    p.lineTo(13.9849, 9.8301);
    p.cubicTo(14.045, 9.9303, 14.0751, 9.9804, 14.0751, 10.0358);
    p.cubicTo(14.0751, 10.0911, 14.045, 10.1413, 13.9849, 10.2415);
    p.lineTo(13.0037, 11.8777);
    p.cubicTo(12.9468, 11.9726, 12.9184, 12.0201, 12.8725, 12.0461);
    p.cubicTo(12.8267, 12.072, 12.7713, 12.072, 12.6607, 12.072);
    p.lineTo(10.6704, 12.072);
    p.cubicTo(10.5598, 12.072, 10.5045, 12.072, 10.4586, 12.098);
    p.cubicTo(10.4128, 12.1239, 10.3843, 12.1714, 10.3274, 12.2662);
    p.lineTo(9.3383, 13.9142);
    p.cubicTo(9.2813, 14.009, 9.2529, 14.0564, 9.207, 14.0823);
    p.cubicTo(9.1612, 14.1083, 9.1059, 14.1083, 8.9953, 14.1083);
    p.lineTo(7.0049, 14.1083);
    p.cubicTo(6.8943, 14.1083, 6.839, 14.1083, 6.7931, 14.0823);
    p.cubicTo(6.7473, 14.0564, 6.7188, 14.009, 6.6619, 13.9142);
    p.lineTo(5.6727, 12.2662);
    p.cubicTo(5.6158, 12.1714, 5.5873, 12.1239, 5.5415, 12.098);
    p.cubicTo(5.4957, 12.072, 5.4404, 12.072, 5.3298, 12.072);
    p.lineTo(3.3394, 12.072);
    p.cubicTo(3.2288, 12.072, 3.1735, 12.072, 3.1276, 12.0461);
    p.cubicTo(3.0818, 12.0201, 3.0533, 11.9726, 2.9964, 11.8777);
    p.lineTo(2.0152, 10.2415);
    p.cubicTo(1.9551, 10.1413, 1.925, 10.0911, 1.925, 10.0358);
    p.cubicTo(1.925, 9.9804, 1.9551, 9.9303, 2.0152, 9.8301);
    p.lineTo(2.9895, 8.2053);
    p.cubicTo(3.0496, 8.105, 3.0797, 8.0549, 3.0797, 7.9995);
    p.cubicTo(3.0797, 7.9441, 3.0496, 7.894, 2.9895, 7.7938);
    p.lineTo(2.0153, 6.1701);
    p.cubicTo(1.9551, 6.0699, 1.9251, 6.0198, 1.9251, 5.9644);
    p.cubicTo(1.9251, 5.909, 1.9551, 5.8589, 2.0152, 5.7586);
    p.lineTo(2.9964, 4.1224);
    p.cubicTo(3.0533, 4.0275, 3.0818, 3.98, 3.1276, 3.9541);
    p.cubicTo(3.1735, 3.9281, 3.2288, 3.9281, 3.3394, 3.9281);
    p.lineTo(5.3298, 3.9281);
    p.cubicTo(5.4404, 3.9281, 5.4957, 3.9281, 5.5415, 3.9022);
    p.cubicTo(5.5873, 3.8762, 5.6158, 3.8288, 5.6727, 3.734);
    p.lineTo(6.6619, 2.086);
    p.cubicTo(6.7188, 1.9912, 6.7473, 1.9438, 6.7931, 1.9178);
    p.cubicTo(6.839, 1.8919, 6.8943, 1.8919, 7.0049, 1.8919);
    p.lineTo(8.9953, 1.8919);
    p.cubicTo(9.1059, 1.8919, 9.1612, 1.8919, 9.207, 1.9178);
    p.cubicTo(9.2529, 1.9438, 9.2813, 1.9912, 9.3383, 2.086);
    p.lineTo(10.3274, 3.734);
    p.cubicTo(10.3843, 3.8288, 10.4128, 3.8762, 10.4586, 3.9022);
    p.cubicTo(10.5045, 3.9281, 10.5598, 3.9281, 10.6704, 3.9281);
    p.lineTo(12.6607, 3.9281);
    p.cubicTo(12.7713, 3.9281, 12.8267, 3.9281, 12.8725, 3.9541);
    p.cubicTo(12.9184, 3.98, 12.9468, 4.0275, 13.0037, 4.1224);
    p.lineTo(13.9849, 5.7586);
    p.cubicTo(14.045, 5.8589, 14.0751, 5.909, 14.0751, 5.9644);
    p.cubicTo(14.0751, 6.0198, 14.045, 6.0699, 13.9849, 6.1701);
    p.lineTo(13.0107, 7.7938);
    p.close();
  return p;
}

Path _fillSettings() {
  final p = Path();
  return p;
}

/// `search-outline` — 搜索。
Path _pathSearch() {
  final p = Path();
    p.moveTo(6.5873, 11.8586);
    p.cubicTo(9.5506, 11.8586, 11.9529, 9.4564, 11.9529, 6.493);
    p.cubicTo(11.9529, 3.5297, 9.5506, 1.1274, 6.5873, 1.1274);
    p.cubicTo(3.6239, 1.1274, 1.2217, 3.5297, 1.2217, 6.493);
    p.cubicTo(1.2217, 9.4564, 3.6239, 11.8586, 6.5873, 11.8586);
    p.close();
    p.moveTo(10.2991, 10.3933);
    p.lineTo(14.7783, 14.8725);
  return p;
}

Path _fillSearch() {
  final p = Path();
  return p;
}

/// `new-chat-outline` — 新建会话。
Path _pathNewChat() {
  final p = Path();
    p.moveTo(2.3709, 11.2501);
    p.cubicTo(1.5875, 9.8929, 1.3207, 8.2983, 1.6197, 6.7601);
    p.cubicTo(1.9187, 5.2218, 2.7634, 3.8433, 3.9983, 2.8785);
    p.cubicTo(5.2331, 1.9136, 6.7749, 1.4274, 8.3399, 1.5092);
    p.cubicTo(9.9048, 1.5911, 11.3875, 2.2356, 12.5149, 3.3241);
    p.cubicTo(13.6425, 4.4127, 14.3387, 5.8721, 14.4754, 7.4334);
    p.cubicTo(14.612, 8.9947, 14.18, 10.5529, 13.2587, 11.8209);
    p.cubicTo(12.3375, 13.0888, 10.9891, 13.9813, 9.4619, 14.3337);
    p.cubicTo(8.1869, 14.628, 6.859, 14.5294, 5.6499, 14.0605);
    p.cubicTo(5.1712, 13.8748, 4.7696, 13.4932, 4.2653, 13.3967);
    p.cubicTo(3.6741, 13.2835, 2.9526, 13.5598, 2.0379, 14.3337);
    p.moveTo(8, 5);
    p.lineTo(8, 11);
    p.moveTo(5, 8);
    p.lineTo(11, 8);
  return p;
}

Path _fillNewChat() {
  final p = Path();
  return p;
}

/// `plus-outline` — 添加。
Path _pathPlus() {
  final p = Path();
    p.moveTo(8, 2);
    p.lineTo(8, 14);
    p.moveTo(2, 8);
    p.lineTo(14, 8);
  return p;
}

Path _fillPlus() {
  final p = Path();
  return p;
}

/// `close-outline` — 关闭。
Path _pathClose() {
  final p = Path();
    p.moveTo(2.5, 2.5);
    p.lineTo(13.5, 13.5);
    p.moveTo(13.5, 2.5);
    p.lineTo(2.5, 13.5);
  return p;
}

Path _fillClose() {
  final p = Path();
  return p;
}

/// `chevron-left-outline` — 返回 / 收起（左箭头）。
Path _pathChevronLeft() {
  final p = Path();
    p.moveTo(10, 4);
    p.lineTo(6.7071, 7.2929);
    p.cubicTo(6.3166, 7.6834, 6.3166, 8.3166, 6.7071, 8.7071);
    p.lineTo(10, 12);
  return p;
}

Path _fillChevronLeft() {
  final p = Path();
  return p;
}

/// `chevron-right-outline` — 展开（右箭头）。
Path _pathChevronRight() {
  final p = Path();
    p.moveTo(6, 12);
    p.lineTo(9.2929, 8.7071);
    p.cubicTo(9.6834, 8.3166, 9.6834, 7.6834, 9.2929, 7.2929);
    p.lineTo(6, 4);
  return p;
}

Path _fillChevronRight() {
  final p = Path();
  return p;
}

/// `chevron-down-outline` — 展开（下箭头）。
Path _pathChevronDown() {
  final p = Path();
    p.moveTo(4, 6);
    p.lineTo(7.2929, 9.2929);
    p.cubicTo(7.6834, 9.6834, 8.3166, 9.6834, 8.7071, 9.2929);
    p.lineTo(12, 6);
  return p;
}

Path _fillChevronDown() {
  final p = Path();
  return p;
}

/// `chevron-up-outline` — 折叠（上箭头）。
Path _pathChevronUp() {
  final p = Path();
    p.moveTo(12, 10);
    p.lineTo(8.7071, 6.7071);
    p.cubicTo(8.3166, 6.3166, 7.6834, 6.3166, 7.2929, 6.7071);
    p.lineTo(4, 10);
  return p;
}

Path _fillChevronUp() {
  final p = Path();
  return p;
}

/// `ellipsis-outline` — 更多。
Path _pathMore() {
  final p = Path();
  return p;
}

Path _fillMore() {
  final p = Path();
    p.moveTo(3, 9);
    p.cubicTo(3.5523, 9, 4, 8.5523, 4, 8);
    p.cubicTo(4, 7.4477, 3.5523, 7, 3, 7);
    p.cubicTo(2.4477, 7, 2, 7.4477, 2, 8);
    p.cubicTo(2, 8.5523, 2.4477, 9, 3, 9);
    p.close();
    p.moveTo(8, 9);
    p.cubicTo(8.5523, 9, 9, 8.5523, 9, 8);
    p.cubicTo(9, 7.4477, 8.5523, 7, 8, 7);
    p.cubicTo(7.4477, 7, 7, 7.4477, 7, 8);
    p.cubicTo(7, 8.5523, 7.4477, 9, 8, 9);
    p.close();
    p.moveTo(13, 9);
    p.cubicTo(13.5523, 9, 14, 8.5523, 14, 8);
    p.cubicTo(14, 7.4477, 13.5523, 7, 13, 7);
    p.cubicTo(12.4477, 7, 12, 7.4477, 12, 8);
    p.cubicTo(12, 8.5523, 12.4477, 9, 13, 9);
    p.close();
  return p;
}

/// `check-outline` — 检查 / 勾选。
Path _pathCheck() {
  final p = Path();
    p.moveTo(2.25, 8.5);
    p.lineTo(5.4973, 11.7473);
    p.cubicTo(5.9052, 12.1552, 6.5726, 12.1344, 6.9543, 11.7018);
    p.lineTo(13.75, 4);
  return p;
}

Path _fillCheck() {
  final p = Path();
  return p;
}

/// `user-outline` — 账号。
Path _pathAccount() {
  final p = Path();
    p.moveTo(8, 8.25);
    p.cubicTo(9.5188, 8.25, 10.75, 7.0188, 10.75, 5.5);
    p.cubicTo(10.75, 3.9812, 9.5188, 2.75, 8, 2.75);
    p.cubicTo(6.4812, 2.75, 5.25, 3.9812, 5.25, 5.5);
    p.cubicTo(5.25, 7.0188, 6.4812, 8.25, 8, 8.25);
    p.close();
    p.moveTo(2.5, 14.5);
    p.cubicTo(2.5, 11.5, 5.25, 10.25, 8, 10.25);
    p.cubicTo(10.75, 10.25, 13.5, 11.5, 13.5, 14.5);
  return p;
}

Path _fillAccount() {
  final p = Path();
  return p;
}

/// `layers-outline` — 模型。
Path _pathModel() {
  final p = Path();
    p.moveTo(8.4814, 2.3044);
    p.cubicTo(8.1756, 2.1649, 7.8244, 2.1649, 7.5186, 2.3044);
    p.lineTo(2.548, 4.5664);
    p.cubicTo(2.3377, 4.6591, 2.202, 4.8673, 2.202, 5.0971);
    p.cubicTo(2.202, 5.3269, 2.3377, 5.535, 2.548, 5.6278);
    p.lineTo(7.5244, 7.8956);
    p.cubicTo(7.8302, 8.0351, 8.1814, 8.0351, 8.4872, 7.8956);
    p.lineTo(13.4636, 5.6336);
    p.cubicTo(13.6739, 5.5409, 13.8096, 5.3327, 13.8096, 5.1029);
    p.cubicTo(13.8096, 4.8731, 13.6739, 4.6649, 13.4636, 4.5722);
    p.close();
    p.moveTo(2.2, 8);
    p.cubicTo(2.1994, 8.2265, 2.3308, 8.4327, 2.5364, 8.5278);
    p.lineTo(7.5244, 10.7956);
    p.cubicTo(7.8285, 10.9333, 8.1772, 10.9333, 8.4814, 10.7956);
    p.lineTo(13.4578, 8.5336);
    p.cubicTo(13.6676, 8.4393, 13.8018, 8.23, 13.8, 8);
    p.moveTo(2.2, 10.9);
    p.cubicTo(2.1994, 11.1265, 2.3308, 11.3327, 2.5364, 11.4278);
    p.lineTo(7.5244, 13.6956);
    p.cubicTo(7.8285, 13.8334, 8.1772, 13.8334, 8.4814, 13.6956);
    p.lineTo(13.4578, 11.4336);
    p.cubicTo(13.6676, 11.3393, 13.8019, 11.13, 13.8, 10.9);
  return p;
}

Path _fillModel() {
  final p = Path();
  return p;
}

/// `cordis-plugin-outline` — 插件。
Path _pathPlugins() {
  final p = Path();
    p.moveTo(6.2378, 8);
    p.cubicTo(6.2378, 7.3704, 6.5737, 6.7887, 7.1189, 6.4739);
    p.cubicTo(7.6641, 6.1591, 8.3359, 6.1591, 8.8811, 6.4739);
    p.cubicTo(9.4263, 6.7887, 9.7622, 7.3704, 9.7622, 8);
    p.cubicTo(9.7622, 8.6296, 9.4263, 9.2113, 8.8811, 9.5261);
    p.cubicTo(8.3359, 9.8409, 7.6641, 9.8409, 7.1189, 9.5261);
    p.cubicTo(6.5737, 9.2113, 6.2378, 8.6296, 6.2378, 8);
    p.close();
  return p;
}

Path _fillPlugins() {
  final p = Path();
    p.moveTo(3.1614, 6.5907);
    p.lineTo(1.7521, 8.0001);
    p.lineTo(3.1062, 9.3542);
    p.lineTo(2.3991, 10.0613);
    p.lineTo(0.8329, 8.4952);
    p.cubicTo(0.5596, 8.2218, 0.5596, 7.7783, 0.8329, 7.5049);
    p.lineTo(2.4543, 5.8836);
    p.lineTo(3.1614, 6.5907);
    p.close();
    p.moveTo(8.4951, 15.1671);
    p.cubicTo(8.2218, 15.4405, 7.7783, 15.4404, 7.5049, 15.1671);
    p.lineTo(5.9346, 13.5968);
    p.lineTo(6.6417, 12.8897);
    p.lineTo(8, 14.248);
    p.lineTo(9.4094, 12.8386);
    p.lineTo(10.1165, 13.5457);
    p.lineTo(8.4951, 15.1671);
    p.close();
    p.moveTo(15.1671, 7.5049);
    p.cubicTo(15.4403, 7.7782, 15.4401, 8.2218, 15.1671, 8.4952);
    p.lineTo(13.652, 10.0102);
    p.lineTo(12.9449, 9.3031);
    p.lineTo(14.248, 8.0001);
    p.lineTo(12.8897, 6.6418);
    p.lineTo(13.5968, 5.9347);
    p.lineTo(15.1671, 7.5049);
    p.close();
    p.moveTo(9.3541, 3.1062);
    p.lineTo(8, 1.7521);
    p.lineTo(6.697, 3.0551);
    p.lineTo(5.9899, 2.348);
    p.lineTo(7.5049, 0.833);
    p.cubicTo(7.7783, 0.56, 8.2219, 0.5598, 8.4951, 0.833);
    p.lineTo(10.0612, 2.3991);
    p.lineTo(9.3541, 3.1062);
    p.close();
  return p;
}

/// `api-outline` — API / 密钥。
Path _pathApi() {
  final p = Path();
    p.moveTo(3, 4);
    p.lineTo(7, 8);
    p.lineTo(3, 12);
    p.moveTo(9, 12);
    p.lineTo(13, 12);
  return p;
}

Path _fillApi() {
  final p = Path();
  return p;
}

/// `trash-outline` — 删除。
Path _pathDelete() {
  final p = Path();
    p.moveTo(1.2815, 3.8883);
    p.lineTo(14.7187, 3.8883);
    p.moveTo(5.416, 3.8883);
    p.lineTo(5.416, 2.4796);
    p.cubicTo(5.416, 2.2928, 5.5249, 2.1137, 5.7188, 1.9816);
    p.cubicTo(5.9126, 1.8495, 6.1755, 1.7753, 6.4496, 1.7753);
    p.lineTo(9.5505, 1.7753);
    p.cubicTo(9.8247, 1.7753, 10.0876, 1.8495, 10.2814, 1.9816);
    p.cubicTo(10.4753, 2.1137, 10.5842, 2.2928, 10.5842, 2.4796);
    p.lineTo(10.5842, 3.8883);
    p.moveTo(2.5735, 3.8883);
    p.lineTo(3.1937, 13.2943);
    p.cubicTo(3.2194, 13.5502, 3.3395, 13.7872, 3.5307, 13.9593);
    p.cubicTo(3.7218, 14.1313, 3.9702, 14.2259, 4.2273, 14.2246);
    p.lineTo(11.7728, 14.2246);
    p.cubicTo(12.0299, 14.2259, 12.2783, 14.1313, 12.4694, 13.9593);
    p.cubicTo(12.6605, 13.7872, 12.7807, 13.5502, 12.8064, 13.2943);
    p.lineTo(13.4266, 3.8883);
    p.moveTo(6.4495, 6.9893);
    p.lineTo(6.4495, 11.1238);
    p.moveTo(9.5505, 6.9893);
    p.lineTo(9.5505, 11.1238);
  return p;
}

Path _fillDelete() {
  final p = Path();
  return p;
}

/// `edit-outline` — 编辑。
Path _pathEdit() {
  final p = Path();
    p.moveTo(7.7849, 8.2388);
    p.lineTo(13.888, 2.1357);
  return p;
}

Path _fillEdit() {
  final p = Path();
    p.moveTo(8.856, 2.6997);
    p.lineTo(4.1997, 2.6997);
    p.cubicTo(3.3714, 2.6997, 2.6999, 3.3715, 2.6997, 4.1997);
    p.lineTo(2.6997, 11.8003);
    p.cubicTo(2.6999, 12.6285, 3.3714, 13.3003, 4.1997, 13.3003);
    p.lineTo(11.8003, 13.3003);
    p.cubicTo(12.6283, 13.2999, 13.3001, 12.6283, 13.3003, 11.8003);
    p.lineTo(13.3003, 7.8989);
    p.lineTo(14.3003, 7.8989);
    p.lineTo(14.3003, 11.8003);
    p.cubicTo(14.3001, 13.1806, 13.1806, 14.2999, 11.8003, 14.3003);
    p.lineTo(4.1997, 14.3003);
    p.cubicTo(2.8191, 14.3003, 1.6999, 13.1808, 1.6997, 11.8003);
    p.lineTo(1.6997, 4.1997);
    p.cubicTo(1.6999, 2.8192, 2.8191, 1.6997, 4.1997, 1.6997);
    p.lineTo(8.856, 1.6997);
    p.lineTo(8.856, 2.6997);
    p.close();
  return p;
}

/// `right-up-outline` — 外部链接。
Path _pathExternalLink() {
  final p = Path();
    p.moveTo(2.7744, 13.2255);
    p.lineTo(12.3756, 3.6243);
  return p;
}

Path _fillExternalLink() {
  final p = Path();
    p.moveTo(11.7256, 2.7744);
    p.cubicTo(12.5538, 2.7747, 13.2256, 3.4462, 13.2256, 4.2744);
    p.lineTo(13.2256, 10.1416);
    p.lineTo(12.2256, 10.1416);
    p.lineTo(12.2256, 4.2744);
    p.cubicTo(12.2256, 3.9984, 12.0015, 3.7747, 11.7256, 3.7744);
    p.lineTo(5.7207, 3.7744);
    p.lineTo(5.7207, 2.7744);
    p.lineTo(11.7256, 2.7744);
    p.close();
  return p;
}

/// `light-outline` — 太阳 / 浅色主题。
Path _pathLight() {
  final p = Path();
    p.moveTo(8.0001, 11.8117);
    p.cubicTo(10.1052, 11.8117, 11.8117, 10.1052, 11.8117, 8.0001);
    p.cubicTo(11.8117, 5.895, 10.1052, 4.1885, 8.0001, 4.1885);
    p.cubicTo(5.895, 4.1885, 4.1885, 5.895, 4.1885, 8.0001);
    p.cubicTo(4.1885, 10.1052, 5.895, 11.8117, 8.0001, 11.8117);
    p.close();
    p.moveTo(13.3899, 8);
    p.lineTo(15.1499, 8);
    p.moveTo(11.8115, 11.8115);
    p.lineTo(13.0556, 13.0556);
    p.moveTo(8, 13.3901);
    p.lineTo(8, 15.1501);
    p.moveTo(4.1887, 11.8115);
    p.lineTo(2.9446, 13.0556);
    p.moveTo(2.6101, 8);
    p.lineTo(0.8501, 8);
    p.moveTo(4.1887, 4.1886);
    p.lineTo(2.9446, 2.9445);
    p.moveTo(8, 2.6101);
    p.lineTo(8, 0.8501);
    p.moveTo(11.8115, 4.1886);
    p.lineTo(13.0556, 2.9445);
  return p;
}

Path _fillLight() {
  final p = Path();
  return p;
}

/// `dark-outline` — 月亮 / 深色主题。
Path _pathDark() {
  final p = Path();
    p.moveTo(14.1127, 8.7066);
    p.cubicTo(14.2576, 8.606, 14.4627, 8.7135, 14.4386, 8.8883);
    p.cubicTo(14.2901, 9.9657, 13.8731, 10.9912, 13.2229, 11.8692);
    p.cubicTo(12.479, 12.8735, 11.4613, 13.6421, 10.2917, 14.0829);
    p.cubicTo(9.1222, 14.5236, 7.8504, 14.6179, 6.6287, 14.3543);
    p.cubicTo(5.4069, 14.0907, 4.2871, 13.4805, 3.4033, 12.5967);
    p.cubicTo(2.5196, 11.7129, 1.9093, 10.5931, 1.6457, 9.3713);
    p.cubicTo(1.3821, 8.1496, 1.4764, 6.8778, 1.9171, 5.7082);
    p.cubicTo(2.3579, 4.5387, 3.1265, 3.521, 4.1308, 2.7771);
    p.cubicTo(5.0088, 2.1269, 6.0343, 1.7099, 7.1117, 1.5614);
    p.cubicTo(7.2865, 1.5373, 7.394, 1.7424, 7.2934, 1.8873);
    p.cubicTo(6.687, 2.761, 6.3788, 3.8124, 6.4231, 4.8834);
    p.cubicTo(6.4739, 6.1119, 6.9847, 7.2764, 7.8541, 8.1459);
    p.cubicTo(8.7235, 9.0153, 9.888, 9.5261, 11.1166, 9.5769);
    p.cubicTo(12.1876, 9.6211, 13.239, 9.313, 14.1127, 8.7066);
    p.close();
  return p;
}

Path _fillDark() {
  final p = Path();
  return p;
}

/// `refresh-outline` — 刷新。
Path _pathRefresh() {
  final p = Path();
    p.moveTo(14.5001, 8);
    p.cubicTo(14.5, 9.2855, 14.1188, 10.5422, 13.4045, 11.611);
    p.cubicTo(12.6903, 12.6799, 11.6752, 13.5129, 10.4875, 14.0049);
    p.cubicTo(9.2998, 14.4968, 7.993, 14.6255, 6.7321, 14.3747);
    p.cubicTo(5.4713, 14.124, 4.3131, 13.505, 3.4041, 12.596);
    p.cubicTo(2.4951, 11.687, 1.8761, 10.5288, 1.6254, 9.268);
    p.cubicTo(1.3746, 8.0072, 1.5033, 6.7003, 1.9952, 5.5126);
    p.cubicTo(2.4872, 4.3249, 3.3203, 3.3098, 4.3891, 2.5956);
    p.cubicTo(5.458, 1.8813, 6.7146, 1.5001, 8.0001, 1.5);
    p.cubicTo(9.9001, 1.5, 11.7001, 2.3, 13.0001, 3.6);
    p.lineTo(14.5001, 5.1);
    p.moveTo(14.4999, 1.5);
    p.lineTo(14.4999, 5.1);
    p.lineTo(10.8999, 5.1);
  return p;
}

Path _fillRefresh() {
  final p = Path();
  return p;
}

/// `copy-outline` — 复制。
Path _pathCopy() {
  final p = Path();
    p.moveTo(3.5208, 4.0737);
    p.lineTo(9.9139, 4.0737);
    p.cubicTo(11.0185, 4.0737, 11.9139, 4.9692, 11.9139, 6.0737);
    p.lineTo(11.9139, 12.4669);
    p.cubicTo(11.9139, 13.5715, 11.0185, 14.4669, 9.9139, 14.4669);
    p.lineTo(3.5208, 14.4669);
    p.cubicTo(2.4162, 14.4669, 1.5208, 13.5715, 1.5208, 12.4669);
    p.lineTo(1.5208, 6.0737);
    p.cubicTo(1.5207, 4.9692, 2.4162, 4.0737, 3.5207, 4.0737);
    p.close();
  return p;
}

Path _fillCopy() {
  final p = Path();
    p.moveTo(11.9792, 1.533);
    p.cubicTo(13.36, 1.533, 14.4792, 2.6522, 14.4792, 4.033);
    p.lineTo(14.4792, 9.4285);
    p.cubicTo(14.4792, 10.3756, 13.9521, 11.1987, 13.1755, 11.6228);
    p.lineTo(13.1755, 10.3298);
    p.cubicTo(13.3652, 10.0787, 13.4792, 9.7674, 13.4792, 9.4285);
    p.lineTo(13.4792, 4.033);
    p.cubicTo(13.4792, 3.2045, 12.8077, 2.533, 11.9792, 2.533);
    p.lineTo(6.5837, 2.533);
    p.cubicTo(6.2797, 2.533, 5.9968, 2.6235, 5.7605, 2.779);
    p.lineTo(4.4236, 2.779);
    p.cubicTo(4.8565, 2.0346, 5.6606, 1.533, 6.5837, 1.533);
    p.lineTo(11.9792, 1.533);
    p.close();
  return p;
}

/// `info-outline` — 信息。
Path _pathInfo() {
  final p = Path();
  return p;
}

Path _fillInfo() {
  final p = Path();
    p.moveTo(12.5757, 7.0001);
    p.cubicTo(12.5757, 3.9209, 10.0794, 1.4246, 7.0001, 1.4246);
    p.cubicTo(3.9208, 1.4246, 1.4246, 3.9208, 1.4246, 7.0001);
    p.cubicTo(1.4246, 10.0794, 3.9209, 12.5757, 7.0001, 12.5757);
    p.cubicTo(10.0793, 12.5756, 12.5756, 10.0793, 12.5757, 7.0001);
    p.close();
    p.moveTo(13.8002, 7.0001);
    p.cubicTo(13.8001, 10.7559, 10.7559, 13.8001, 7.0001, 13.8002);
    p.cubicTo(3.2443, 13.8002, 0.1993, 10.7559, 0.1992, 7.0001);
    p.cubicTo(0.1992, 3.2443, 3.2443, 0.1992, 7.0001, 0.1992);
    p.cubicTo(10.7559, 0.1993, 13.8002, 3.2443, 13.8002, 7.0001);
    p.close();
    p.moveTo(7.6127, 3.1892);
    p.lineTo(7.6127, 4.5599);
    p.lineTo(6.3873, 4.5599);
    p.lineTo(6.3873, 3.1892);
    p.lineTo(7.6127, 3.1892);
    p.close();
    p.moveTo(7.6127, 5.6892);
    p.lineTo(7.6127, 10.8109);
    p.lineTo(6.3873, 10.8109);
    p.lineTo(6.3873, 5.6892);
    p.lineTo(7.6127, 5.6892);
    p.close();
  return p;
}

/// `warning-outline` — 警告。
Path _pathWarning() {
  final p = Path();
    p.moveTo(8, 14.5);
    p.cubicTo(11.5899, 14.5, 14.5, 11.5899, 14.5, 8);
    p.cubicTo(14.5, 4.4101, 11.5899, 1.5, 8, 1.5);
    p.cubicTo(4.4101, 1.5, 1.5, 4.4101, 1.5, 8);
    p.cubicTo(1.5, 11.5899, 4.4101, 14.5, 8, 14.5);
    p.close();
    p.moveTo(8, 4.292);
    p.lineTo(8, 9.792);
    p.moveTo(8, 10.708);
    p.lineTo(8, 11.708);
  return p;
}

Path _fillWarning() {
  final p = Path();
  return p;
}

/// `paper-plane-outline` — 发送。
Path _pathSend() {
  final p = Path();
    p.moveTo(4.7402, 9.1103);
    p.lineTo(1.8288, 7.7987);
    p.cubicTo(1.7502, 7.7632, 1.7503, 7.6516, 1.8289, 7.6163);
    p.lineTo(12.9665, 2.6094);
    p.cubicTo(13.0354, 2.5785, 13.1125, 2.6321, 13.1073, 2.7075);
    p.lineTo(12.3914, 13.1388);
    p.cubicTo(12.3864, 13.2117, 12.3073, 13.2548, 12.2433, 13.2194);
    p.lineTo(6.1268, 9.8366);
    p.moveTo(8.4434, 11.0825);
    p.lineTo(6.2832, 13.2843);
    p.cubicTo(6.2205, 13.3482, 6.1118, 13.3038, 6.1118, 13.2143);
    p.lineTo(6.1118, 9.8677);
    p.cubicTo(6.1118, 9.8416, 6.122, 9.8166, 6.1402, 9.7979);
    p.lineTo(12.972, 2.7875);
  return p;
}

Path _fillSend() {
  final p = Path();
  return p;
}

/// `apps-add-outline` — 工具区「更多」入口（`PanelMoreMenu`）。
Path _pathAppsAddOutlineRegular() {
  final p = Path();
    p.moveTo(3.2500, 2.2500);
    p.lineTo(5.2500, 2.2500);
    p.cubicTo(5.8023, 2.2500, 6.2500, 2.6977, 6.2500, 3.2500);
    p.lineTo(6.2500, 5.2500);
    p.cubicTo(6.2500, 5.8023, 5.8023, 6.2500, 5.2500, 6.2500);
    p.lineTo(3.2500, 6.2500);
    p.cubicTo(2.6977, 6.2500, 2.2500, 5.8023, 2.2500, 5.2500);
    p.lineTo(2.2500, 3.2500);
    p.cubicTo(2.2500, 2.6977, 2.6977, 2.2500, 3.2500, 2.2500);
    p.close();
    p.moveTo(3.2500, 9.7500);
    p.lineTo(5.2500, 9.7500);
    p.cubicTo(5.8023, 9.7500, 6.2500, 10.1977, 6.2500, 10.7500);
    p.lineTo(6.2500, 12.7500);
    p.cubicTo(6.2500, 13.3023, 5.8023, 13.7500, 5.2500, 13.7500);
    p.lineTo(3.2500, 13.7500);
    p.cubicTo(2.6977, 13.7500, 2.2500, 13.3023, 2.2500, 12.7500);
    p.lineTo(2.2500, 10.7500);
    p.cubicTo(2.2500, 10.1977, 2.6977, 9.7500, 3.2500, 9.7500);
    p.close();
    p.moveTo(10.7500, 9.7500);
    p.lineTo(12.7500, 9.7500);
    p.cubicTo(13.3023, 9.7500, 13.7500, 10.1977, 13.7500, 10.7500);
    p.lineTo(13.7500, 12.7500);
    p.cubicTo(13.7500, 13.3023, 13.3023, 13.7500, 12.7500, 13.7500);
    p.lineTo(10.7500, 13.7500);
    p.cubicTo(10.1977, 13.7500, 9.7500, 13.3023, 9.7500, 12.7500);
    p.lineTo(9.7500, 10.7500);
    p.cubicTo(9.7500, 10.1977, 10.1977, 9.7500, 10.7500, 9.7500);
    p.close();
    p.moveTo(11.7500, 1.7500);
    p.lineTo(11.7500, 6.7500);
    p.moveTo(9.2500, 4.2500);
    p.lineTo(14.2500, 4.2500);
  return p;
}

Path _fillAppsAddOutlineRegular() {
  final p = Path();
  return p;
}

/// `plugin-pinwheel-outline` — 工具区「插件」面板。
Path _pathPluginPinwheelOutlineRegular() {
  final p = Path();
    p.moveTo(7.8446, 5.0620);
    p.cubicTo(11.6605, 4.9388, 14.7962, 6.1485, 14.8484, 7.7640);
    p.cubicTo(14.8875, 8.9746, 13.1838, 10.0696, 10.7215, 10.5942);
    p.moveTo(5.1274, 8.0773);
    p.cubicTo(5.0042, 4.2614, 6.2139, 1.1257, 7.8294, 1.0735);
    p.cubicTo(9.0400, 1.0344, 10.1350, 2.7381, 10.6596, 5.2004);
    p.moveTo(8.0246, 10.6802);
    p.cubicTo(4.2086, 10.8034, 1.0729, 9.5937, 1.0208, 7.9782);
    p.cubicTo(0.9817, 6.7676, 2.6854, 5.6726, 5.1476, 5.1480);
    p.moveTo(10.7476, 7.8953);
    p.cubicTo(10.8708, 11.7113, 9.6611, 14.8470, 8.0456, 14.8991);
    p.cubicTo(6.8350, 14.9382, 5.7400, 13.2346, 5.2154, 10.7723);
  return p;
}

Path _fillPluginPinwheelOutlineRegular() {
  final p = Path();
  return p;
}

/// `clock-outline` — 工具区「自动化任务」面板。
Path _pathClockOutlineRegular() {
  final p = Path();
    p.moveTo(8.0000, 14.0000);
    p.cubicTo(11.3137, 14.0000, 14.0000, 11.3137, 14.0000, 8.0000);
    p.cubicTo(14.0000, 4.6863, 11.3137, 2.0000, 8.0000, 2.0000);
    p.cubicTo(4.6863, 2.0000, 2.0000, 4.6863, 2.0000, 8.0000);
    p.cubicTo(2.0000, 11.3137, 4.6863, 14.0000, 8.0000, 14.0000);
    p.close();
    p.moveTo(8.0000, 4.3100);
    p.lineTo(8.0000, 8.4600);
    p.lineTo(11.0000, 10.0800);
  return p;
}

Path _fillClockOutlineRegular() {
  final p = Path();
  return p;
}

/// `mnemon-brain` — 工具区「记忆系统」面板。
Path _pathBrainOutlineRegular() {
  final p = Path();
    p.moveTo(8.0000, 3.4000);
    p.cubicTo(8.0000, 2.2000, 7.2000, 1.5000, 6.2000, 1.5000);
    p.cubicTo(5.2000, 1.5000, 4.4000, 2.2000, 4.3000, 3.2000);
    p.cubicTo(2.8000, 3.2000, 1.9000, 4.4000, 2.2000, 5.8000);
    p.cubicTo(0.9000, 6.8000, 1.0000, 8.8000, 2.4000, 9.6000);
    p.cubicTo(2.1000, 11.0000, 3.1000, 12.2000, 4.5000, 12.2000);
    p.cubicTo(4.8000, 14.7000, 8.0000, 14.9000, 8.0000, 12.3000);
    p.cubicTo(8.0000, 14.9000, 11.2000, 14.7000, 11.5000, 12.2000);
    p.cubicTo(12.9000, 12.2000, 13.9000, 11.0000, 13.6000, 9.6000);
    p.cubicTo(15.0000, 8.8000, 15.1000, 6.8000, 13.8000, 5.8000);
    p.cubicTo(14.1000, 4.4000, 13.2000, 3.2000, 11.7000, 3.2000);
    p.cubicTo(11.6000, 2.2000, 10.8000, 1.5000, 9.8000, 1.5000);
    p.cubicTo(8.8000, 1.5000, 8.0000, 2.2000, 8.0000, 3.4000);
    p.close();
    p.moveTo(8.0000, 3.4000);
    p.lineTo(8.0000, 12.3000);
    p.moveTo(4.3000, 3.2000);
    p.cubicTo(4.2000, 4.1000, 4.7000, 4.8000, 5.5000, 5.1000);
    p.moveTo(11.7000, 3.2000);
    p.cubicTo(11.8000, 4.1000, 11.3000, 4.8000, 10.5000, 5.1000);
    p.moveTo(2.4000, 9.6000);
    p.cubicTo(3.2000, 10.0000, 4.4000, 9.7000, 4.8000, 8.8000);
    p.moveTo(13.6000, 9.6000);
    p.cubicTo(12.8000, 10.0000, 11.6000, 9.7000, 11.2000, 8.8000);
    p.moveTo(4.5000, 12.2000);
    p.cubicTo(4.4000, 11.2000, 4.9000, 10.5000, 5.7000, 10.2000);
    p.moveTo(11.5000, 12.2000);
    p.cubicTo(11.6000, 11.2000, 11.1000, 10.5000, 10.3000, 10.2000);
  return p;
}

Path _fillBrainOutlineRegular() {
  final p = Path();
  return p;
}

/// `market-logo` — 工具区「插件市场」面板。
Path _pathMarketLogo() {
  final p = Path();
  return p;
}

Path _fillMarketLogo() {
  final p = Path();
    p.moveTo(2.4900, 3.3600);
    p.lineTo(4.7300, 3.3600);
    p.cubicTo(5.0227, 3.3600, 5.2600, 3.5973, 5.2600, 3.8900);
    p.lineTo(5.2600, 6.1300);
    p.cubicTo(5.2600, 6.4227, 5.0227, 6.6600, 4.7300, 6.6600);
    p.lineTo(2.4900, 6.6600);
    p.cubicTo(2.1973, 6.6600, 1.9600, 6.4227, 1.9600, 6.1300);
    p.lineTo(1.9600, 3.8900);
    p.cubicTo(1.9600, 3.5973, 2.1973, 3.3600, 2.4900, 3.3600);
    p.close();
    p.moveTo(6.2400, 3.3600);
    p.lineTo(8.4800, 3.3600);
    p.cubicTo(8.7727, 3.3600, 9.0100, 3.5973, 9.0100, 3.8900);
    p.lineTo(9.0100, 6.1300);
    p.cubicTo(9.0100, 6.4227, 8.7727, 6.6600, 8.4800, 6.6600);
    p.lineTo(6.2400, 6.6600);
    p.cubicTo(5.9473, 6.6600, 5.7100, 6.4227, 5.7100, 6.1300);
    p.lineTo(5.7100, 3.8900);
    p.cubicTo(5.7100, 3.5973, 5.9473, 3.3600, 6.2400, 3.3600);
    p.close();
    p.moveTo(2.4900, 7.1100);
    p.lineTo(4.7300, 7.1100);
    p.cubicTo(5.0227, 7.1100, 5.2600, 7.3473, 5.2600, 7.6400);
    p.lineTo(5.2600, 9.8800);
    p.cubicTo(5.2600, 10.1727, 5.0227, 10.4100, 4.7300, 10.4100);
    p.lineTo(2.4900, 10.4100);
    p.cubicTo(2.1973, 10.4100, 1.9600, 10.1727, 1.9600, 9.8800);
    p.lineTo(1.9600, 7.6400);
    p.cubicTo(1.9600, 7.3473, 2.1973, 7.1100, 2.4900, 7.1100);
    p.close();
    p.moveTo(6.2400, 7.1100);
    p.lineTo(8.4800, 7.1100);
    p.cubicTo(8.7727, 7.1100, 9.0100, 7.3473, 9.0100, 7.6400);
    p.lineTo(9.0100, 9.8800);
    p.cubicTo(9.0100, 10.1727, 8.7727, 10.4100, 8.4800, 10.4100);
    p.lineTo(6.2400, 10.4100);
    p.cubicTo(5.9473, 10.4100, 5.7100, 10.1727, 5.7100, 9.8800);
    p.lineTo(5.7100, 7.6400);
    p.cubicTo(5.7100, 7.3473, 5.9473, 7.1100, 6.2400, 7.1100);
    p.close();
    p.moveTo(9.9900, 7.1100);
    p.lineTo(12.2300, 7.1100);
    p.cubicTo(12.5227, 7.1100, 12.7600, 7.3473, 12.7600, 7.6400);
    p.lineTo(12.7600, 9.8800);
    p.cubicTo(12.7600, 10.1727, 12.5227, 10.4100, 12.2300, 10.4100);
    p.lineTo(9.9900, 10.4100);
    p.cubicTo(9.6973, 10.4100, 9.4600, 10.1727, 9.4600, 9.8800);
    p.lineTo(9.4600, 7.6400);
    p.cubicTo(9.4600, 7.3473, 9.6973, 7.1100, 9.9900, 7.1100);
    p.close();
    p.moveTo(2.4900, 10.8600);
    p.lineTo(4.7300, 10.8600);
    p.cubicTo(5.0227, 10.8600, 5.2600, 11.0973, 5.2600, 11.3900);
    p.lineTo(5.2600, 13.6300);
    p.cubicTo(5.2600, 13.9227, 5.0227, 14.1600, 4.7300, 14.1600);
    p.lineTo(2.4900, 14.1600);
    p.cubicTo(2.1973, 14.1600, 1.9600, 13.9227, 1.9600, 13.6300);
    p.lineTo(1.9600, 11.3900);
    p.cubicTo(1.9600, 11.0973, 2.1973, 10.8600, 2.4900, 10.8600);
    p.close();
    p.moveTo(6.2400, 10.8600);
    p.lineTo(8.4800, 10.8600);
    p.cubicTo(8.7727, 10.8600, 9.0100, 11.0973, 9.0100, 11.3900);
    p.lineTo(9.0100, 13.6300);
    p.cubicTo(9.0100, 13.9227, 8.7727, 14.1600, 8.4800, 14.1600);
    p.lineTo(6.2400, 14.1600);
    p.cubicTo(5.9473, 14.1600, 5.7100, 13.9227, 5.7100, 13.6300);
    p.lineTo(5.7100, 11.3900);
    p.cubicTo(5.7100, 11.0973, 5.9473, 10.8600, 6.2400, 10.8600);
    p.close();
    p.moveTo(9.9900, 10.8600);
    p.lineTo(12.2300, 10.8600);
    p.cubicTo(12.5227, 10.8600, 12.7600, 11.0973, 12.7600, 11.3900);
    p.lineTo(12.7600, 13.6300);
    p.cubicTo(12.7600, 13.9227, 12.5227, 14.1600, 12.2300, 14.1600);
    p.lineTo(9.9900, 14.1600);
    p.cubicTo(9.6973, 14.1600, 9.4600, 13.9227, 9.4600, 13.6300);
    p.lineTo(9.4600, 11.3900);
    p.cubicTo(9.4600, 11.0973, 9.6973, 10.8600, 9.9900, 10.8600);
    p.close();
    p.moveTo(11.5419, 1.9351);
    p.lineTo(13.7543, 2.2855);
    p.cubicTo(14.0434, 2.3313, 14.2407, 2.6028, 14.1949, 2.8919);
    p.lineTo(13.8445, 5.1043);
    p.cubicTo(13.7987, 5.3934, 13.5272, 5.5907, 13.2381, 5.5449);
    p.lineTo(11.0257, 5.1945);
    p.cubicTo(10.7366, 5.1487, 10.5393, 4.8772, 10.5851, 4.5881);
    p.lineTo(10.9355, 2.3757);
    p.cubicTo(10.9813, 2.0866, 11.2528, 1.8893, 11.5419, 1.9351);
    p.close();
  return p;
}

/// `panel-left-outline` — 收起/展开侧边栏。
Path _pathPanelLeftOutlineRegular() {
  final p = Path();
    p.moveTo(13.5000, 1.5000);
    p.lineTo(2.5000, 1.5000);
    p.cubicTo(1.9477, 1.5000, 1.5000, 1.9477, 1.5000, 2.5000);
    p.lineTo(1.5000, 13.5000);
    p.cubicTo(1.5000, 14.0523, 1.9477, 14.5000, 2.5000, 14.5000);
    p.lineTo(13.5000, 14.5000);
    p.cubicTo(14.0523, 14.5000, 14.5000, 14.0523, 14.5000, 13.5000);
    p.lineTo(14.5000, 2.5000);
    p.cubicTo(14.5000, 1.9477, 14.0523, 1.5000, 13.5000, 1.5000);
    p.close();
    p.moveTo(5.5000, 1.5000);
    p.lineTo(5.5000, 14.5000);
  return p;
}

Path _fillPanelLeftOutlineRegular() {
  final p = Path();
  return p;
}

/// `sliders-two-outline` — 工作区标题行「视图选项」。
Path _pathSlidersTwoOutlineRegular() {
  final p = Path();
    p.moveTo(2.3000, 5.0000);
    p.lineTo(8.1500, 5.0000);
    p.moveTo(12.0500, 5.0000);
    p.lineTo(13.7000, 5.0000);
    p.moveTo(11.4000, 5.0000);
    p.cubicTo(11.4000, 5.8008, 10.7508, 6.4500, 9.9500, 6.4500);
    p.cubicTo(9.1492, 6.4500, 8.5000, 5.8008, 8.5000, 5.0000);
    p.cubicTo(8.5000, 4.1992, 9.1492, 3.5500, 9.9500, 3.5500);
    p.cubicTo(10.7508, 3.5500, 11.4000, 4.1992, 11.4000, 5.0000);
    p.close();
    p.moveTo(2.3000, 11.0000);
    p.lineTo(3.9500, 11.0000);
    p.moveTo(7.8500, 11.0000);
    p.lineTo(13.7000, 11.0000);
    p.moveTo(7.2000, 11.0000);
    p.cubicTo(7.2000, 11.8008, 6.5508, 12.4500, 5.7500, 12.4500);
    p.cubicTo(4.9492, 12.4500, 4.3000, 11.8008, 4.3000, 11.0000);
    p.cubicTo(4.3000, 10.1992, 4.9492, 9.5500, 5.7500, 9.5500);
    p.cubicTo(6.5508, 9.5500, 7.2000, 10.1992, 7.2000, 11.0000);
    p.close();
  return p;
}

Path _fillSlidersTwoOutlineRegular() {
  final p = Path();
  return p;
}

/// `project-add-outline` — 工作区标题行「新建工作区」。
Path _pathProjectAddOutlineRegular() {
  final p = Path();
    p.moveTo(9.7598, 4.5021);
    p.lineTo(14.5509, 4.5021);
    p.moveTo(12.1492, 6.8976);
    p.lineTo(12.1492, 2.1064);
  return p;
}

Path _fillProjectAddOutlineRegular() {
  final p = Path();
    p.moveTo(5.5449, 2.0674);
    p.cubicTo(5.9103, 2.0675, 6.2632, 2.2015, 6.5371, 2.4434);
    p.lineTo(7.9404, 3.6816);
    p.lineTo(7.9404, 4.7998);
    p.cubicTo(7.7146, 4.7411, 7.5037, 4.6314, 7.3262, 4.4746);
    p.lineTo(5.8760, 3.1924);
    p.cubicTo(5.7848, 3.1119, 5.6666, 3.0675, 5.5449, 3.0674);
    p.lineTo(2.9492, 3.0674);
    p.cubicTo(2.6732, 3.0674, 2.4495, 3.2915, 2.4492, 3.5674);
    p.lineTo(2.4492, 12.4326);
    p.cubicTo(2.4493, 12.7087, 2.6731, 12.9326, 2.9492, 12.9326);
    p.lineTo(12.9326, 12.9326);
    p.cubicTo(13.2086, 12.9325, 13.4326, 12.7086, 13.4326, 12.4326);
    p.lineTo(13.4326, 8.5361);
    p.lineTo(14.4326, 8.5361);
    p.lineTo(14.4326, 12.4326);
    p.cubicTo(14.4326, 13.2609, 13.7609, 13.9325, 12.9326, 13.9326);
    p.lineTo(2.9492, 13.9326);
    p.cubicTo(2.1208, 13.9326, 1.4493, 13.2610, 1.4492, 12.4326);
    p.lineTo(1.4492, 3.5674);
    p.cubicTo(1.4495, 2.7392, 2.1209, 2.0674, 2.9492, 2.0674);
    p.lineTo(5.5449, 2.0674);
    p.close();
  return p;
}

/// `folder-close` — 工作区文件夹（收起）。
Path _pathFolderCloseRegular() {
  final p = Path();
    p.moveTo(1.5044, 3.1106);
    p.cubicTo(1.5044, 2.5583, 1.9521, 2.1106, 2.5044, 2.1106);
    p.lineTo(5.4339, 2.1106);
    p.cubicTo(5.6777, 2.1106, 5.9132, 2.1997, 6.0959, 2.3611);
    p.lineTo(7.7165, 3.7927);
    p.cubicTo(7.8992, 3.9541, 8.1347, 4.0432, 8.3785, 4.0432);
    p.lineTo(13.4958, 4.0432);
    p.cubicTo(14.0481, 4.0432, 14.4958, 4.4909, 14.4958, 5.0432);
    p.lineTo(14.4958, 12.8894);
    p.cubicTo(14.4958, 13.4417, 14.0481, 13.8894, 13.4958, 13.8894);
    p.lineTo(2.5044, 13.8894);
    p.cubicTo(1.9521, 13.8894, 1.5044, 13.4417, 1.5044, 12.8894);
    p.lineTo(1.5044, 4.0432);
    p.lineTo(1.5044, 3.1106);
    p.close();
    p.moveTo(3.6350, 7.6661);
    p.lineTo(12.3647, 7.6661);
  return p;
}

Path _fillFolderCloseRegular() {
  final p = Path();
  return p;
}

/// `folder-open` — 工作区文件夹（展开）。
Path _pathFolderOpenRegular() {
  final p = Path();
  return p;
}

Path _fillFolderOpenRegular() {
  final p = Path();
    p.moveTo(13.6491, 6.6945);
    p.cubicTo(14.6346, 6.6945, 15.3522, 7.6289, 15.0983, 8.5812);
    p.lineTo(13.9245, 12.9845);
    p.cubicTo(13.7494, 13.6412, 13.1539, 14.0988, 12.4743, 14.0988);
    p.lineTo(2.3513, 14.0988);
    p.cubicTo(1.3657, 14.0988, 0.6482, 13.1643, 0.9020, 12.2120);
    p.lineTo(2.0759, 7.8077);
    p.cubicTo(2.2510, 7.1513, 2.8457, 6.6945, 3.5251, 6.6945);
    p.lineTo(13.6491, 6.6945);
    p.close();
    p.moveTo(3.5251, 7.6945);
    p.cubicTo(3.2986, 7.6945, 3.1000, 7.8467, 3.0417, 8.0655);
    p.lineTo(1.8679, 12.4698);
    p.cubicTo(1.7834, 12.7872, 2.0229, 13.0988, 2.3513, 13.0988);
    p.lineTo(12.4743, 13.0988);
    p.cubicTo(12.7007, 13.0988, 12.8992, 12.9463, 12.9577, 12.7277);
    p.lineTo(14.1325, 8.3234);
    p.cubicTo(14.2171, 8.0060, 13.9776, 7.6945, 13.6491, 7.6945);
    p.lineTo(3.5251, 7.6945);
    p.close();
    p.moveTo(4.7666, 1.9014);
    p.cubicTo(5.1323, 1.9014, 5.4857, 2.0353, 5.7598, 2.2773);
    p.lineTo(7.2725, 3.6133);
    p.cubicTo(7.3638, 3.6938, 7.4817, 3.7383, 7.6035, 3.7383);
    p.lineTo(12.3994, 3.7383);
    p.cubicTo(13.2276, 3.7384, 13.8993, 4.4101, 13.8994, 5.2383);
    p.lineTo(13.8994, 6.7168);
    p.cubicTo(13.8183, 6.7033, 13.7350, 6.6944, 13.6494, 6.6943);
    p.lineTo(12.8994, 6.6943);
    p.lineTo(12.8994, 5.2383);
    p.cubicTo(12.8993, 4.9623, 12.6754, 4.7384, 12.3994, 4.7383);
    p.lineTo(7.6035, 4.7383);
    p.cubicTo(7.2378, 4.7383, 6.8845, 4.6044, 6.6104, 4.3623);
    p.lineTo(5.0977, 3.0264);
    p.cubicTo(5.0064, 2.9458, 4.8884, 2.9014, 4.7666, 2.9014);
    p.lineTo(2.0498, 2.9014);
    p.cubicTo(1.7737, 2.9014, 1.5498, 3.1252, 1.5498, 3.4014);
    p.lineTo(1.5498, 9.7822);
    p.lineTo(0.9023, 12.2119);
    p.cubicTo(0.6485, 13.1642, 1.3660, 14.0986, 2.3516, 14.0986);
    p.lineTo(2.0498, 14.0986);
    p.cubicTo(1.2214, 14.0986, 0.5498, 13.4270, 0.5498, 12.5986);
    p.lineTo(0.5498, 3.4014);
    p.cubicTo(0.5498, 2.5729, 1.2214, 1.9014, 2.0498, 1.9014);
    p.lineTo(4.7666, 1.9014);
    p.close();
  return p;
}

Path _subtleFolderOpenRegular() {
  final p = Path();
    p.moveTo(2.5591, 7.9368);
    p.cubicTo(2.6758, 7.4991, 3.0723, 7.1945, 3.5254, 7.1945);
    p.lineTo(13.6491, 7.1945);
    p.cubicTo(14.3061, 7.1945, 14.7846, 7.8172, 14.6153, 8.4521);
    p.lineTo(13.4411, 12.8560);
    p.cubicTo(13.3244, 13.2938, 12.9279, 13.5984, 12.4748, 13.5984);
    p.lineTo(2.3511, 13.5984);
    p.cubicTo(1.6941, 13.5984, 1.2156, 12.9756, 1.3849, 12.3407);
    p.lineTo(2.5591, 7.9368);
    p.close();
  return p;
}

/// `triangle-right-fill` — 工作区行展开箭头。
Path _pathTriangleRightFillRegular() {
  final p = Path();
  return p;
}

Path _fillTriangleRightFillRegular() {
  final p = Path();
    p.moveTo(5.5000, 4.5000);
    p.cubicTo(5.5000, 4.4071, 5.5259, 4.3161, 5.5747, 4.2371);
    p.cubicTo(5.6235, 4.1582, 5.6933, 4.0943, 5.7764, 4.0528);
    p.cubicTo(5.8594, 4.0113, 5.9524, 3.9937, 6.0449, 4.0020);
    p.cubicTo(6.1374, 4.0104, 6.2257, 4.0443, 6.3000, 4.1000);
    p.lineTo(10.9670, 7.6000);
    p.cubicTo(11.0291, 7.6466, 11.0795, 7.7070, 11.1142, 7.7764);
    p.cubicTo(11.1489, 7.8458, 11.1670, 7.9224, 11.1670, 8.0000);
    p.cubicTo(11.1670, 8.0776, 11.1489, 8.1542, 11.1142, 8.2236);
    p.cubicTo(11.0795, 8.2930, 11.0291, 8.3534, 10.9670, 8.4000);
    p.lineTo(6.3000, 11.9000);
    p.cubicTo(6.2257, 11.9557, 6.1374, 11.9896, 6.0449, 11.9980);
    p.cubicTo(5.9524, 12.0063, 5.8594, 11.9887, 5.7764, 11.9472);
    p.cubicTo(5.6933, 11.9057, 5.6235, 11.8419, 5.5747, 11.7629);
    p.cubicTo(5.5259, 11.6839, 5.5000, 11.5929, 5.5000, 11.5000);
    p.lineTo(5.5000, 4.5000);
    p.close();
  return p;
}

/// `pin-fill` — 已固定图钉。
Path _pathPinFillRegular() {
  final p = Path();
    p.moveTo(9.9698, 1.7057);
    p.lineTo(13.1554, 3.9363);
    p.lineTo(10.9019, 8.1232);
    p.lineTo(11.5158, 11.6050);
    p.lineTo(10.7192, 12.7427);
    p.lineTo(2.5277, 7.0069);
    p.lineTo(3.3243, 5.8692);
    p.lineTo(6.8061, 5.2553);
    p.lineTo(9.9698, 1.7057);
    p.close();
  return p;
}

Path _fillPinFillRegular() {
  final p = Path();
    p.moveTo(9.9698, 1.7057);
    p.lineTo(13.1554, 3.9363);
    p.lineTo(10.9019, 8.1232);
    p.lineTo(11.5158, 11.6050);
    p.lineTo(10.7192, 12.7427);
    p.lineTo(2.5277, 7.0069);
    p.lineTo(3.3243, 5.8692);
    p.lineTo(6.8061, 5.2553);
    p.lineTo(9.9698, 1.7057);
    p.close();
    p.moveTo(6.0529, 9.4751);
    p.cubicTo(6.2728, 9.1609, 6.7059, 9.0846, 7.0200, 9.3046);
    p.cubicTo(7.3342, 9.5245, 7.4105, 9.9576, 7.1906, 10.2717);
    p.lineTo(3.9859, 14.4708);
    p.lineTo(3.2122, 13.9291);
    p.lineTo(6.0529, 9.4751);
    p.close();
  return p;
}

/// `pin-outline` — 未固定图钉。
Path _pathPinOutlineRegular() {
  final p = Path();
    p.moveTo(9.9698, 1.7057);
    p.lineTo(13.1554, 3.9363);
    p.lineTo(10.9019, 8.1232);
    p.lineTo(11.5158, 11.6050);
    p.lineTo(10.7192, 12.7427);
    p.lineTo(2.5277, 7.0069);
    p.lineTo(3.3243, 5.8692);
    p.lineTo(6.8061, 5.2553);
    p.lineTo(9.9698, 1.7057);
    p.close();
  return p;
}

Path _fillPinOutlineRegular() {
  final p = Path();
    p.moveTo(6.0529, 9.4751);
    p.cubicTo(6.2728, 9.1609, 6.7059, 9.0846, 7.0200, 9.3046);
    p.cubicTo(7.3342, 9.5245, 7.4105, 9.9576, 7.1906, 10.2717);
    p.lineTo(3.9859, 14.4708);
    p.lineTo(3.2122, 13.9291);
    p.lineTo(6.0529, 9.4751);
    p.close();
  return p;
}

/// `archive-outline` — 归档会话。
Path _pathArchiveOutlineRegular() {
  final p = Path();
    p.moveTo(13.5000, 2.5000);
    p.lineTo(2.5000, 2.5000);
    p.cubicTo(1.9477, 2.5000, 1.5000, 2.9477, 1.5000, 3.5000);
    p.lineTo(1.5000, 4.5000);
    p.cubicTo(1.5000, 5.0523, 1.9477, 5.5000, 2.5000, 5.5000);
    p.lineTo(13.5000, 5.5000);
    p.cubicTo(14.0523, 5.5000, 14.5000, 5.0523, 14.5000, 4.5000);
    p.lineTo(14.5000, 3.5000);
    p.cubicTo(14.5000, 2.9477, 14.0523, 2.5000, 13.5000, 2.5000);
    p.close();
    p.moveTo(2.5000, 5.5000);
    p.lineTo(2.5000, 13.5000);
    p.cubicTo(2.5000, 13.7652, 2.6054, 14.0196, 2.7929, 14.2071);
    p.cubicTo(2.9804, 14.3946, 3.2348, 14.5000, 3.5000, 14.5000);
    p.lineTo(12.5000, 14.5000);
    p.cubicTo(12.7652, 14.5000, 13.0196, 14.3946, 13.2071, 14.2071);
    p.cubicTo(13.3946, 14.0196, 13.5000, 13.7652, 13.5000, 13.5000);
    p.lineTo(13.5000, 5.5000);
    p.moveTo(6.5000, 9.5000);
    p.lineTo(9.5000, 9.5000);
  return p;
}

Path _fillArchiveOutlineRegular() {
  final p = Path();
  return p;
}

/// `unarchive-outline` — 取消归档。
Path _pathUnarchiveOutlineRegular() {
  final p = Path();
  // 官方 `fill-rule="evenodd"`：外轮廓与挖空区同在一个 path 内。
    p.moveTo(10.0000, 14.1000);
    p.lineTo(10.0000, 10.1000);
    p.moveTo(7.8500, 12.0500);
    p.lineTo(10.0000, 9.9000);
    p.lineTo(12.1500, 12.0500);
  return p;
}

Path _fillUnarchiveOutlineRegular() {
  // 官方该 path 带 `fill-rule="evenodd"`（外轮廓 + 内挖空），Dart 端必须同样指定。
  final p = Path()..fillType = PathFillType.evenOdd;
    p.moveTo(15.8659, 2.0598);
    p.cubicTo(17.2603, 2.0600, 18.3913, 3.1910, 18.3914, 4.5853);
    p.lineTo(18.3914, 5.4874);
    p.cubicTo(18.3914, 6.0275, 18.2192, 6.5267, 17.9303, 6.9374);
    p.cubicTo(17.9336, 6.9652, 17.9388, 6.9932, 17.9388, 7.0220);
    p.lineTo(17.9388, 12.8884);
    p.cubicTo(17.9388, 13.6345, 17.9395, 14.2379, 17.8996, 14.7254);
    p.cubicTo(17.8642, 15.1593, 17.7936, 15.5499, 17.6373, 15.9141);
    p.lineTo(17.5654, 16.0685);
    p.cubicTo(17.2780, 16.6328, 16.8405, 17.1046, 16.3038, 17.4340);
    p.lineTo(16.0679, 17.5661);
    p.cubicTo(15.6600, 17.7739, 15.2196, 17.8598, 14.7237, 17.9003);
    p.cubicTo(14.2362, 17.9401, 13.6327, 17.9405, 12.8867, 17.9405);
    p.lineTo(7.1112, 17.9405);
    p.cubicTo(6.3651, 17.9405, 5.7617, 17.9401, 5.2742, 17.9003);
    p.cubicTo(4.8405, 17.8649, 4.4495, 17.7952, 4.0854, 17.6391);
    p.lineTo(3.9310, 17.5661);
    p.cubicTo(3.3667, 17.2785, 2.8939, 16.8414, 2.5646, 16.3044);
    p.lineTo(2.4324, 16.0685);
    p.cubicTo(2.2247, 15.6608, 2.1388, 15.2211, 2.0983, 14.7254);
    p.cubicTo(2.0584, 14.2379, 2.0591, 13.6345, 2.0591, 12.8884);
    p.lineTo(2.0591, 7.0220);
    p.cubicTo(2.0591, 6.9928, 2.0642, 6.9645, 2.0676, 6.9363);
    p.cubicTo(1.7793, 6.5259, 1.6086, 6.0269, 1.6086, 5.4874);
    p.lineTo(1.6086, 4.5853);
    p.cubicTo(1.6088, 3.1908, 2.7396, 2.0598, 4.1341, 2.0598);
    p.lineTo(15.8659, 2.0598);
    p.close();
    p.moveTo(16.4984, 7.9294);
    p.cubicTo(16.2960, 7.9817, 16.0847, 8.0129, 15.8659, 8.0129);
    p.lineTo(4.1341, 8.0129);
    p.cubicTo(3.9148, 8.0129, 3.7025, 7.9819, 3.4996, 7.9294);
    p.lineTo(3.4996, 12.8884);
    p.cubicTo(3.4996, 13.6582, 3.5005, 14.1927, 3.5345, 14.6080);
    p.cubicTo(3.5677, 15.0146, 3.6292, 15.2440, 3.7163, 15.4150);
    p.lineTo(3.7925, 15.5514);
    p.cubicTo(3.9834, 15.8627, 4.2575, 16.1165, 4.5846, 16.2833);
    p.lineTo(4.7253, 16.3435);
    p.cubicTo(4.8810, 16.3993, 5.0864, 16.4402, 5.3916, 16.4651);
    p.cubicTo(5.8068, 16.4991, 6.3414, 16.5001, 7.1112, 16.5001);
    p.lineTo(12.8867, 16.5001);
    p.cubicTo(13.6564, 16.5001, 14.1911, 16.4990, 14.6063, 16.4651);
    p.cubicTo(15.0128, 16.4320, 15.2423, 16.3703, 15.4133, 16.2833);
    p.lineTo(15.5508, 16.2061);
    p.cubicTo(15.8618, 16.0152, 16.1160, 15.7419, 16.2827, 15.4150);
    p.lineTo(16.3429, 15.2732);
    p.cubicTo(16.3985, 15.1177, 16.4396, 14.9128, 16.4645, 14.6080);
    p.cubicTo(16.4985, 14.1927, 16.4984, 13.6583, 16.4984, 12.8884);
    p.lineTo(16.4984, 7.9294);
    p.close();
    p.moveTo(4.1341, 3.5002);
    p.cubicTo(3.5351, 3.5002, 3.0492, 3.9863, 3.0490, 4.5853);
    p.lineTo(3.0490, 5.4874);
    p.cubicTo(3.0490, 6.0865, 3.5350, 6.5725, 4.1341, 6.5725);
    p.lineTo(15.8659, 6.5725);
    p.cubicTo(16.4648, 6.5723, 16.9510, 6.0864, 16.9510, 5.4874);
    p.lineTo(16.9510, 4.5853);
    p.cubicTo(16.9509, 3.9864, 16.4647, 3.5004, 15.8659, 3.5002);
    p.lineTo(4.1341, 3.5002);
    p.close();
  return p;
}

/// `archive-check-outline` — 「仅显示已归档」。
Path _pathArchiveCheckOutlineRegular() {
  final p = Path();
    p.moveTo(3.0000, 2.1000);
    p.lineTo(13.0000, 2.1000);
    p.cubicTo(13.6075, 2.1000, 14.1000, 2.5925, 14.1000, 3.2000);
    p.lineTo(14.1000, 4.4000);
    p.cubicTo(14.1000, 5.0075, 13.6075, 5.5000, 13.0000, 5.5000);
    p.lineTo(3.0000, 5.5000);
    p.cubicTo(2.3925, 5.5000, 1.9000, 5.0075, 1.9000, 4.4000);
    p.lineTo(1.9000, 3.2000);
    p.cubicTo(1.9000, 2.5925, 2.3925, 2.1000, 3.0000, 2.1000);
    p.close();
    p.moveTo(2.9500, 5.7000);
    p.lineTo(2.9500, 10.5000);
    p.cubicTo(2.9500, 12.1016, 4.2484, 13.4000, 5.8500, 13.4000);
    p.lineTo(10.1500, 13.4000);
    p.cubicTo(11.7516, 13.4000, 13.0500, 12.1016, 13.0500, 10.5000);
    p.lineTo(13.0500, 5.7000);
    p.moveTo(6.0000, 9.3500);
    p.lineTo(7.4000, 10.7500);
    p.lineTo(10.0000, 8.1500);
  return p;
}

Path _fillArchiveCheckOutlineRegular() {
  final p = Path();
  return p;
}

/// `queue-outline` — 「显示已归档」。
Path _pathQueueOutlineRegular() {
  final p = Path();
    p.moveTo(5.0000, 6.7500);
    p.lineTo(11.0000, 6.7500);
    p.moveTo(5.0000, 9.0000);
    p.lineTo(8.0000, 9.0000);
    p.moveTo(2.3707, 11.2497);
    p.cubicTo(1.5872, 9.8925, 1.3204, 8.2980, 1.6195, 6.7597);
    p.cubicTo(1.9185, 5.2214, 2.7632, 3.8429, 3.9980, 2.8781);
    p.cubicTo(5.2329, 1.9132, 6.7747, 1.4270, 8.3396, 1.5089);
    p.cubicTo(9.9046, 1.5908, 11.3873, 2.2353, 12.5147, 3.3237);
    p.cubicTo(13.6422, 4.4123, 14.3384, 5.8717, 14.4751, 7.4330);
    p.cubicTo(14.6118, 8.9944, 14.1797, 10.5525, 13.2585, 11.8205);
    p.cubicTo(12.3372, 13.0885, 10.9889, 13.9809, 9.4617, 14.3334);
    p.cubicTo(8.1867, 14.6277, 6.8587, 14.5290, 5.6496, 14.0601);
    p.cubicTo(5.1710, 13.8745, 4.7694, 13.4929, 4.2651, 13.3963);
    p.cubicTo(3.6739, 13.2832, 2.9523, 13.5595, 2.0377, 14.3334);
  return p;
}

Path _fillQueueOutlineRegular() {
  final p = Path();
  return p;
}

/// `flat-list-outline` — 按平铺分组。
Path _pathFlatListOutlineRegular() {
  final p = Path();
    p.moveTo(6.0000, 3.5000);
    p.lineTo(13.5000, 3.5000);
    p.moveTo(6.0000, 8.0000);
    p.lineTo(13.5000, 8.0000);
    p.moveTo(6.0000, 12.5000);
    p.lineTo(13.5000, 12.5000);
    p.moveTo(2.6000, 3.5000);
    p.lineTo(2.6100, 3.5000);
    p.moveTo(2.6000, 8.0000);
    p.lineTo(2.6100, 8.0000);
    p.moveTo(2.6000, 12.5000);
    p.lineTo(2.6100, 12.5000);
  return p;
}

Path _fillFlatListOutlineRegular() {
  final p = Path();
  return p;
}

/// `workspace-tree-outline` — 按工作区分组。
Path _pathWorkspaceTreeOutlineRegular() {
  final p = Path();
    p.moveTo(14.0000, 12.0500);
    p.cubicTo(14.0000, 12.8500, 13.3500, 13.5000, 12.5400, 13.5000);
    p.lineTo(3.4600, 13.5000);
    p.cubicTo(2.6500, 13.5000, 2.0000, 12.8500, 2.0000, 12.0500);
    p.lineTo(2.0000, 3.9500);
    p.cubicTo(2.0000, 3.1500, 2.6500, 2.5000, 3.4600, 2.5000);
    p.lineTo(5.8600, 2.5000);
    p.cubicTo(6.3500, 2.5000, 6.8000, 2.7400, 7.0700, 3.1500);
    p.lineTo(7.5700, 3.8800);
    p.cubicTo(7.8400, 4.2800, 8.3000, 4.5300, 8.7800, 4.5300);
    p.lineTo(12.5400, 4.5300);
    p.cubicTo(13.3400, 4.5300, 14.0000, 5.1800, 14.0000, 5.9800);
    p.lineTo(14.0000, 12.0000);
    p.close();
    p.moveTo(8.7000, 8.1000);
    p.lineTo(8.7000, 11.1000);
    p.moveTo(11.2000, 8.1000);
    p.lineTo(11.2000, 11.1000);
  return p;
}

Path _fillWorkspaceTreeOutlineRegular() {
  final p = Path();
  return p;
}

/// `chevrons-up-down-outline` — 手动排序。
Path _pathChevronsUpDownOutlineRegular() {
  final p = Path();
    p.moveTo(5.1000, 6.0000);
    p.lineTo(8.0000, 3.1000);
    p.lineTo(10.9000, 6.0000);
    p.moveTo(5.1000, 10.0000);
    p.lineTo(8.0000, 12.9000);
    p.lineTo(10.9000, 10.0000);
  return p;
}

Path _fillChevronsUpDownOutlineRegular() {
  final p = Path();
  return p;
}

/// `close-fill` — 清除搜索。
Path _pathCloseFillRegular() {
  final p = Path();
    p.moveTo(3.5000, 3.5000);
    p.lineTo(12.5000, 12.5000);
    p.moveTo(12.5000, 3.5000);
    p.lineTo(3.5000, 12.5000);
  return p;
}

Path _fillCloseFillRegular() {
  final p = Path();
  return p;
}

/// `skill-outline` — 记忆系统「技能」面板。
Path _pathSkillOutlineRegular() {
  final p = Path();
    p.moveTo(4.5779, 5.7712);
    p.lineTo(10.7029, 5.7712);
    p.moveTo(4.5779, 8.8982);
    p.lineTo(7.9188, 8.8982);
    p.moveTo(12.0051, 15.1056);
    p.cubicTo(12.0051, 13.6395, 10.8166, 12.4510, 9.3506, 12.4510);
    p.cubicTo(10.8166, 12.4510, 12.0051, 11.2626, 12.0051, 9.7965);
    p.cubicTo(12.0051, 11.2626, 13.1936, 12.4510, 14.6597, 12.4510);
    p.cubicTo(13.1936, 12.4510, 12.0051, 13.6395, 12.0051, 15.1056);
    p.close();
  return p;
}

Path _fillSkillOutlineRegular() {
  final p = Path();
    p.moveTo(12.1404, 1.1945);
    p.cubicTo(12.9442, 1.1945, 13.6404, 1.8200, 13.6404, 2.6446);
    p.lineTo(13.6404, 8.8986);
    p.lineTo(12.6404, 8.8986);
    p.lineTo(12.6404, 2.6446);
    p.cubicTo(12.6404, 2.4202, 12.4411, 2.1945, 12.1404, 2.1945);
    p.lineTo(3.1404, 2.1945);
    p.cubicTo(2.8397, 2.1945, 2.6404, 2.4202, 2.6404, 2.6446);
    p.lineTo(2.6404, 13.0929);
    p.cubicTo(2.6408, 13.3172, 2.8400, 13.5421, 3.1404, 13.5421);
    p.lineTo(8.8816, 13.5421);
    p.lineTo(8.8816, 14.5421);
    p.lineTo(3.1404, 14.5421);
    p.cubicTo(2.3367, 14.5421, 1.6408, 13.9172, 1.6404, 13.0929);
    p.lineTo(1.6404, 2.6446);
    p.cubicTo(1.6404, 1.8200, 2.3365, 1.1945, 3.1404, 1.1945);
    p.lineTo(12.1404, 1.1945);
    p.close();
  return p;
}

/// `play-outline` — 恢复自动化任务。
Path _pathPlayOutlineRegular() {
  final p = Path();
    p.moveTo(8.0000, 14.5000);
    p.cubicTo(11.5899, 14.5000, 14.5000, 11.5899, 14.5000, 8.0000);
    p.cubicTo(14.5000, 4.4101, 11.5899, 1.5000, 8.0000, 1.5000);
    p.cubicTo(4.4101, 1.5000, 1.5000, 4.4101, 1.5000, 8.0000);
    p.cubicTo(1.5000, 11.5899, 4.4101, 14.5000, 8.0000, 14.5000);
    p.close();
    p.moveTo(10.3329, 7.9135);
    p.cubicTo(10.3996, 7.9520, 10.3996, 8.0482, 10.3329, 8.0867);
    p.lineTo(6.7830, 10.1362);
    p.cubicTo(6.7164, 10.1747, 6.6330, 10.1266, 6.6330, 10.0496);
    p.lineTo(6.6330, 5.9505);
    p.cubicTo(6.6330, 5.8736, 6.7164, 5.8255, 6.7830, 5.8639);
    p.lineTo(10.3329, 7.9135);
    p.close();
  return p;
}

Path _fillPlayOutlineRegular() {
  final p = Path();
  return p;
}

/// `pause-outline` — 暂停自动化任务。
Path _pathPauseOutlineRegular() {
  final p = Path();
    p.moveTo(8.0000, 14.5000);
    p.cubicTo(11.5899, 14.5000, 14.5000, 11.5899, 14.5000, 8.0000);
    p.cubicTo(14.5000, 4.4101, 11.5899, 1.5000, 8.0000, 1.5000);
    p.cubicTo(4.4101, 1.5000, 1.5000, 4.4101, 1.5000, 8.0000);
    p.cubicTo(1.5000, 11.5899, 4.4101, 14.5000, 8.0000, 14.5000);
    p.close();
    p.moveTo(6.5000, 5.0000);
    p.lineTo(6.5000, 11.0000);
    p.moveTo(9.5000, 5.0000);
    p.lineTo(9.5000, 11.0000);
  return p;
}

Path _fillPauseOutlineRegular() {
  final p = Path();
  return p;
}

/// `archive-off-outline` — 「隐藏已归档」。
///
/// 官方用 `<mask>` 把一条 `stroke-width="4"` 的斜线从「归档箱」描边上擦掉，
/// 再把斜线本体画在遮罩之外。这里拆成：被遮住的描边（本函数）、擦除中心线
/// （`_eraserArchiveOffOutlineRegular`）、遮罩之上的斜线（同一条中心线）。
Path _pathArchiveOffOutlineRegular() {
  final p = Path();
    p.moveTo(3.0000, 2.1000);
    p.lineTo(13.0000, 2.1000);
    p.cubicTo(13.6075, 2.1000, 14.1000, 2.5925, 14.1000, 3.2000);
    p.lineTo(14.1000, 4.4000);
    p.cubicTo(14.1000, 5.0075, 13.6075, 5.5000, 13.0000, 5.5000);
    p.lineTo(3.0000, 5.5000);
    p.cubicTo(2.3925, 5.5000, 1.9000, 5.0075, 1.9000, 4.4000);
    p.lineTo(1.9000, 3.2000);
    p.cubicTo(1.9000, 2.5925, 2.3925, 2.1000, 3.0000, 2.1000);
    p.close();
    p.moveTo(2.9500, 5.7000);
    p.lineTo(2.9500, 10.5000);
    p.cubicTo(2.9500, 12.1016, 4.2484, 13.4000, 5.8500, 13.4000);
    p.lineTo(10.1500, 13.4000);
    p.cubicTo(11.7516, 13.4000, 13.0500, 12.1016, 13.0500, 10.5000);
    p.lineTo(13.0500, 5.7000);
  return p;
}

Path _fillArchiveOffOutlineRegular() {
  final p = Path();
  return p;
}

/// 官方 mask 里的擦除中心线（`m2.2 1.3 11.6 12.8`，mask 内 `stroke-width=4`）。
Path _eraserArchiveOffOutlineRegular() {
  final p = Path();
    p.moveTo(2.2000, 1.3000);
    p.lineTo(13.8000, 14.1000);
  return p;
}

/// 遮罩之上重画的斜线本体（官方 `stroke-width=1`，圆头）。
Path _overlayArchiveOffOutlineRegular() {
  final p = Path();
    p.moveTo(2.2000, 1.3000);
    p.lineTo(13.8000, 14.1000);
  return p;
}

/// 全部已提取图标。字段名即语义名，可直接 `DswIcons.settings`。
abstract final class DswIcons {
  // 常量几何令牌，与官方 primitives 导出一致。

  /// 官方 `ICON_REGULAR_STROKE`：常规线宽 1。
  static const double strokeRegular = 1;

  /// 官方 `ICON_MEDIUM_STROKE`：中等线宽 1.3（选中/强调）。
  static const double strokeMedium = 1.3;

  /// 官方图标默认画布尺寸 16。
  static const double defaultSize = 16;

  /// 设置（`settings-outline`，viewBox 16）。
  static const DswIconData settings = DswIconData(
    name: 'settings',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathSettings,
    filledPath: _fillSettings,
  );

  /// 搜索（`search-outline`，viewBox 16）。
  static const DswIconData search = DswIconData(
    name: 'search',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathSearch,
    filledPath: _fillSearch,
  );

  /// 新建会话（`new-chat-outline`，viewBox 16）。
  static const DswIconData newChat = DswIconData(
    name: 'newChat',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathNewChat,
    filledPath: _fillNewChat,
  );

  /// 添加（`plus-outline`，viewBox 16）。
  static const DswIconData plus = DswIconData(
    name: 'plus',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathPlus,
    filledPath: _fillPlus,
  );

  /// 关闭（`close-outline`，viewBox 16）。
  static const DswIconData close = DswIconData(
    name: 'close',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathClose,
    filledPath: _fillClose,
  );

  /// 返回 / 收起（左箭头）（`chevron-left-outline`，viewBox 16）。
  static const DswIconData chevronLeft = DswIconData(
    name: 'chevronLeft',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathChevronLeft,
    filledPath: _fillChevronLeft,
  );

  /// 展开（右箭头）（`chevron-right-outline`，viewBox 16）。
  static const DswIconData chevronRight = DswIconData(
    name: 'chevronRight',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathChevronRight,
    filledPath: _fillChevronRight,
  );

  /// 展开（下箭头）（`chevron-down-outline`，viewBox 16）。
  static const DswIconData chevronDown = DswIconData(
    name: 'chevronDown',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathChevronDown,
    filledPath: _fillChevronDown,
  );

  /// 折叠（上箭头）（`chevron-up-outline`，viewBox 16）。
  static const DswIconData chevronUp = DswIconData(
    name: 'chevronUp',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathChevronUp,
    filledPath: _fillChevronUp,
  );

  /// 更多（`ellipsis-outline`，viewBox 16）。
  static const DswIconData more = DswIconData(
    name: 'more',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathMore,
    filledPath: _fillMore,
  );

  /// 检查 / 勾选（`check-outline`，viewBox 16）。
  static const DswIconData check = DswIconData(
    name: 'check',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathCheck,
    filledPath: _fillCheck,
  );

  /// 账号（`user-outline`，viewBox 16）。
  static const DswIconData account = DswIconData(
    name: 'account',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathAccount,
    filledPath: _fillAccount,
  );

  /// 模型（`layers-outline`，viewBox 16）。
  static const DswIconData model = DswIconData(
    name: 'model',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
    strokedPath: _pathModel,
    filledPath: _fillModel,
  );

  /// 插件（`cordis-plugin-outline`，viewBox 16）。
  static const DswIconData plugins = DswIconData(
    name: 'plugins',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathPlugins,
    filledPath: _fillPlugins,
  );

  /// API / 密钥（`api-outline`，viewBox 16）。
  static const DswIconData api = DswIconData(
    name: 'api',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathApi,
    filledPath: _fillApi,
  );

  /// 删除（`trash-outline`，viewBox 16）。
  static const DswIconData delete = DswIconData(
    name: 'delete',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathDelete,
    filledPath: _fillDelete,
  );

  /// 编辑（`edit-outline`，viewBox 16）。
  static const DswIconData edit = DswIconData(
    name: 'edit',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathEdit,
    filledPath: _fillEdit,
  );

  /// 外部链接（`right-up-outline`，viewBox 16）。
  static const DswIconData externalLink = DswIconData(
    name: 'externalLink',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathExternalLink,
    filledPath: _fillExternalLink,
  );

  /// 太阳 / 浅色主题（`light-outline`，viewBox 16）。
  static const DswIconData light = DswIconData(
    name: 'light',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathLight,
    filledPath: _fillLight,
  );

  /// 月亮 / 深色主题（`dark-outline`，viewBox 16）。
  static const DswIconData dark = DswIconData(
    name: 'dark',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathDark,
    filledPath: _fillDark,
  );

  /// 刷新（`refresh-outline`，viewBox 16）。
  static const DswIconData refresh = DswIconData(
    name: 'refresh',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathRefresh,
    filledPath: _fillRefresh,
  );

  /// 复制（`copy-outline`，viewBox 16）。
  static const DswIconData copy = DswIconData(
    name: 'copy',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathCopy,
    filledPath: _fillCopy,
  );

  /// 信息（`info-outline`，viewBox 14）。
  static const DswIconData info = DswIconData(
    name: 'info',
    viewBox: 14,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathInfo,
    filledPath: _fillInfo,
  );

  /// 警告（`warning-outline`，viewBox 16）。
  static const DswIconData warning = DswIconData(
    name: 'warning',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathWarning,
    filledPath: _fillWarning,
  );

  /// 发送（`paper-plane-outline`，viewBox 16）。
  static const DswIconData send = DswIconData(
    name: 'send',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathSend,
    filledPath: _fillSend,
  );

  /// 隐藏已归档（官方 `IconArchiveOffOutlineRegular`）。
  static const DswIconData archiveOffOutlineRegular = DswIconData(
    name: 'archiveOffOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
    strokedPath: _pathArchiveOffOutlineRegular,
    filledPath: _fillArchiveOffOutlineRegular,
    eraserPath: _eraserArchiveOffOutlineRegular,
    eraserStrokeWidth: 4,
    overlayStrokedPath: _overlayArchiveOffOutlineRegular,
  );

  // ── 官方 web 侧边栏实际引用到的图标（组件名 → Dart 常量名逐字对应）────────────────

  /// 工具区「更多」入口（`PanelMoreMenu`）（官方 `IconAppsAddOutlineRegular`）。
  static const DswIconData appsAddOutlineRegular = DswIconData(
    name: 'appsAddOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathAppsAddOutlineRegular,
    filledPath: _fillAppsAddOutlineRegular,
  );

  /// 工具区「插件」面板（官方 `IconPluginPinwheelOutlineRegular`）。
  static const DswIconData pluginPinwheelOutlineRegular = DswIconData(
    name: 'pluginPinwheelOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathPluginPinwheelOutlineRegular,
    filledPath: _fillPluginPinwheelOutlineRegular,
  );

  /// 工具区「自动化任务」面板（官方 `IconClockOutlineRegular`）。
  static const DswIconData clockOutlineRegular = DswIconData(
    name: 'clockOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathClockOutlineRegular,
    filledPath: _fillClockOutlineRegular,
  );

  /// 工具区「记忆系统」面板（官方 `IconBrainOutlineRegular`）。
  static const DswIconData brainOutlineRegular = DswIconData(
    name: 'brainOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
    strokedPath: _pathBrainOutlineRegular,
    filledPath: _fillBrainOutlineRegular,
  );

  /// 工具区「插件市场」面板（官方 `IconMarketLogo`）。
  static const DswIconData marketLogo = DswIconData(
    name: 'marketLogo',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathMarketLogo,
    filledPath: _fillMarketLogo,
  );

  /// 收起/展开侧边栏（官方 `IconPanelLeftOutlineRegular`）。
  static const DswIconData panelLeftOutlineRegular = DswIconData(
    name: 'panelLeftOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathPanelLeftOutlineRegular,
    filledPath: _fillPanelLeftOutlineRegular,
  );

  /// 新会话（官方 medium 变体，几何同 regular，仅线宽 1.3）（官方 `IconNewChatOutlineMedium`）。
  static const DswIconData newChatOutlineMedium = DswIconData(
    name: 'newChatOutlineMedium',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathNewChat,
    filledPath: _fillNewChat,
  );

  /// 设置（官方 medium 变体，几何同 regular，仅线宽 1.3）（官方 `IconSettingsOutlineMedium`）。
  static const DswIconData settingsOutlineMedium = DswIconData(
    name: 'settingsOutlineMedium',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathSettings,
    filledPath: _fillSettings,
  );

  /// 账号头像占位（未登录/无头像）（官方 `IconUserOutlineMedium`）。
  static const DswIconData userOutlineMedium = DswIconData(
    name: 'userOutlineMedium',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathAccount,
    filledPath: _fillAccount,
  );

  /// 账号区「更多」横向省略号（medium）（官方 `IconEllipsisOutlineMedium`）。
  static const DswIconData ellipsisOutlineMedium = DswIconData(
    name: 'ellipsisOutlineMedium',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathMore,
    filledPath: _fillMore,
  );

  /// 工作区标题行「视图选项」（官方 `IconSlidersTwoOutlineRegular`）。
  static const DswIconData slidersTwoOutlineRegular = DswIconData(
    name: 'slidersTwoOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.miter,
    strokedPath: _pathSlidersTwoOutlineRegular,
    filledPath: _fillSlidersTwoOutlineRegular,
  );

  /// 工作区标题行「新建工作区」（官方 `IconProjectAddOutlineRegular`）。
  static const DswIconData projectAddOutlineRegular = DswIconData(
    name: 'projectAddOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathProjectAddOutlineRegular,
    filledPath: _fillProjectAddOutlineRegular,
  );

  /// 工作区文件夹（收起）（官方 `IconFolderCloseRegular`）。
  static const DswIconData folderCloseRegular = DswIconData(
    name: 'folderCloseRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathFolderCloseRegular,
    filledPath: _fillFolderCloseRegular,
  );

  /// 工作区文件夹（展开）（官方 `IconFolderOpenRegular`）。
  static const DswIconData folderOpenRegular = DswIconData(
    name: 'folderOpenRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathFolderOpenRegular,
    filledPath: _fillFolderOpenRegular,
    subtlePath: _subtleFolderOpenRegular,
    subtleOpacity: 0.16,
  );

  /// 工作区行展开箭头（官方 `IconTriangleRightFillRegular`）。
  static const DswIconData triangleRightFillRegular = DswIconData(
    name: 'triangleRightFillRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathTriangleRightFillRegular,
    filledPath: _fillTriangleRightFillRegular,
  );

  /// 已固定图钉（官方 `IconPinFillRegular`）。
  static const DswIconData pinFillRegular = DswIconData(
    name: 'pinFillRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.round,
    strokedPath: _pathPinFillRegular,
    filledPath: _fillPinFillRegular,
  );

  /// 未固定图钉（官方 `IconPinOutlineRegular`）。
  static const DswIconData pinOutlineRegular = DswIconData(
    name: 'pinOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.round,
    strokedPath: _pathPinOutlineRegular,
    filledPath: _fillPinOutlineRegular,
  );

  /// 归档会话（官方 `IconArchiveOutlineRegular`）。
  static const DswIconData archiveOutlineRegular = DswIconData(
    name: 'archiveOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathArchiveOutlineRegular,
    filledPath: _fillArchiveOutlineRegular,
  );

  /// 取消归档（官方 `IconUnarchiveOutlineRegular`）。
  static const DswIconData unarchiveOutlineRegular = DswIconData(
    name: 'unarchiveOutlineRegular',
    viewBox: 20,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
    strokedPath: _pathUnarchiveOutlineRegular,
    filledPath: _fillUnarchiveOutlineRegular,
  );

  /// 「仅显示已归档」（官方 `IconArchiveCheckOutlineRegular`）。
  static const DswIconData archiveCheckOutlineRegular = DswIconData(
    name: 'archiveCheckOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
    strokedPath: _pathArchiveCheckOutlineRegular,
    filledPath: _fillArchiveCheckOutlineRegular,
  );

  /// 「显示已归档」（官方 `IconQueueOutlineRegular`）。
  static const DswIconData queueOutlineRegular = DswIconData(
    name: 'queueOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathQueueOutlineRegular,
    filledPath: _fillQueueOutlineRegular,
  );

  /// 按平铺分组（官方 `IconFlatListOutlineRegular`）。
  static const DswIconData flatListOutlineRegular = DswIconData(
    name: 'flatListOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.miter,
    strokedPath: _pathFlatListOutlineRegular,
    filledPath: _fillFlatListOutlineRegular,
  );

  /// 按工作区分组（官方 `IconWorkspaceTreeOutlineRegular`）。
  static const DswIconData workspaceTreeOutlineRegular = DswIconData(
    name: 'workspaceTreeOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
    strokedPath: _pathWorkspaceTreeOutlineRegular,
    filledPath: _fillWorkspaceTreeOutlineRegular,
  );

  /// 手动排序（官方 `IconChevronsUpDownOutlineRegular`）。
  static const DswIconData chevronsUpDownOutlineRegular = DswIconData(
    name: 'chevronsUpDownOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.round,
    join: StrokeJoin.round,
    strokedPath: _pathChevronsUpDownOutlineRegular,
    filledPath: _fillChevronsUpDownOutlineRegular,
  );

  /// 清除搜索（官方 `IconCloseFillRegular`）。
  static const DswIconData closeFillRegular = DswIconData(
    name: 'closeFillRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathCloseFillRegular,
    filledPath: _fillCloseFillRegular,
  );

  /// 记忆系统「技能」面板（官方 `IconSkillOutlineRegular`）。
  static const DswIconData skillOutlineRegular = DswIconData(
    name: 'skillOutlineRegular',
    viewBox: 17,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathSkillOutlineRegular,
    filledPath: _fillSkillOutlineRegular,
  );

  /// 恢复自动化任务（官方 `IconPlayOutlineRegular`）。
  static const DswIconData playOutlineRegular = DswIconData(
    name: 'playOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathPlayOutlineRegular,
    filledPath: _fillPlayOutlineRegular,
  );

  /// 暂停自动化任务（官方 `IconPauseOutlineRegular`）。
  static const DswIconData pauseOutlineRegular = DswIconData(
    name: 'pauseOutlineRegular',
    viewBox: 16,
    cap: StrokeCap.butt,
    join: StrokeJoin.miter,
    strokedPath: _pathPauseOutlineRegular,
    filledPath: _fillPauseOutlineRegular,
  );

  /// 名字 → 图标，便于按数据驱动渲染（例如设置项列表）。
  static const Map<String, DswIconData> all = <String, DswIconData>{
    'settings': settings,
    'search': search,
    'newChat': newChat,
    'plus': plus,
    'close': close,
    'chevronLeft': chevronLeft,
    'chevronRight': chevronRight,
    'chevronDown': chevronDown,
    'chevronUp': chevronUp,
    'more': more,
    'check': check,
    'account': account,
    'model': model,
    'plugins': plugins,
    'api': api,
    'delete': delete,
    'edit': edit,
    'externalLink': externalLink,
    'light': light,
    'dark': dark,
    'refresh': refresh,
    'copy': copy,
    'info': info,
    'warning': warning,
    'send': send,
    'appsAddOutlineRegular': appsAddOutlineRegular,
    'pluginPinwheelOutlineRegular': pluginPinwheelOutlineRegular,
    'clockOutlineRegular': clockOutlineRegular,
    'brainOutlineRegular': brainOutlineRegular,
    'marketLogo': marketLogo,
    'panelLeftOutlineRegular': panelLeftOutlineRegular,
    'newChatOutlineMedium': newChatOutlineMedium,
    'settingsOutlineMedium': settingsOutlineMedium,
    'userOutlineMedium': userOutlineMedium,
    'ellipsisOutlineMedium': ellipsisOutlineMedium,
    'slidersTwoOutlineRegular': slidersTwoOutlineRegular,
    'projectAddOutlineRegular': projectAddOutlineRegular,
    'folderCloseRegular': folderCloseRegular,
    'folderOpenRegular': folderOpenRegular,
    'triangleRightFillRegular': triangleRightFillRegular,
    'pinFillRegular': pinFillRegular,
    'pinOutlineRegular': pinOutlineRegular,
    'archiveOutlineRegular': archiveOutlineRegular,
    'unarchiveOutlineRegular': unarchiveOutlineRegular,
    'archiveCheckOutlineRegular': archiveCheckOutlineRegular,
    'queueOutlineRegular': queueOutlineRegular,
    'flatListOutlineRegular': flatListOutlineRegular,
    'workspaceTreeOutlineRegular': workspaceTreeOutlineRegular,
    'chevronsUpDownOutlineRegular': chevronsUpDownOutlineRegular,
    'closeFillRegular': closeFillRegular,
    'skillOutlineRegular': skillOutlineRegular,
    'playOutlineRegular': playOutlineRegular,
    'pauseOutlineRegular': pauseOutlineRegular,
    'archiveOffOutlineRegular': archiveOffOutlineRegular,
  };
}

/// 一个按 DSH 规格绘制的图标。
///
/// 与官方 `<use href="#dsw-icon-*">` 等价：给定尺寸与颜色，按原始画布等比缩放，
/// 用 [strokeWidth] 描边（默认 [DswIcons.strokeRegular]，强调态可用
/// [DswIcons.strokeMedium]）。
class DswIcon extends StatelessWidget {
  const DswIcon(
    this.data, {
    super.key,
    this.size = DswIcons.defaultSize,
    this.color,
    this.strokeWidth = DswIcons.strokeRegular,
  });

  /// 图标数据，取自 [DswIcons]。
  final DswIconData data;

  /// 绘制边长（官方 16，列表里常用 20）。
  final double size;

  /// 线色；为空时取 [IconTheme] 的 color，再退回主题的 onSurface。
  final Color? color;

  /// 线宽，单位是**画布单位**（与官方 SVG 的 `stroke-width` 同义）。
  /// 官方 1（regular）/ 1.3（medium）；随 [size] 一起等比缩放，和官方
  /// `size=20` 时描边同样变粗的行为一致。
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final Color resolved =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: DswIconPainter(
          data: data,
          color: resolved,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

/// [DswIcon] 的画笔：把 16×16 画布等比缩放到组件尺寸后描边/填充。
class DswIconPainter extends CustomPainter {
  const DswIconPainter({
    required this.data,
    required this.color,
    required this.strokeWidth,
  });

  final DswIconData data;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final double scale = size.shortestSide / data.viewBox;
    canvas.save();
    canvas.scale(scale);
    final Path Function()? eraser = data.eraserPath;
    final Path Function()? overlay = data.overlayStrokedPath;
    // 需要「挖空」时开一个图层：图层内先画被遮住的形状，再用 clear 擦掉，
    // 最后画压在遮罩之上的部分。
    if (eraser != null) {
      canvas.saveLayer(Offset.zero & Size(data.viewBox, data.viewBox), Paint());
    }
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = data.cap
      ..strokeJoin = data.join
      ..isAntiAlias = true;
    final Path stroked = data.strokedPath();
    if (stroked.getBounds().isEmpty == false) canvas.drawPath(stroked, stroke);

    final Path filled = data.filledPath();
    final bool filledValid = filled.getBounds().isEmpty == false;
    if (filledValid && eraser == null) {
      canvas.drawPath(filled, Paint()..color = color..isAntiAlias = true);
    }

    if (eraser != null) {
      final Path cut = eraser();
      if (cut.getBounds().isEmpty == false) {
        canvas.drawPath(
          cut,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = color
            ..strokeWidth = data.eraserStrokeWidth
            ..strokeCap = data.cap
            ..strokeJoin = data.join
            ..blendMode = BlendMode.clear
            ..isAntiAlias = true,
        );
      }
      // 压在遮罩之上的部分（官方在 `</g>` 之后单独再画一次）。
      if (overlay != null) {
        final Path over = overlay();
        if (over.getBounds().isEmpty == false) canvas.drawPath(over, stroke);
      }
      canvas.restore();
    }

    // 半透明填充层（官方 `opacity` 属性）：只对这一层降 alpha。
    final Path Function()? subtle = data.subtlePath;
    if (subtle != null) {
      final Path layered = subtle();
      if (layered.getBounds().isEmpty == false) {
        canvas.drawPath(
          layered,
          Paint()
            ..color = color.withValues(alpha: data.subtleOpacity)
            ..isAntiAlias = true,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DswIconPainter old) =>
      old.data != data ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
