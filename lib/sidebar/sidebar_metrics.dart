/// 侧边栏的几何常量。
///
/// 数值来源（官方 0.2.2-rc.5，只读目录
/// `DeepSeekHarness/dsh/node_modules/@deepseek-ai/`）：
///
/// | 常量 | 官方出处 | 值 |
/// |---|---|---|
/// | `--dsh-sidebar-inline-padding` | `dsh-client-ui-sidebar/src/client/SidebarRoot.module.css:10` | 8 |
/// | `--dsh-sidebar-row-padding` | 同文件 `:11` | 12 |
/// | `--dsh-sidebar-label-gap` | 同文件 `:12` | 6 |
/// | `--dsh-sidebar-paint-inset` | 同文件 `:13` | 3 |
/// | `.logoRow { height }` | 同文件 `:241` | 60 |
/// | `.brandIdentity { height }` | 同文件 `:288` | 24 |
/// | `.newSession { height / padding / radius }` | 同文件 `:434-445` | 38 / 8·12 / radius-md |
/// | `.panelRow { min-height }` | 同文件 `:708-721` | 32 |
/// | `.sessionRow { height: 32px }` | `dsh-client-ui-workspace/src/client/rows/Rows.module.css:123-126` | 32 |
/// | `.projectRow { height: 32px }`（紧凑工作区行） | 同文件 `:112-116` | 32 |
/// | `.sectionHeader { height: 36px }` | `.../WorkspaceBrowser.module.css:66-79` | 36 |
/// | 设置触发器行高 42 | 见规格 §1.2 | 42 |
/// | `SIDEBAR_DEFAULT / MIN / MAX` | `dsh-client-ui-layout/src/client/columns.ts` | 280 / 264 / 420 |
///
/// # P3（2026-11-29 真机反馈）：整体**同比例**放大一点
///
/// 用户反馈「工具区、会话区整体（含文字）偏小，账号行也偏小」。官方尺寸是按
/// 桌面 Web 定的 32dp 行高 / 16dp 图标，在手机上确实偏小。决策是**同比例**
/// 放大「一点」，不是只把字号调大：
///
/// * 所有**几何**值（行高、内边距、间距、图标、头像、按钮边长）统一乘
///   [kSidebarScale] = 1.125（= 9/8，32 → 36、16 → 18、24 → 27，都是整数或
///   半个像素）；
/// * 所有**字号**沿 [DswTokens] 的阶梯往上**一档**（14 → 16 = `fontSizeM`、
///   11 → 12 = `fontSizeXxs`、13 → 14 = `fontSizeS`），而不是乘 1.125
///   （那会得到 15.75 / 12.375 这种真机上不可控的非阶梯字号）；
/// * 78% 抽屉宽度不变，放大后仍不溢出：品牌行（M2 起是一枚官方字标）用
///   `FittedBox(fit: scaleDown)` 兜底，见 `brand_row.dart`。
///
/// 约定：**所有值都由 [DswTokens] 的标量令牌组合出来**，不在组件里写裸数字，
/// 这样主题层调整间距阶梯时侧边栏能跟着走。
library;

import '../shell/harness_wordmark.dart' show kHarnessWordmarkAspectRatio;
import '../theme/dsw_tokens.dart';

/// 侧边栏默认宽度（官方 `SIDEBAR_DEFAULT`）。
///
/// **不参与放大**：抽屉宽度是用户 2026-11-28 定的 78% 屏宽，与本次「内部
/// 同比例放大一点」无关；放大只改侧栏内部的行高 / 字号 / 图标。
const double kSidebarDefaultWidth = 280;

/// 侧边栏宽度下限（官方 `SIDEBAR_MIN`）。
const double kSidebarMinWidth = 264;

/// 侧边栏宽度上限（官方 `SIDEBAR_MAX`）。
const double kSidebarMaxWidth = 420;

/// 侧边栏内所有**几何**尺寸的统一放大系数（P3）。
///
/// 1.125 = 9/8：用户要的「放大一点」。选它是因为 32 × 1.125 = 36、
/// 16 × 1.125 = 18、24 × 1.125 = 27 都落在整数上，视觉上一致而不突兀。
const double kSidebarScale = 1.125;

/// 列左右内边距（官方 `--dsh-sidebar-inline-padding: 8px`）。
const double kSidebarInlinePadding = DswTokens.space8 * kSidebarScale;

/// 根容器纵向内边距（官方 `.root { padding: 6px 8px }`）。
const double kSidebarVerticalPadding =
    (DswTokens.space4 + DswTokens.space2) * kSidebarScale;

/// 行左内边距基准（官方 `--dsh-sidebar-row-padding: 12px`）。
const double kSidebarRowPadding = DswTokens.space12 * kSidebarScale;

/// 图标与文字间距（官方 `--dsh-sidebar-label-gap: 6px`）。
///
/// P3：随 [kSidebarScale] 同比放大（6 → 6.75），不只放字号。
const double kSidebarLabelGap =
    (DswTokens.space4 + DswTokens.space2) * kSidebarScale;

/// 选中底色 / 描边的左右内缩（官方 `--dsh-sidebar-paint-inset: 3px`）。
///
/// 官方用 `border-inline: 3px solid transparent` 实现，Flutter 侧等价为
/// 左右各留 3 的内边距。
const double kSidebarPaintInset =
    (DswTokens.space4 - DswTokens.strokeWidth) * kSidebarScale;

/// 导航行 / 会话行高度（官方 32 → P3 放大后 **36**）。
const double kSidebarRowHeight =
    (DswTokens.space24 + DswTokens.space8) * kSidebarScale;

/// 导航行 / 会话行 / 工具区行的标题字号（P3：14 → 16，`fontSizeM`）。
///
/// 字号走 [DswTokens] 阶梯而不是乘系数：14 × 1.125 = 15.75 在真机上不可控。
const double kSidebarTitleFontSize = DswTokens.fontSizeM;

/// 标题行高（P3：22 → 28，与 `fontSizeM` 配套的 `lineHeightM`）。
const double kSidebarTitleLineHeight = DswTokens.lineHeightM;

/// 行内图标尺寸（P3：16 → 18）。
const double kSidebarIconSize = DswTokens.iconSize * kSidebarScale;

/// 行内图标槽宽（官方 `ICON_SIZE_LG` 20 → P3 22.5）。
const double kSidebarIconSlotWidth = DswTokens.iconSizeLg * kSidebarScale;

/// 行内图标槽高（官方 `.slot { height:20px }` → P3 22.5）。
const double kSidebarGlyphHeight = DswTokens.iconSizeLg * kSidebarScale;

/// 品牌行高度（官方 `.logoRow { height: 60px }` → P3 67.5）。
const double kSidebarBrandRowHeight =
    (DswTokens.rowMinHeight + DswTokens.space12) * kSidebarScale;

/// 品牌字标高度（M2：原鱼形 logo 24 × kSidebarScale = 27）。
///
/// M2 起品牌行显示的是官方字标 `HarnessWordmark`，它按原件 187×24 等比，
/// 所以高度仍是这个「24 放大一档」的值，宽度由 [kBrandWordmarkWidth] 推出。
const double kBrandMarkHeight = DswTokens.space24 * kSidebarScale;

/// 品牌字标宽度 = 高度 × 原件 187:24 宽高比（27 × 7.7917 ≈ 210.4）。
///
/// 这是**自然宽**：可用宽度不足时由 `brand_row.dart` 的
/// `FittedBox(fit: scaleDown)` 等比缩小，绝不拉伸或横向压扁。
const double kBrandWordmarkWidth = kBrandMarkHeight * kHarnessWordmarkAspectRatio;

/// 品牌行右侧「收起面板」按钮边长（官方展开态 `.iconButton { 28×28 }` → 31.5）。
const double kBrandToggleButtonSize =
    (DswTokens.space24 + DswTokens.space4) * kSidebarScale;

/// 品牌行右侧「收起面板」图标尺寸（官方展开态 `size={16}` → P3 18）。
const double kBrandToggleIconSize = DswTokens.iconSize * kSidebarScale;

/// 搜索行高度（官方 `.sectionHeader { height: 36px }`，搜索框在此行内 → P3 40.5）。
const double kSearchRowHeight =
    (DswTokens.space24 + DswTokens.space12) * kSidebarScale;

/// 搜索输入框高度（官方 `.searchExpanded { height: 32px }` → P3 36）。
const double kSearchFieldHeight =
    (DswTokens.space24 + DswTokens.space8) * kSidebarScale;

/// 搜索输入框的**对称**纵向 contentPadding（修 hint 垂直不居中）。
///
/// P3 后字号是 `fontSizeM`（行高 28）、框高 36：`(36 - 28) / 2 = 4`，
/// 上下各 4，输入内容与 hint 正好在 36 高里垂直居中。
const double kSearchFieldContentPadding =
    (kSearchFieldHeight - kSidebarTitleLineHeight) / 2;

/// 搜索框左右内边距（dsh-Go `padding: EdgeInsets.symmetric(horizontal: 12)`）。
const double kSearchBarInlinePadding = DswTokens.space12 * kSidebarScale;

/// 搜索框图标与 hint 间距（dsh-Go `SizedBox(width: 8)`）。
const double kSearchBarIconGap = DswTokens.space8 * kSidebarScale;

/// 搜索清除按钮的可点边长（官方 `.clearButton` 24×24 → P3 27）。
const double kSearchClearButtonSize = DswTokens.space24 * kSidebarScale;

/// 工具区行高（官方 `.panelRow { min-height: 32px }` → P3 36）。
const double kPanelRowHeight =
    (DswTokens.space24 + DswTokens.space8) * kSidebarScale;

/// 工具区行间距（官方 `.panelList { gap: 2px }` → P3 2.25）。
const double kPanelRowGap = DswTokens.space2 * kSidebarScale;

/// 工具区行内图标尺寸（官方展开态 `size={16}` → P3 18）。
const double kPanelIconSize = DswTokens.iconSize * kSidebarScale;

/// 账号栏行高（头像 36 + 上下各 4.5 的呼吸位 → 45）。
const double kAccountBarHeight =
    (DswTokens.space24 + DswTokens.space16) * kSidebarScale;

/// 账号栏头像直径（官方 identity 头像 36；侧栏底部用 32 → P3 36）。
const double kAccountAvatarSize =
    (DswTokens.space24 + DswTokens.space8) * kSidebarScale;

/// 头像内的占位图标尺寸（P3 18）。
const double kAccountAvatarIconSize = DswTokens.iconSize * kSidebarScale;

/// 账号栏用户名 / 头像旁文字的间距（[kSidebarLabelGap] 再宽 2，P3 同比）。
const double kAccountNameGap = kSidebarLabelGap + DswTokens.space2 * kSidebarScale;

/// 账号栏未登录时的首字母字号（P3：13 → 14）。
const double kAccountInitialFontSize = DswTokens.fontSizeS;

/// 账号栏右侧「⋯」按钮的可点边长（官方 24+12 → P3 40.5）。
const double kAccountMoreButtonSize =
    (DswTokens.space24 + DswTokens.space12) * kSidebarScale;

/// 账号栏保留右侧「⋯」所需的最小行宽。
///
/// 放大后 `头像 36 + 间距 8.25 + ⋯ 40.5` 本身就接近 85，再给用户名留出
/// 至少 48 的可见宽度 → 低于 [kAccountMoreButtonMinRowWidth] 时先牺牲 ⋯
/// （整行仍可点进设置），保证极窄抽屉不溢出（同品牌行药丸的兜底思路）。
const double kAccountMoreButtonMinRowWidth = 133;

/// 新会话按钮高度（官方 `.newSession { height: 38px }` → P3 42.75）。
const double kNewSessionHeight =
    (DswTokens.space24 + DswTokens.space12 + DswTokens.space2) * kSidebarScale;

/// 新会话按钮内图标（官方 wide 态 `IconNewChatOutlineMedium size={14}` → P3 16）。
const double kNewSessionIconSize = DswTokens.space16;

/// 「工作区」小节标题行高度（官方 `--workspace-toolbar-height: 36px` → P3 40.5）。
const double kSidebarSectionHeaderHeight =
    (DswTokens.space24 + DswTokens.space12) * kSidebarScale;

/// 工作区分组标题行高度（官方紧凑态 `.projectRow { height: 32px }` → P3 36）。
const double kWorkspaceRowHeight =
    (DswTokens.space24 + DswTokens.space8) * kSidebarScale;

/// 会话行相对工作区标题的缩进（官方 `calc(16px + 6px)` 的树缩进 → P3 24.75）。
const double kWorkspaceSessionIndent =
    (DswTokens.space16 + DswTokens.space4 + DswTokens.space2) * kSidebarScale;

/// 底部设置入口行高（规格 §1.2：设置触发器行 42 → P3 47.25）。
const double kSettingsRowHeight =
    (DswTokens.space24 + DswTokens.space16 + DswTokens.space2) * kSidebarScale;

/// 运行中状态圆点直径（P3 同比）。
const double kRunningDotSize =
    (DswTokens.space4 + DswTokens.space2) * kSidebarScale;

/// 通知态圆点直径（dsh-Go `session_tile.dart` 的状态点 7dp → P3 7.875）。
const double kNoticeDotSize =
    (DswTokens.space8 - DswTokens.strokeWidth) * kSidebarScale;

/// 行尾图钉图标尺寸（官方 `IconPinFillRegular size={14}` → P3 15.75）。
const double kSidebarPinSize = (DswTokens.space12 + DswTokens.space2) * kSidebarScale;

/// 空态 / 错误 / 搜索无结果提示文字的字号（P3：12 → 13）。
const double kSidebarHintFontSize = DswTokens.fontSizeXs;

/// 骨架屏占位行数（加载态首屏）。
const int kSidebarSkeletonRows = 6;
