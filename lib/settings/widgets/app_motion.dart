/// 设置页用的动效 token —— **数值照抄 dsh-Go 的 `app/lib/ui/theme/motion.dart`**，
/// 不自己编。
///
/// 只搬设置页真正要用的那几个（页面推入 / 通用短动效 / 两条缓动），
/// 其余（弹簧、sheet、呼吸…）留在 dsh-Go，等 R 端有对应场景再搬。
///
/// | 本文件 | dsh-Go 出处 | 值 |
/// | --- | --- | --- |
/// | [AppMotion.push] | `motion.dart` 的 `static const push` | 360ms |
/// | [AppMotion.quick] | `static const quick` | 160ms |
/// | [AppMotion.std] | `static const std = Easing.standard` | `Cubic(0.2, 0, 0, 1)` |
/// | [AppMotion.glide] | `static const glide` | `Cubic(0.32, 0.72, 0, 1)` |
library;

import 'package:material_ui/material_ui.dart';

/// 动效 token（数值同 dsh-Go `AppMotion`）。
abstract final class AppMotion {
  /// 淡入淡出、图标交叉切换（dsh-Go `quick`）。
  static const Duration quick = Duration(milliseconds: 160);

  /// 二级页推入 / 推出，iOS 式水平推入（dsh-Go `push`）。
  /// 0.1.10 起 300ms → 360ms（+20%，与 dsh-Go `pushFluid` 档同比例）。
  static const Duration push = Duration(milliseconds: 360);

  /// 标准缓动，M3 standard（dsh-Go `std`）。
  static const Curve std = Cubic(0.2, 0, 0, 1);

  /// 滑行：跟手后落位，iOS 式长尾减速（dsh-Go `glide`）。
  static const Curve glide = Cubic(0.32, 0.72, 0.0, 1.0);
}
