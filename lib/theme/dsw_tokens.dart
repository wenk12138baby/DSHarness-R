/// DSH 官方 Web 设计令牌（Design Tokens）的 Dart 投影。
///
/// 数据来源（只读，逐项人工核对过）：
/// - `DeepSeekHarness/dsh/node_modules/@deepseek-ai/`
///   `dsh-client-ui-theme/src/styles/design-platform.css`（`--dsw-static-*` / `--dsw-alias-*`）
/// - 同包 `src/styles/base.css`（圆角、字体、动效）
/// - `dsh-client-ui-theme/src/styles/focus.css`（聚焦环）
///
/// 官方 CSS 是「静态色阶 → 语义别名」两层结构，本文件把这套别名按语义分组
/// 固化成 Dart 常量。**浅色与深色各一个实现类**，通过 [DswTokens.light] /
/// [DswTokens.deep] 或 [DswTokens.of] 一处切换。
///
/// 用法：
/// ```dart
/// final t = DswTokens.of(Brightness.light);
/// Container(color: t.bgSidebar, decoration: BoxDecoration(border: Border.all(color: t.borderL2)));
/// ```
library;

// material_ui 由 Flutter SDK 传递引入，本目录不改 pubspec，故屏蔽该 lint。
// ignore_for_file: depend_on_referenced_packages

import 'package:material_ui/material_ui.dart';

/// 语义令牌集合。字段用 `final`（不是 `const`）是因为 `Color` 的透明度
/// 需要用 [Color.fromRGBO]，但其构造是 const，故两个实现仍是 `const` 实例。
abstract class DswTokens {
  const DswTokens();

  /// 浅色令牌（官方 `body { ... }`）。
  static const DswTokens light = DswLightTokens();

  /// 深色令牌（官方 `body[data-ds-dark-theme] { ... }`）。
  static const DswTokens deep = DswDarkTokens();

  /// 按 [Brightness] 取一套；其余亮度一律回落到浅色。
  static DswTokens of(Brightness brightness) =>
      brightness == Brightness.dark ? deep : light;


  // ══ 表面 / 背景 Surface & background ═══

  /// 页面最底层背景。
  ///
  /// `--dsw-alias-bg-base` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-950)` = #151517
  Color get bgPrimary;

  /// 一级浮层（抽屉、卡片层）。
  ///
  /// `--dsw-alias-bg-layer-1` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-875)` = #232324
  Color get bgLayer1;

  /// 二级浮层（设置卡片）。浅色下与 bgPrimary 同值。
  ///
  /// `--dsw-alias-bg-layer-2` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-850)` = #2C2C2E
  Color get bgLayer2;

  /// 三级浮层（弹窗内嵌面板）。
  ///
  /// `--dsw-alias-bg-layer-3` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-800)` = #353638
  Color get bgLayer3;

  /// 模态遮罩下的内容底。深色下用作 hover 的实心替代。
  ///
  /// `--dsw-alias-bg-overlay` → light `var(--dsw-static-neutral-bluish-150)` = #E9ECF2 / dark `var(--dsw-static-neutral-bluish-700)` = #61666B
  Color get bgOverlay;

  /// 模块平台底色 / 多选态底色。
  ///
  /// `--dsw-alias-bg-module-platform` → light `var(--dsw-static-neutral-bluish-60)` = #F5F6F7 / dark `var(--dsw-static-neutral-bluish-800)` = #353638
  Color get bgModulePlatform;

  /// 多选选中行底色。
  ///
  /// `--dsw-alias-bg-multi-select` → light `var(--dsw-static-neutral-bluish-60)` = #F5F6F7 / dark `var(--dsw-static-neutral-850)` = #212123
  Color get bgMultiSelect;

  /// 分段选择器 / 下拉容器底。
  ///
  /// `--dsw-specific-selector` → light `var(--dsw-static-neutral-bluish-60)` = #F5F6F7 / dark `var(--dsw-static-neutral-bluish-800)` = #353638
  Color get bgSelector;

  /// 侧边栏填充色（官方 --dsw-specific-sidebar-fill）。
  ///
  /// `--dsw-specific-sidebar-fill` → light `var(--dsw-static-neutral-bluish-50)` = #F9FAFB / dark `var(--dsw-static-neutral-bluish-900)` = #1B1B1C
  Color get bgSidebar;

  /// 菜单浮层（带透明度，便于背景模糊）。
  ///
  /// `--dsw-specific-menu` → light `$rgba(248, 249, 250, 0.94)` = #F8F9FA 94% / dark `$rgba(48, 49, 54, 0.94)` = #303136 94%
  Color get bgMenu;

  /// 输入区主背景。
  ///
  /// `--dsw-specific-input-major` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-850)` = #2C2C2E
  Color get bgInputMajor;

  /// 登录页输入框背景。
  ///
  /// `--dsw-specific-login-input` → light `var(--dsw-static-neutral-bluish-50)` = #F9FAFB / dark `var(--dsw-static-neutral-bluish-900)` = #1B1B1C
  Color get bgLoginInput;

  /// 用户气泡背景。
  ///
  /// `--dsw-specific-bubble` → light `var(--dsw-static-deepseek-50)` = #EDF3FE / dark `var(--dsw-static-neutral-bluish-850)` = #2C2C2E
  Color get bgBubble;

  /// 气泡高亮（引用、定位闪烁）。
  ///
  /// `--dsw-specific-bubble-highlight` → light `var(--dsw-static-deepseek-200)` = #D3E2FF / dark `var(--dsw-static-neutral-bluish-750)` = #43454A
  Color get bgBubbleHighlight;

  /// 卡片填充（官方 settings 卡片另见 bgCard 派生）。
  ///
  /// `--dsw-alias-card-fill` → light `var(--dsw-static-neutral-50)` = #FAFAFA / dark `var(--dsw-static-neutral-850)` = #212123
  Color get bgCard;

  /// 设置页卡片填充（= bg-layer-2）。
  ///
  /// `--dsw-alias-settings-card-fill` → light `var(--dsw-alias-bg-layer-2)` = #FFFFFF / dark `var(--dsw-alias-bg-layer-2)` = #2C2C2E
  Color get bgSettingsCard;

  /// 卡片悬停填充。
  ///
  /// `--dsw-alias-card-fill-hover` → light `var(--dsw-static-neutral-100)` = #F5F5F5 / dark `var(--dsw-static-neutral-800)` = #292929
  Color get bgCardHover;

  /// 卡片内瓦片（半透明白/黑）。
  ///
  /// `--dsw-alias-card-tile-fill` → light `$color-mix(in srgb, var(--dsw-static-neutral-00) 50%, transparent)` = #FFFFFF 50% / dark `$color-mix(in srgb, var(--dsw-static-neutral-00) 5%, transparent)` = #FFFFFF 5%
  Color get bgCardTile;

  /// Markdown 代码块底色。
  ///
  /// `--dsw-alias-markdown-code-block` → light `var(--dsw-static-neutral-bluish-50)` = #F9FAFB / dark `var(--dsw-static-neutral-bluish-900)` = #1B1B1C
  Color get bgCodeBlock;

  /// 代码块顶部横幅（语言名 + 复制按钮）。
  ///
  /// `--dsw-alias-markdown-code-block-banner` → light `var(--dsw-static-neutral-bluish-50)` = #F9FAFB / dark `var(--dsw-static-neutral-bluish-850)` = #2C2C2E
  Color get bgCodeBlockBanner;

  /// 行内 code chip 底色。
  ///
  /// `--dsw-alias-markdown-inline-code` → light `var(--dsw-static-neutral-50)` = #FAFAFA / dark `var(--dsw-static-neutral-800)` = #292929
  Color get bgInlineCode;

  /// Markdown 标签 chip 底色。
  ///
  /// `--dsw-alias-markdown-tag` → light `var(--dsw-static-neutral-bluish-75)` = #F1F3F5 / dark `var(--dsw-static-neutral-bluish-850)` = #2C2C2E
  Color get bgMarkdownTag;

  /// 文档预览底（比页面略深一档）。
  ///
  /// `--dsw-alias-bg-document-preview` → light `var(--dsw-static-neutral-bluish-100)` = #EBEEF2 / dark `var(--dsw-static-neutral-bluish-950)` = #151517
  Color get bgDocumentPreview;

  /// 插画 / 空状态图形的内表面。
  ///
  /// `--dsw-alias-illustration-surface` → light `var(--dsw-static-neutral-bluish-90)` = #EDF0F4 / dark `var(--dsw-static-neutral-bluish-700)` = #61666B
  Color get bgIllustrationSurface;

  /// Tooltip 背景（深色浮层）。
  ///
  /// `--dsw-alias-tooltip-bg` → light `var(--dsw-static-neutral-bluish-850)` = #2C2C2E / dark `var(--dsw-static-neutral-bluish-750)` = #43454A
  Color get bgTooltip;

  /// Toast 背景（深色浮层）。
  ///
  /// `--dsw-alias-toast-bg` → light `var(--dsw-static-neutral-bluish-800)` = #353638 / dark `var(--dsw-static-neutral-bluish-750)` = #43454A
  Color get bgToast;

  /// 悬浮卡片背景（深色浮层）。
  ///
  /// `--dsw-alias-hovercard-bg` → light `var(--dsw-static-neutral-bluish-850)` = #2C2C2E / dark `var(--dsw-static-neutral-bluish-850)` = #2C2C2E
  Color get bgHovercard;

  /// 骨架屏块（低透明度）。
  ///
  /// `--dsw-alias-bg-skeleton` → light `$rgba(0, 0, 0, 0.04)` = #000000 4% / dark `$rgba(255, 255, 255, 0.08)` = #FFFFFF 8%
  Color get bgSkeleton;

  /// 遮罩 1：轻（0.24 / 0.5）。
  ///
  /// `--dsw-alias-bg-mask-1` → light `$rgba(0, 0, 0, 0.24)` = #000000 24% / dark `$rgba(0, 0, 0, 0.5)` = #000000 50%
  Color get bgMask1;

  /// 遮罩 2：更轻（0.12 / 0.2）。
  ///
  /// `--dsw-alias-bg-mask-2` → light `$rgba(0, 0, 0, 0.12)` = #000000 12% / dark `$rgba(0, 0, 0, 0.2)` = #000000 20%
  Color get bgMask2;

  /// 遮罩 3：重（0.48 两套相同）。
  ///
  /// `--dsw-alias-bg-mask-3` → light `$rgba(0, 0, 0, 0.48)` = #000000 48% / dark `$rgba(0, 0, 0, 0.48)` = #000000 48%
  Color get bgMask3;


  // ══ 文字 / 图标 Text & icon ═══

  /// 主文字，近黑（浅色）/ 近白（深色）。
  ///
  /// `--dsw-alias-label-primary` → light `var(--dsw-static-neutral-bluish-1000)` = #0F1115 / dark `var(--dsw-static-neutral-bluish-50)` = #F9FAFB
  Color get textPrimary;

  /// 次文字，中灰，用于设置行描述。
  ///
  /// `--dsw-alias-label-secondary` → light `var(--dsw-static-neutral-bluish-700)` = #61666B / dark `var(--dsw-static-neutral-bluish-300)` = #CFD3D6
  Color get textSecondary;

  /// 三级文字，更浅。
  ///
  /// `--dsw-alias-label-tertiary` → light `var(--dsw-static-neutral-bluish-600)` = #81858C / dark `var(--dsw-static-neutral-bluish-400)` = #ADB2B8
  Color get textTertiary;

  /// 说明性小字（caption）。
  ///
  /// `--dsw-alias-label-caption` → light `var(--dsw-static-neutral-bluish-400)` = #ADB2B8 / dark `var(--dsw-static-neutral-bluish-600)` = #81858C
  Color get textCaption;

  /// 极弱文字 / 占位符。
  ///
  /// `--dsw-alias-label-dimmed` → light `var(--dsw-static-neutral-bluish-200)` = #E1E5EE / dark `var(--dsw-static-neutral-bluish-750)` = #43454A
  Color get textDimmed;

  /// 彩色底上的文字（恒为白），用于强调蓝等彩色填充。
  ///
  /// `--dsw-alias-label-on-color` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-00)` = #FFFFFF
  Color get textOnColor;

  /// 主色填充上的文字。浅色下白字配黑底，深色下深字配白底 —— 主按钮必须用它，别用 textOnColor。
  ///
  /// `--dsw-alias-label-primary-foreground` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-1000)` = #0F1115
  Color get textOnPrimaryFill;

  /// 反色文字（浅色下白，深色下深灰）。
  ///
  /// `--dsw-alias-label-primary-inverted` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-800)` = #353638
  Color get textInverted;

  /// 带蓝调的主文字（登录、品牌强调区）。
  ///
  /// `--dsw-alias-label-primary-bluish` → light `var(--dsw-static-blue-900)` = #0E3074 / dark `var(--dsw-static-neutral-bluish-50)` = #F9FAFB
  Color get textPrimaryBluish;

  /// 菜单图标色。
  ///
  /// `--dsw-alias-menu-icon` → light `var(--dsw-static-neutral-bluish-800)` = #353638 / dark `var(--dsw-alias-label-primary-dimmed)` = #EBEEF2
  Color get textMenuIcon;

  /// Tooltip 文字（恒白）。
  ///
  /// `--dsw-alias-tooltip-label` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-00)` = #FFFFFF
  Color get textTooltip;

  /// 悬浮卡片主文字（恒白）。
  ///
  /// `--dsw-alias-hovercard-label-primary` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-00)` = #FFFFFF
  Color get textHovercard;

  /// 链接色（deepseek 蓝）。
  ///
  /// `--dsw-alias-link` → light `var(--dsw-static-deepseek-500)` = #4176E6 / dark `var(--dsw-static-deepseek-400)` = #7AAAFF
  Color get link;


  // ══ 描边 / 分割线 Border & divider ═══

  /// 最弱描边，1px 分割线（浅色 4% 黑）。
  ///
  /// `--dsw-alias-border-l1` → light `$rgba(0, 0, 0, 0.04)` = #000000 4% / dark `$rgba(255, 255, 255, 0.06)` = #FFFFFF 6%
  Color get borderL1;

  /// 常规描边，卡片/输入框 1px（浅色 10% 黑）。
  ///
  /// `--dsw-alias-border-l2` → light `$rgba(0, 0, 0, 0.1)` = #000000 10% / dark `$rgba(255, 255, 255, 0.12)` = #FFFFFF 12%
  Color get borderL2;

  /// 深色专用的细描边（深色 6% 白）。
  ///
  /// `--dsw-alias-border-l2-darkmode-thin` → light `$rgba(0, 0, 0, 0.1)` = #000000 10% / dark `$rgba(255, 255, 255, 0.06)` = #FFFFFF 6%
  Color get borderL2Thin;

  /// 较强描边（12% / 16%）。
  ///
  /// `--dsw-alias-border-l3` → light `$rgba(0, 0, 0, 0.12)` = #000000 12% / dark `$rgba(255, 255, 255, 0.16)` = #FFFFFF 16%
  Color get borderL3;

  /// 最强描边（16% / 20%），设置卡片描边取这个。
  ///
  /// `--dsw-alias-border-l4` → light `$rgba(0, 0, 0, 0.16)` = #000000 16% / dark `$rgba(255, 255, 255, 0.2)` = #FFFFFF 20%
  Color get borderL4;

  /// 选中态描边。
  ///
  /// `--dsw-alias-border-selected` → light `var(--dsw-static-neutral-bluish-400)` = #ADB2B8 / dark `var(--dsw-static-neutral-bluish-400)` = #ADB2B8
  Color get borderSelected;

  /// 反色描边（浅色下透明，深色 6% 白）。
  ///
  /// `--dsw-alias-border-inverted` → light `$rgba(0, 0, 0, 0)` = #000000 0% / dark `$rgba(255, 255, 255, 0.06)` = #FFFFFF 6%
  Color get borderInverted;

  /// 反色描边 2（浅色下透明，深色 8% 白）。
  ///
  /// `--dsw-alias-border-inverted2` → light `$rgba(0, 0, 0, 0)` = #000000 0% / dark `$rgba(255, 255, 255, 0.08)` = #FFFFFF 8%
  Color get borderInverted2;

  /// 设置页卡片描边（= border-l4）。
  ///
  /// `--dsw-alias-settings-card-stroke` → light `var(--dsw-alias-border-l4)` = #000000 16% / dark `var(--dsw-alias-border-l4)` = #FFFFFF 20%
  Color get borderSettingsCard;


  // ══ 交互态 Interaction states ═══

  /// 悬停叠加层。浅色为蓝灰 6%，深色为白 8%。
  ///
  /// `--dsw-alias-interactive-bg-hover` → light `$rgba(38, 49, 72, 0.06)` = #263148 6% / dark `$rgba(255, 255, 255, 0.08)` = #FFFFFF 8%
  Color get hover;

  /// 悬停实心底（用于不透明卡片 hover）。
  ///
  /// `--dsw-alias-interactive-bg-hover-solid` → light `var(--dsw-static-neutral-bluish-75)` = #F1F3F5 / dark `var(--dsw-static-neutral-bluish-800)` = #353638
  Color get hoverSolid;

  /// 悬停强调叠加（图标按钮 hover）。
  ///
  /// `--dsw-alias-interactive-bg-hover-accent` → light `$rgba(38, 49, 72, 0.14)` = #263148 14% / dark `$rgba(255, 255, 255, 0.24)` = #FFFFFF 24%
  Color get hoverAccent;

  /// 危险悬停叠加。
  ///
  /// `--dsw-alias-interactive-bg-hover-danger` → light `$rgba(236, 19, 19, 0.05)` = #EC1313 5% / dark `$rgba(242, 90, 90, 0.15)` = #F25A5A 15%
  Color get hoverDanger;

  /// 按下 / 激活叠加。
  ///
  /// `--dsw-alias-interactive-bg-active` → light `$rgba(38, 49, 72, 0.1)` = #263148 10% / dark `$rgba(255, 255, 255, 0.14)` = #FFFFFF 14%
  Color get active;


  // ══ 按钮 Button ═══

  /// 主按钮填充。浅色纯黑，深色近白。
  ///
  /// `--dsw-alias-button-primary-fill` → light `var(--dsw-alias-brand-primary)` = #0F1115 / dark `var(--dsw-alias-brand-primary)` = #F9FAFB
  Color get buttonPrimaryFill;

  /// 主按钮悬停。
  ///
  /// `--dsw-alias-button-primary-hover` → light `var(--dsw-static-neutral-bluish-750)` = #43454A / dark `var(--dsw-static-neutral-bluish-100)` = #EBEEF2
  Color get buttonPrimaryHover;

  /// 主按钮禁用 / 弱化底。
  ///
  /// `--dsw-alias-button-primary-dimmed` → light `var(--dsw-static-neutral-bluish-100)` = #EBEEF2 / dark `var(--dsw-static-neutral-bluish-750)` = #43454A
  Color get buttonPrimaryDimmed;

  /// 对比按钮填充。
  ///
  /// `--dsw-alias-button-contrast-fill` → light `var(--dsw-static-neutral-bluish-700)` = #61666B / dark `var(--dsw-static-neutral-bluish-50)` = #F9FAFB
  Color get buttonContrastFill;

  /// 浮起按钮填充。
  ///
  /// `--dsw-alias-button-elevated-fill` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-750)` = #43454A
  Color get buttonElevatedFill;

  /// 浮动按钮（工具条）填充。
  ///
  /// `--dsw-alias-button-floating-fill` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-850)` = #2C2C2E
  Color get buttonFloatingFill;

  /// 浮动按钮悬停。
  ///
  /// `--dsw-alias-button-floating-hover` → light `var(--dsw-static-neutral-bluish-75)` = #F1F3F5 / dark `var(--dsw-static-neutral-bluish-800)` = #353638
  Color get buttonFloatingHover;

  /// 幽灵按钮激活底（图标按钮选中）。
  ///
  /// `--dsw-alias-button-ghost-active-fill` → light `var(--dsw-static-neutral-bluish-100)` = #EBEEF2 / dark `var(--dsw-static-neutral-bluish-750)` = #43454A
  Color get buttonGhostActiveFill;

  /// 幽灵按钮激活悬停。
  ///
  /// `--dsw-alias-button-ghost-active-hover` → light `var(--dsw-static-neutral-bluish-150)` = #E9ECF2 / dark `var(--dsw-static-neutral-bluish-700)` = #61666B
  Color get buttonGhostActiveHover;

  /// 幽灵按钮激活描边。
  ///
  /// `--dsw-alias-button-ghost-active-border` → light `var(--dsw-static-neutral-bluish-500)` = #979DA6 / dark `var(--dsw-static-neutral-bluish-600)` = #81858C
  Color get buttonGhostActiveBorder;

  /// 信息按钮填充（deepseek 蓝）。
  ///
  /// `--dsw-alias-button-info-fill` → light `var(--dsw-static-deepseek-500)` = #4176E6 / dark `var(--dsw-static-deepseek-400)` = #7AAAFF
  Color get buttonInfoFill;

  /// 信息按钮悬停。
  ///
  /// `--dsw-alias-button-info-hover` → light `var(--dsw-static-deepseek-400)` = #7AAAFF / dark `var(--dsw-static-deepseek-500)` = #4176E6
  Color get buttonInfoHover;

  /// 工具栏半透明按钮底。
  ///
  /// `--dsw-alias-button-tool-bar-fill` → light `$rgba(84, 85, 87, 0.5)` = #545557 50% / dark `$rgba(84, 85, 87, 0.5)` = #545557 50%
  Color get buttonToolBarFill;

  /// 工具栏半透明按钮悬停底。
  ///
  /// `--dsw-alias-button-tool-bar-hover` → light `$rgba(84, 85, 87, 0.6)` = #545557 60% / dark `$rgba(84, 85, 87, 0.6)` = #545557 60%
  Color get buttonToolBarHover;

  /// 工具栏按钮不可见态底（截图工具条）。
  ///
  /// `--dsw-alias-button-tool-bar-fill-invisible` → light `$rgba(31, 31, 31, 0.36)` = #1F1F1F 36% / dark `$rgba(31, 31, 31, 0.36)` = #1F1F1F 36%
  Color get buttonToolBarFillInvisible;


  // ══ 品牌与语义色 Brand & semantic ═══

  /// 品牌主色。浅色取近黑，深色取近白（与 M3 primary 一致）。
  ///
  /// `--dsw-alias-brand-primary` → light `var(--dsw-static-neutral-bluish-1000)` = #0F1115 / dark `var(--dsw-static-neutral-bluish-50)` = #F9FAFB
  Color get brandPrimary;

  /// 品牌反色。
  ///
  /// `--dsw-alias-brand-primary-invert` → light `var(--dsw-static-neutral-bluish-1000)` = #0F1115 / dark `var(--dsw-static-neutral-bluish-50)` = #F9FAFB
  Color get brandPrimaryInvert;

  /// 开关轨道色（= brandPrimary，黑轨道 / 白轨道）。
  ///
  /// `--dsw-alias-brand-primary` → light `var(--dsw-static-neutral-bluish-1000)` = #0F1115 / dark `var(--dsw-static-neutral-bluish-50)` = #F9FAFB
  Color get switchTrack;

  /// 开关滑块色。
  ///
  /// `--dsw-alias-switch-thumb` → light `var(--dsw-static-neutral-bluish-00)` = #FFFFFF / dark `var(--dsw-static-neutral-bluish-400)` = #ADB2B8
  Color get switchThumb;

  /// 强调色 / 业务蓝（聚焦环也用它）。
  ///
  /// `--dsw-alias-state-business-primary` → light `var(--dsw-static-deepseek-500)` = #4176E6 / dark `var(--dsw-static-deepseek-400)` = #7AAAFF
  Color get accent;

  /// 强调色的浅底（选中标签胶囊）。
  ///
  /// `--dsw-alias-state-business-tertiary` → light `var(--dsw-static-deepseek-100)` = #E4EDFD / dark `var(--dsw-static-deepseek-800)` = #34415B
  Color get accentTertiary;

  /// 成功主色。
  ///
  /// `--dsw-alias-state-success-primary` → light `var(--dsw-static-green-500)` = #22C55E / dark `var(--dsw-static-green-500)` = #22C55E
  Color get success;

  /// 成功次色。
  ///
  /// `--dsw-alias-state-success-secondary` → light `var(--dsw-static-green-400)` = #4ED17E / dark `var(--dsw-static-green-400)` = #4ED17E
  Color get successSecondary;

  /// 成功浅底。
  ///
  /// `--dsw-alias-state-success-tertiary` → light `var(--dsw-static-green-100)` = #E6FAED / dark `var(--dsw-static-green-900)` = #233C2C
  Color get successTertiary;

  /// 错误主色。
  ///
  /// `--dsw-alias-state-error-primary` → light `var(--dsw-static-red-600)` = #EC1313 / dark `var(--dsw-static-red-400)` = #F25A5A
  Color get error;

  /// 错误次色。
  ///
  /// `--dsw-alias-state-error-secondary` → light `var(--dsw-static-red-400)` = #F25A5A / dark `var(--dsw-static-red-400)` = #F25A5A
  Color get errorSecondary;

  /// 警告主色。
  ///
  /// `--dsw-alias-state-warn-primary` → light `var(--dsw-static-amber-500)` = #F59E0B / dark `var(--dsw-static-amber-500)` = #F59E0B
  Color get warning;

  /// 警告次色。
  ///
  /// `--dsw-alias-state-warn-secondary` → light `var(--dsw-static-amber-400)` = #F7AD31 / dark `var(--dsw-static-amber-400)` = #F7AD31
  Color get warningSecondary;

  /// 警告文字色（琥珀 600）。
  ///
  /// `--dsw-alias-state-warn-label` → light `var(--dsw-static-amber-600)` = #DD8629 / dark `var(--dsw-static-amber-600)` = #DD8629
  Color get warningLabel;

  /// 空闲 / 未运行状态点。
  ///
  /// `--dsw-alias-state-idle-primary` → light `var(--dsw-static-neutral-300)` = #D4D4D4 / dark `var(--dsw-static-neutral-600)` = #545557
  Color get idle;

  /// 完成状态（紫色）。
  ///
  /// `--dsw-alias-state-done-primary` → light `var(--dsw-static-violet-600)` = #7C3AED / dark `var(--dsw-static-violet-400)` = #A78BFA
  Color get done;

  /// 滚动条滑块。
  ///
  /// `--dsw-alias-scrollbar-bg-l1` → light `var(--dsw-static-neutral-200)` = #E5E5E5 / dark `var(--dsw-static-neutral-700)` = #3C3C3D
  Color get scrollbarThumb;

  /// 滚动条滑块悬停。
  ///
  /// `--dsw-alias-scrollbar-hover-l1` → light `var(--dsw-static-neutral-300)` = #D4D4D4 / dark `var(--dsw-static-neutral-600)` = #545557
  Color get scrollbarThumbHover;

  /// diff 新增行底色。
  ///
  /// `--dsw-alias-file-diff-added-bg` → light `$rgb(230, 244, 231)` = #E6F4E7 / dark `$rgb(31, 49, 36)` = #1F3124
  Color get diffAddedBg;

  /// diff 删除行底色。
  ///
  /// `--dsw-alias-file-diff-deleted-bg` → light `$rgb(252, 230, 226)` = #FCE6E2 / dark `$rgb(60, 31, 27)` = #3C1F1B
  Color get diffDeletedBg;

  // ══ 圆角 Radius ═══════════════════════════════════════════════════
  //
  // base.css `:root` 的几何令牌，浅深两套完全一致，故是 `static const`。

  /// `--dsw-radius-xs: 4px` — 小标签、内嵌 chip。
  static const double radiusXs = 4;

  /// `--dsw-radius-sm: 8px` — 图标按钮、小卡片。
  static const double radiusSm = 8;

  /// `--dsw-radius-md: 12px` — 输入框、按钮。
  static const double radiusMd = 12;

  /// `--dsw-radius-lg: 16px` — 卡片、内嵌面板。
  static const double radiusLg = 16;

  /// `--dsw-radius-xl: 20px` — 大卡片、抽屉。
  static const double radiusXl = 20;

  /// `--dsw-radius-panel: 28px` — 全屏面板 / 底部抽屉。
  static const double radiusPanel = 28;

  /// 全圆角（官方对胶囊、开关用 border-radius: 100%）。
  static const double radiusFull = 999;

  // ══ 线宽 / 图标 Stroke & icon ═════════════════════════════════════

  /// 常规描边宽度 1px（官方 `--dsw-alias-border-l2` 的默认用法）。
  static const double strokeWidth = 1;

  /// `ICON_REGULAR_STROKE = 1`，见 primitives 导出的常量。
  static const double iconStrokeRegular = 1;

  /// `ICON_MEDIUM_STROKE = 1.3`，选中/悬停时加粗的图标线宽。
  static const double iconStrokeMedium = 1.3;

  /// 官网图标原始画布 16×16（`ICON_SYMBOLS` 的 viewBox）。
  static const double iconSize = 16;

  /// 官方 16px 图标在侧边栏/设置行里的常用显示尺寸 20。
  static const double iconSizeLg = 20;

  /// 聚焦环宽度，`focus.css` 的 `--dsw-focus-ring-width: 2px`。
  static const double focusRingWidth = 2;

  // ══ 间距 Spacing ══════════════════════════════════════════════════
  //
  // 官方没有把间距做成 CSS 变量，这里取自组件 CSS 的高频值
  // （theme 包 4 个 module.css 统计：gap 8px×4、gap 4px×2、padding 16px×2 等）。

  static const double space2 = 2;
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;

  /// 页面左右边距（截图测得 20–24 CSS px）。
  static const double pagePadding = 20;

  /// 设置行最小高度（官方设置行 44–48 CSS px）。
  static const double rowMinHeight = 48;

  // ══ 动效 Motion ═══════════════════════════════════════════════════

  /// `--ds-transition-duration-fast: 0.1s`。
  static const Duration durationFast = Duration(milliseconds: 100);

  /// `--ds-transition-duration: 0.2s`。
  static const Duration durationBase = Duration(milliseconds: 200);

  /// `--ds-transition-duration-slow: 0.3s`。
  static const Duration durationSlow = Duration(milliseconds: 300);

  /// `--ds-ease-in-out: cubic-bezier(0.4, 0, 0.2, 1)`，即 Material 的
  /// [Curves.fastOutSlowIn] 的近亲；官方用的是标准 CSS ease-in-out 曲线。
  static const Curve easing = Curves.easeInOutCubic;

  // ══ 字号 / 行高 Typography ════════════════════════════════════════
  //
  // 来自 gradient-shadow-text.css 的 `--dsw-font-*` 组合令牌
  // （默认内容字号 14px，`--dsh-content-font-size` 可被用户设置覆盖，
  // 这里固定官方默认值 —— App 内如需跟随系统字号请走 MediaQuery）。

  /// `--dsw-font-xl-24`: 600 / 24px / 32px。
  static const double fontSizeXl = 24;
  static const double lineHeightXl = 32;

  /// `--dsw-font-l-20`: 500 / 20px / 28px。
  static const double fontSizeL = 20;
  static const double lineHeightL = 28;

  /// `--dsw-font-m-18`: 500 / 16px / 28px（注意官方该令牌字号实为 16）。
  static const double fontSizeM = 16;
  static const double lineHeightM = 28;

  /// `--dsw-font-base-16`: 400 / 16px / 24px。
  static const double fontSizeBase = 16;

  /// `--dsw-font-s-14`: 400 / 14px / 22px —— 官方正文默认。
  static const double fontSizeS = 14;
  static const double lineHeightS = 22;

  /// `--dsw-font-xs-13`: 400 / 13px / 20px。
  static const double fontSizeXs = 13;
  static const double lineHeightXs = 20;

  /// `--dsw-font-xxs-12`: 400 / 12px / 18px。
  static const double fontSizeXxs = 12;

  /// `--dsw-font-xxxs-11`: 400 / 11px / 14px（代码块）。
  static const double fontSizeXxxs = 11;

  /// 权重：官方 400 常规 / 500 中粗 / 600 半粗 / 700 粗。
  static const FontWeight weightRegular = FontWeight.w400;
  static const FontWeight weightMedium = FontWeight.w500;
  static const FontWeight weightSemiBold = FontWeight.w600;
  static const FontWeight weightBold = FontWeight.w700;

  /// 代码字体栈，官方 `--dsh-font-family-code-default`
  /// （刻意不带裸 `monospace`，否则 Windows 中文会掉到宋体）。
  static const List<String> fontFamilyCode = <String>[
    'SF Mono',
    'JetBrains Mono',
    'Fira Code',
    'Consolas',
    'Liberation Mono',
    'Menlo',
    'Courier',
    'PingFang SC',
    'Microsoft YaHei',
  ];
}

/// 浅色令牌实例（官方 `body { ... }` 的别名解析结果）。
final class DswLightTokens extends DswTokens {
  const DswLightTokens();

  @override
  final Color bgPrimary = const Color(0xFFFFFFFF);
  @override
  final Color bgLayer1 = const Color(0xFFFFFFFF);
  @override
  final Color bgLayer2 = const Color(0xFFFFFFFF);
  @override
  final Color bgLayer3 = const Color(0xFFFFFFFF);
  @override
  final Color bgOverlay = const Color(0xFFE9ECF2);
  @override
  final Color bgModulePlatform = const Color(0xFFF5F6F7);
  @override
  final Color bgMultiSelect = const Color(0xFFF5F6F7);
  @override
  final Color bgSelector = const Color(0xFFF5F6F7);
  @override
  final Color bgSidebar = const Color(0xFFF9FAFB);
  @override
  final Color bgMenu = const Color.fromRGBO(248, 249, 250, 0.94);
  @override
  final Color bgInputMajor = const Color(0xFFFFFFFF);
  @override
  final Color bgLoginInput = const Color(0xFFF9FAFB);
  @override
  final Color bgBubble = const Color(0xFFEDF3FE);
  @override
  final Color bgBubbleHighlight = const Color(0xFFD3E2FF);
  @override
  final Color bgCard = const Color(0xFFFAFAFA);
  @override
  final Color bgSettingsCard = const Color(0xFFFFFFFF);
  @override
  final Color bgCardHover = const Color(0xFFF5F5F5);
  @override
  final Color bgCardTile = const Color.fromRGBO(255, 255, 255, 0.5);
  @override
  final Color bgCodeBlock = const Color(0xFFF9FAFB);
  @override
  final Color bgCodeBlockBanner = const Color(0xFFF9FAFB);
  @override
  final Color bgInlineCode = const Color(0xFFFAFAFA);
  @override
  final Color bgMarkdownTag = const Color(0xFFF1F3F5);
  @override
  final Color bgDocumentPreview = const Color(0xFFEBEEF2);
  @override
  final Color bgIllustrationSurface = const Color(0xFFEDF0F4);
  @override
  final Color bgTooltip = const Color(0xFF2C2C2E);
  @override
  final Color bgToast = const Color(0xFF353638);
  @override
  final Color bgHovercard = const Color(0xFF2C2C2E);
  @override
  final Color bgSkeleton = const Color.fromRGBO(0, 0, 0, 0.04);
  @override
  final Color bgMask1 = const Color.fromRGBO(0, 0, 0, 0.24);
  @override
  final Color bgMask2 = const Color.fromRGBO(0, 0, 0, 0.12);
  @override
  final Color bgMask3 = const Color.fromRGBO(0, 0, 0, 0.48);
  @override
  final Color textPrimary = const Color(0xFF0F1115);
  @override
  final Color textSecondary = const Color(0xFF61666B);
  @override
  final Color textTertiary = const Color(0xFF81858C);
  @override
  final Color textCaption = const Color(0xFFADB2B8);
  @override
  final Color textDimmed = const Color(0xFFE1E5EE);
  @override
  final Color textOnColor = const Color(0xFFFFFFFF);
  @override
  final Color textOnPrimaryFill = const Color(0xFFFFFFFF);
  @override
  final Color textInverted = const Color(0xFFFFFFFF);
  @override
  final Color textPrimaryBluish = const Color(0xFF0E3074);
  @override
  final Color textMenuIcon = const Color(0xFF353638);
  @override
  final Color textTooltip = const Color(0xFFFFFFFF);
  @override
  final Color textHovercard = const Color(0xFFFFFFFF);
  @override
  final Color link = const Color(0xFF4176E6);
  @override
  final Color borderL1 = const Color.fromRGBO(0, 0, 0, 0.04);
  @override
  final Color borderL2 = const Color.fromRGBO(0, 0, 0, 0.1);
  @override
  final Color borderL2Thin = const Color.fromRGBO(0, 0, 0, 0.1);
  @override
  final Color borderL3 = const Color.fromRGBO(0, 0, 0, 0.12);
  @override
  final Color borderL4 = const Color.fromRGBO(0, 0, 0, 0.16);
  @override
  final Color borderSelected = const Color(0xFFADB2B8);
  @override
  final Color borderInverted = const Color.fromRGBO(0, 0, 0, 0.0);
  @override
  final Color borderInverted2 = const Color.fromRGBO(0, 0, 0, 0.0);
  @override
  final Color borderSettingsCard = const Color.fromRGBO(0, 0, 0, 0.16);
  @override
  final Color hover = const Color.fromRGBO(38, 49, 72, 0.06);
  @override
  final Color hoverSolid = const Color(0xFFF1F3F5);
  @override
  final Color hoverAccent = const Color.fromRGBO(38, 49, 72, 0.14);
  @override
  final Color hoverDanger = const Color.fromRGBO(236, 19, 19, 0.05);
  @override
  final Color active = const Color.fromRGBO(38, 49, 72, 0.1);
  @override
  final Color buttonPrimaryFill = const Color(0xFF0F1115);
  @override
  final Color buttonPrimaryHover = const Color(0xFF43454A);
  @override
  final Color buttonPrimaryDimmed = const Color(0xFFEBEEF2);
  @override
  final Color buttonContrastFill = const Color(0xFF61666B);
  @override
  final Color buttonElevatedFill = const Color(0xFFFFFFFF);
  @override
  final Color buttonFloatingFill = const Color(0xFFFFFFFF);
  @override
  final Color buttonFloatingHover = const Color(0xFFF1F3F5);
  @override
  final Color buttonGhostActiveFill = const Color(0xFFEBEEF2);
  @override
  final Color buttonGhostActiveHover = const Color(0xFFE9ECF2);
  @override
  final Color buttonGhostActiveBorder = const Color(0xFF979DA6);
  @override
  final Color buttonInfoFill = const Color(0xFF4176E6);
  @override
  final Color buttonInfoHover = const Color(0xFF7AAAFF);
  @override
  final Color buttonToolBarFill = const Color.fromRGBO(84, 85, 87, 0.5);
  @override
  final Color buttonToolBarHover = const Color.fromRGBO(84, 85, 87, 0.6);
  @override
  final Color buttonToolBarFillInvisible = const Color.fromRGBO(31, 31, 31, 0.36);
  @override
  final Color brandPrimary = const Color(0xFF0F1115);
  @override
  final Color brandPrimaryInvert = const Color(0xFF0F1115);
  @override
  final Color switchTrack = const Color(0xFF0F1115);
  @override
  final Color switchThumb = const Color(0xFFFFFFFF);
  @override
  final Color accent = const Color(0xFF4176E6);
  @override
  final Color accentTertiary = const Color(0xFFE4EDFD);
  @override
  final Color success = const Color(0xFF22C55E);
  @override
  final Color successSecondary = const Color(0xFF4ED17E);
  @override
  final Color successTertiary = const Color(0xFFE6FAED);
  @override
  final Color error = const Color(0xFFEC1313);
  @override
  final Color errorSecondary = const Color(0xFFF25A5A);
  @override
  final Color warning = const Color(0xFFF59E0B);
  @override
  final Color warningSecondary = const Color(0xFFF7AD31);
  @override
  final Color warningLabel = const Color(0xFFDD8629);
  @override
  final Color idle = const Color(0xFFD4D4D4);
  @override
  final Color done = const Color(0xFF7C3AED);
  @override
  final Color scrollbarThumb = const Color(0xFFE5E5E5);
  @override
  final Color scrollbarThumbHover = const Color(0xFFD4D4D4);
  @override
  final Color diffAddedBg = const Color(0xFFE6F4E7);
  @override
  final Color diffDeletedBg = const Color(0xFFFCE6E2);
}

/// 深色令牌实例（官方 `body[data-ds-dark-theme] { ... }` 的别名解析结果）。
final class DswDarkTokens extends DswTokens {
  const DswDarkTokens();

  @override
  final Color bgPrimary = const Color(0xFF151517);
  @override
  final Color bgLayer1 = const Color(0xFF232324);
  @override
  final Color bgLayer2 = const Color(0xFF2C2C2E);
  @override
  final Color bgLayer3 = const Color(0xFF353638);
  @override
  final Color bgOverlay = const Color(0xFF61666B);
  @override
  final Color bgModulePlatform = const Color(0xFF353638);
  @override
  final Color bgMultiSelect = const Color(0xFF212123);
  @override
  final Color bgSelector = const Color(0xFF353638);
  @override
  final Color bgSidebar = const Color(0xFF1B1B1C);
  @override
  final Color bgMenu = const Color.fromRGBO(48, 49, 54, 0.94);
  @override
  final Color bgInputMajor = const Color(0xFF2C2C2E);
  @override
  final Color bgLoginInput = const Color(0xFF1B1B1C);
  @override
  final Color bgBubble = const Color(0xFF2C2C2E);
  @override
  final Color bgBubbleHighlight = const Color(0xFF43454A);
  @override
  final Color bgCard = const Color(0xFF212123);
  @override
  final Color bgSettingsCard = const Color(0xFF2C2C2E);
  @override
  final Color bgCardHover = const Color(0xFF292929);
  @override
  final Color bgCardTile = const Color.fromRGBO(255, 255, 255, 0.05);
  @override
  final Color bgCodeBlock = const Color(0xFF1B1B1C);
  @override
  final Color bgCodeBlockBanner = const Color(0xFF2C2C2E);
  @override
  final Color bgInlineCode = const Color(0xFF292929);
  @override
  final Color bgMarkdownTag = const Color(0xFF2C2C2E);
  @override
  final Color bgDocumentPreview = const Color(0xFF151517);
  @override
  final Color bgIllustrationSurface = const Color(0xFF61666B);
  @override
  final Color bgTooltip = const Color(0xFF43454A);
  @override
  final Color bgToast = const Color(0xFF43454A);
  @override
  final Color bgHovercard = const Color(0xFF2C2C2E);
  @override
  final Color bgSkeleton = const Color.fromRGBO(255, 255, 255, 0.08);
  @override
  final Color bgMask1 = const Color.fromRGBO(0, 0, 0, 0.5);
  @override
  final Color bgMask2 = const Color.fromRGBO(0, 0, 0, 0.2);
  @override
  final Color bgMask3 = const Color.fromRGBO(0, 0, 0, 0.48);
  @override
  final Color textPrimary = const Color(0xFFF9FAFB);
  @override
  final Color textSecondary = const Color(0xFFCFD3D6);
  @override
  final Color textTertiary = const Color(0xFFADB2B8);
  @override
  final Color textCaption = const Color(0xFF81858C);
  @override
  final Color textDimmed = const Color(0xFF43454A);
  @override
  final Color textOnColor = const Color(0xFFFFFFFF);
  @override
  final Color textOnPrimaryFill = const Color(0xFF0F1115);
  @override
  final Color textInverted = const Color(0xFF353638);
  @override
  final Color textPrimaryBluish = const Color(0xFFF9FAFB);
  @override
  final Color textMenuIcon = const Color(0xFFEBEEF2);
  @override
  final Color textTooltip = const Color(0xFFFFFFFF);
  @override
  final Color textHovercard = const Color(0xFFFFFFFF);
  @override
  final Color link = const Color(0xFF7AAAFF);
  @override
  final Color borderL1 = const Color.fromRGBO(255, 255, 255, 0.06);
  @override
  final Color borderL2 = const Color.fromRGBO(255, 255, 255, 0.12);
  @override
  final Color borderL2Thin = const Color.fromRGBO(255, 255, 255, 0.06);
  @override
  final Color borderL3 = const Color.fromRGBO(255, 255, 255, 0.16);
  @override
  final Color borderL4 = const Color.fromRGBO(255, 255, 255, 0.2);
  @override
  final Color borderSelected = const Color(0xFFADB2B8);
  @override
  final Color borderInverted = const Color.fromRGBO(255, 255, 255, 0.06);
  @override
  final Color borderInverted2 = const Color.fromRGBO(255, 255, 255, 0.08);
  @override
  final Color borderSettingsCard = const Color.fromRGBO(255, 255, 255, 0.2);
  @override
  final Color hover = const Color.fromRGBO(255, 255, 255, 0.08);
  @override
  final Color hoverSolid = const Color(0xFF353638);
  @override
  final Color hoverAccent = const Color.fromRGBO(255, 255, 255, 0.24);
  @override
  final Color hoverDanger = const Color.fromRGBO(242, 90, 90, 0.15);
  @override
  final Color active = const Color.fromRGBO(255, 255, 255, 0.14);
  @override
  final Color buttonPrimaryFill = const Color(0xFFF9FAFB);
  @override
  final Color buttonPrimaryHover = const Color(0xFFEBEEF2);
  @override
  final Color buttonPrimaryDimmed = const Color(0xFF43454A);
  @override
  final Color buttonContrastFill = const Color(0xFFF9FAFB);
  @override
  final Color buttonElevatedFill = const Color(0xFF43454A);
  @override
  final Color buttonFloatingFill = const Color(0xFF2C2C2E);
  @override
  final Color buttonFloatingHover = const Color(0xFF353638);
  @override
  final Color buttonGhostActiveFill = const Color(0xFF43454A);
  @override
  final Color buttonGhostActiveHover = const Color(0xFF61666B);
  @override
  final Color buttonGhostActiveBorder = const Color(0xFF81858C);
  @override
  final Color buttonInfoFill = const Color(0xFF7AAAFF);
  @override
  final Color buttonInfoHover = const Color(0xFF4176E6);
  @override
  final Color buttonToolBarFill = const Color.fromRGBO(84, 85, 87, 0.5);
  @override
  final Color buttonToolBarHover = const Color.fromRGBO(84, 85, 87, 0.6);
  @override
  final Color buttonToolBarFillInvisible = const Color.fromRGBO(31, 31, 31, 0.36);
  @override
  final Color brandPrimary = const Color(0xFFF9FAFB);
  @override
  final Color brandPrimaryInvert = const Color(0xFFF9FAFB);
  @override
  final Color switchTrack = const Color(0xFFF9FAFB);
  @override
  final Color switchThumb = const Color(0xFFADB2B8);
  @override
  final Color accent = const Color(0xFF7AAAFF);
  @override
  final Color accentTertiary = const Color(0xFF34415B);
  @override
  final Color success = const Color(0xFF22C55E);
  @override
  final Color successSecondary = const Color(0xFF4ED17E);
  @override
  final Color successTertiary = const Color(0xFF233C2C);
  @override
  final Color error = const Color(0xFFF25A5A);
  @override
  final Color errorSecondary = const Color(0xFFF25A5A);
  @override
  final Color warning = const Color(0xFFF59E0B);
  @override
  final Color warningSecondary = const Color(0xFFF7AD31);
  @override
  final Color warningLabel = const Color(0xFFDD8629);
  @override
  final Color idle = const Color(0xFF545557);
  @override
  final Color done = const Color(0xFFA78BFA);
  @override
  final Color scrollbarThumb = const Color(0xFF3C3C3D);
  @override
  final Color scrollbarThumbHover = const Color(0xFF545557);
  @override
  final Color diffAddedBg = const Color(0xFF1F3124);
  @override
  final Color diffDeletedBg = const Color(0xFF3C1F1B);
}
