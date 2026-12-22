/// 远程主机二级页 / 添加主机页的共享样式（预览站 `app_17k07zen7eg` 为 ground truth）。
///
/// 两页都用设置一级页那套设计语言（[SettingsHomeMetrics] /
/// [SettingsHomeColors]），这里只放**这两页独有**的值：页头 60 高、
/// 大标题 + 副标题、当前主机卡、主机行 68、编辑按钮 24、开关 48×28。
///
/// ## 预览站 CSS（原文摘录）
///
/// ```css
/// .topbar{height:60px;display:flex;align-items:center;padding:0 16px;}
/// .page-title{font-size:24px;font-weight:600;letter-spacing:.3px;margin:2px 0 6px 2px;}
/// .page-sub{font-size:12px;color:var(--sub);line-height:1.5;margin:0 0 18px 2px;}
/// .current{padding:14px 16px;display:flex;align-items:center;gap:14px;}
/// .current-ic{width:40px;height:40px;...}  .current-ic img{width:26px;height:26px;}
/// .current-title{font-size:15px;font-weight:600;line-height:1.25;}
/// .current-sub{margin-top:5px;display:flex;align-items:center;gap:5px;font-size:12px;color:var(--sub);}
/// .host-row{min-height:68px;display:flex;align-items:center;gap:12px;padding:0 16px;}
/// .host-ic{width:22px;height:22px;}  .host-ic img{width:22px;height:22px;}
/// .host-name{font-size:16px;line-height:1.2;font-weight:500;}
/// .host-url{margin-top:5px;font-size:12px;color:var(--sub);line-height:1;}
/// .host-status{display:flex;align-items:center;gap:5px;font-size:12px;color:var(--sub);}
/// .host-edit{width:24px;height:24px;opacity:.55;}  .host-edit img{width:15px;height:15px;}
/// .add{min-height:56px;...}  .add img{width:17px;height:17px;}  .add span{font-size:16px;}
/// .switch-row{min-height:56px;...}
/// .switch{width:48px;height:28px;border-radius:14px;background:var(--accent);}
/// .switch.off{background:#E3E4E8;}
/// .section-label{font-size:13px;color:var(--sub);margin:24px 0 8px 4px;}
/// ```
library;

import 'package:material_ui/material_ui.dart';

import '../../theme/dsw_tokens.dart';
import '../widgets/settings_home.dart';

/// 两页共用的几何 / 字号常量。
///
/// 注：预览站 `.host-name` 写的是 `font-weight:500`，但设计语言 §3 明确
/// 「字重只用两档 400 / 600」。这里取设计语言的 400（与一级页行标题一致），
/// 是**有意**的偏差，已在报告里写明。
abstract final class HostPageMetrics {
  /// 页头高度（`.topbar{height:60px}`）。
  static const double topBarHeight = 60;

  /// 大标题 24/600（`.page-title`）。
  static const double titleSize = 24;

  /// 大标题字距（`.page-title{letter-spacing:.3px}`）。
  static const double titleLetterSpacing = 0.3;

  /// 大标题上 / 下间距（`.page-title{margin:2px 0 6px 2px}`）。
  static const double titleTopGap = 2;
  static const double titleBottomGap = 6;

  /// 副标题字号 12（`.page-sub`）。
  static const double subtitleSize = 12;

  /// 副标题行高（`.page-sub{line-height:1.5}`）。
  static const double subtitleLineHeight = 1.5;

  /// 副标题与下方卡片的间距（`.page-sub{margin:0 0 18px 2px}`）。
  static const double subtitleBottomGap = 18;

  /// 页面左右边距 16（`.screen-body{padding:0 16px 28px}`）。
  static const double pagePaddingX = 16;

  /// 页面底部留白 28。
  static const double pagePaddingBottom = 28;

  /// 「正在使用」卡：内边距 14 / 16（`.current{padding:14px 16px}`）。
  static const double currentPaddingY = 14;
  static const double currentPaddingX = 16;

  /// 「正在使用」卡图标槽 40、图标本身 26。
  static const double currentIconSlot = 40;
  static const double currentIconSize = 26;

  /// 「正在使用」卡头像与文字的间距（`.current{gap:14px}`）。
  static const double currentGap = 14;

  /// 当前主机标题 15/600。
  static const double currentTitleSize = 15;

  /// 当前主机副行与标题的间距（`.current-sub{margin-top:5px}`）。
  static const double currentSubGap = 5;

  /// 状态圆点 6（`.dot{width:6px;height:6px}`）。
  static const double dotSize = 6;

  /// 状态圆点与文字的间距（`.current-sub{gap:5px}` / `.host-status{gap:5px}`）。
  static const double dotGap = 5;

  /// 状态文字 12（`.host-status{font-size:12px}`）。
  static const double statusSize = 12;

  /// 主机行高 72（预览站 `.host-row{min-height:68px}`；F4 真机反馈「卡片太挤」
  /// 后与一级页账号行一起 **+4 → 72**）。
  static const double hostRowHeight = 72;

  /// 主机行图标槽 / 图标 22（`.host-ic{width:22px;height:22px}`）。
  static const double hostIconSize = 22;

  /// 主机行内间距 12（`.host-row{gap:12px}`）。
  static const double rowGap = 12;

  /// 主机名 16（`.host-name{font-size:16px}`）。
  static const double hostNameSize = 16;

  /// 主机名副行（URL）与名字的间距（`.host-url{margin-top:5px}`）。
  static const double hostUrlGap = 5;

  /// 主机 URL 字号 12（`.host-url{font-size:12px}`）。
  static const double hostUrlSize = 12;

  /// 编辑按钮槽 24、图标 15、整体不透明度 .55（`.host-edit`）。
  static const double editButtonSize = 24;
  static const double editIconSize = 15;
  static const double editOpacity = 0.55;

  /// 编辑按钮与状态文字之间的间距（`.host-row{gap:12px}` 的一半视觉补偿：
  /// 预览站状态与编辑按钮之间只靠行级 gap 12，这里同样取 12）。
  static const double editGap = 12;

  /// 「添加 DSH 主机」行高 60（`.add{min-height:56px}`；F4 与一级页标准行同比 **+4**）。
  static const double addRowHeight = 60;
  static const double addIconSize = 17;

  /// 开关行高 60（`.switch-row{min-height:56px}`；F4 同比 **+4**）。
  static const double switchRowHeight = 60;

  /// 开关尺寸 48×28、圆角 14（`.switch{width:48px;height:28px;border-radius:14px}`）。
  static const double switchWidth = 48;
  static const double switchHeight = 28;

  /// 开关关闭态底色 `#E3E4E8`（`.switch.off{background:#E3E4E8}`）。
  static const Color switchOffFill = Color(0xFFE3E4E8);

  /// 已连接绿 `--ok:#2EA36B`。
  static const Color lightOk = Color(0xFF2EA36B);

  /// 未连接橙 `--warn:#E8890C`。
  static const Color lightWarn = Color(0xFFE8890C);

  /// 编辑按钮的不透明图标色：主文字色 × [editOpacity]，不用另造灰。
  static Color editIconColor(SettingsHomeColors colors) =>
      colors.textPrimary.withValues(alpha: editOpacity);

  /// 状态圆点色：浅色取预览站原值，深色跟令牌（跟随主题）。
  static Color okOf(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? DswTokens.of(Brightness.dark).success
      : lightOk;

  static Color warnOf(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? DswTokens.of(Brightness.dark).warning
      : lightWarn;
}
