/// 全 App 统一的 SnackBar 样式 + 弹出一个它的工具函数。
///
/// ## 为什么不在 `lib/theme/` 里改
///
/// 用户决策（U4）：SnackBar 统一 **白底黑字**（原来 `SnackBarThemeData` 用的是
/// `bgToast` 深色底 + `textTooltip` 文字，在手机上看像「黑底半透明」）。
/// 但 `lib/theme/` 不归本组所有，所以：
///
/// 1. 这里给出 [kDswSnackBarTheme]，壳层（`ShellScaffold`）用 `SnackBarTheme`
///    包住自己的 `Scaffold`，于**壳内**所有 `showSnackBar` 都自动是白底黑字；
/// 2. [showDshSnackBar] 自带 `backgroundColor` / `contentTextStyle`，不依赖
///    主题 —— 任何页面（包括主题层还没改到的地方）调用它都是同一套白底黑字。
///
/// 主题层将来把 `snackBarTheme` 改成同样的值之后，这两条会自然合流。
library;

import 'package:material_ui/material_ui.dart';

import '../theme/dsw_tokens.dart';

/// 统一的 SnackBar 主题数据：白底 + 黑字。
///
/// - 底色纯白（与亮色模式的面板同色，深色模式下也一样白 —— 用户要的是
///   「白底黑字」本身，不随时间反色）；
/// - 文字纯黑，`actionTextColor` 也黑（深色底上的蓝按钮在白底上要重新给色）；
/// - 圆角 / 悬浮 / 0 高度阴影沿用主题里那套，避免和现有视觉脱节。
const SnackBarThemeData kDswSnackBarTheme = SnackBarThemeData(
  backgroundColor: Colors.white,
  contentTextStyle: TextStyle(color: Colors.black),
  actionTextColor: Colors.black,
  behavior: SnackBarBehavior.floating,
  elevation: 0,
);

/// 弹一条统一风格的提示（白底黑字）。
///
/// 没有 [ScaffoldMessenger] 时静默返回 —— 提示不该让业务逻辑抛异常
/// （例如页面已经 pop 掉的回调里）。
void showDshSnackBar(BuildContext context, String message) {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.showSnackBar(_snackBarOf(message));
}

/// 只构造 `SnackBar`（不 show），供需要在 show 前做其它事的调用方复用。
SnackBar dshSnackBarOf(String message) => _snackBarOf(message);

SnackBar _snackBarOf(String message) => SnackBar(
  backgroundColor: Colors.white,
  content: Text(
    message,
    style: const TextStyle(color: Colors.black, fontSize: DswTokens.fontSizeS),
  ),
  behavior: SnackBarBehavior.floating,
  elevation: 0,
);
