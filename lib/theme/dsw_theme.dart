/// 用 [DswTokens] 构造 Material 3 的 [ThemeData]。
///
/// 目标：让 Flutter 端的颜色/圆角/字号与官方 DSH Web 保持一致，
/// 因此 [ColorScheme] 是**手工写死**的（不走 `fromSeed`，否则品牌蓝会被
/// Material 的色相算法改写），语义槽位映射见下方注释。
///
/// 字体：中文一律走系统默认，**不指定 fontFamily**（官方 Web 的
/// `-apple-system / PingFang SC / Microsoft YaHei` 栈在安卓上无意义，
/// 交给系统与 `TextTheme` 的字重/行高即可）。代码块若需要等宽，
/// 用 [DswTokens.fontFamilyCode]。
library;

// material_ui 由 Flutter SDK 传递引入，本目录不改 pubspec，故屏蔽该 lint。
// ignore_for_file: depend_on_referenced_packages

import 'package:material_ui/material_ui.dart';

import 'dsw_tokens.dart';

/// 构造一套 DSH 风格的 Material 3 主题。
///
/// ```dart
/// MaterialApp(
///   theme: buildDswTheme(Brightness.light),
///   darkTheme: buildDswTheme(Brightness.dark),
///   themeMode: ThemeMode.system,
/// );
/// ```
ThemeData buildDswTheme(Brightness brightness) {
  final DswTokens t = DswTokens.of(brightness);
  final bool isDark = brightness == Brightness.dark;

  final ColorScheme scheme = _colorScheme(t, brightness);
  final TextTheme text = _textTheme(t);

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,

    // ── 根级颜色 ──────────────────────────────────────────────────
    scaffoldBackgroundColor: t.bgPrimary,
    canvasColor: t.bgPrimary,
    cardColor: t.bgCard,
    dividerColor: t.borderL2,
    shadowColor: const Color(0xFF000000),

    // 交互反馈：官方 hover 是 6% / 8% 叠加，Material 的 splash 用更亮的版本。
    hoverColor: t.hover,
    focusColor: t.hoverAccent,
    highlightColor: t.active,
    // 官方主按钮是纯黑（浅色）/ 近白（深色），splash 用中性灰。
    splashColor: t.borderL3,

    textTheme: text,
    primaryTextTheme: text,
    iconTheme: IconThemeData(color: t.textPrimary, size: DswTokens.iconSizeLg),

    // ── 组件主题 ──────────────────────────────────────────────────
    appBarTheme: AppBarThemeData(
      backgroundColor: t.bgPrimary,
      foregroundColor: t.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge?.copyWith(color: t.textPrimary),
      iconTheme: IconThemeData(color: t.textPrimary, size: DswTokens.iconSizeLg),
      actionsIconTheme: IconThemeData(
        color: t.textPrimary,
        size: DswTokens.iconSizeLg,
      ),
    ),

    cardTheme: CardThemeData(
      color: t.bgCard,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DswTokens.radiusLg),
        // 官方卡片：白底 + 1px 浅灰描边，没有阴影。
        side: BorderSide(color: t.borderL2, width: DswTokens.strokeWidth),
      ),
    ),

    dividerTheme: DividerThemeData(
      color: t.borderL2,
      thickness: DswTokens.strokeWidth,
      space: DswTokens.strokeWidth,
    ),

    // 设置行：左标题右控件，行间 1px 分割线。
    listTileTheme: ListTileThemeData(
      iconColor: t.textMenuIcon,
      textColor: t.textPrimary,
      titleTextStyle: text.bodyLarge?.copyWith(color: t.textPrimary),
      subtitleTextStyle: text.bodySmall?.copyWith(color: t.textSecondary),
      tileColor: Colors.transparent,
      selectedTileColor: t.hover,
      selectedColor: t.textPrimary,
      contentPadding: EdgeInsets.symmetric(horizontal: DswTokens.pagePadding),
      minTileHeight: DswTokens.rowMinHeight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DswTokens.radiusSm),
      ),
    ),

    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: t.bgInputMajor,
      isDense: true,
      contentPadding: EdgeInsets.symmetric(
        horizontal: DswTokens.space12,
        vertical: DswTokens.space12,
      ),
      hintStyle: text.bodyMedium?.copyWith(color: t.textDimmed),
      labelStyle: text.bodyMedium?.copyWith(color: t.textSecondary),
      prefixIconColor: t.textTertiary,
      suffixIconColor: t.textTertiary,
      border: _inputBorder(t.borderL2),
      enabledBorder: _inputBorder(t.borderL2),
      focusedBorder: _inputBorder(t.accent, width: 1.5),
      errorBorder: _inputBorder(t.error),
      focusedErrorBorder: _inputBorder(t.error, width: 1.5),
      disabledBorder: _inputBorder(t.borderL1),
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        // 官方主按钮：纯黑实心 + 白字，圆角 10（这里取 token 的 radiusMd）。
        backgroundColor: t.buttonPrimaryFill,
        // 浅色黑底白字、深色白底深字 —— 必须用 textOnPrimaryFill，
        // 用 textOnColor（恒白）会在深色模式下白底白字。
        foregroundColor: t.textOnPrimaryFill,
        disabledBackgroundColor: t.buttonPrimaryDimmed,
        disabledForegroundColor: t.textDimmed,
        elevation: 0,
        minimumSize: const Size(0, 40),
        padding: EdgeInsets.symmetric(
          horizontal: DswTokens.space16,
          vertical: DswTokens.space8,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DswTokens.radiusMd),
        ),
        textStyle: text.labelLarge,
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        // 官方次按钮：白底 + 浅灰描边。
        backgroundColor: t.buttonElevatedFill,
        foregroundColor: t.textPrimary,
        side: BorderSide(color: t.borderL2, width: DswTokens.strokeWidth),
        elevation: 0,
        minimumSize: const Size(0, 40),
        padding: EdgeInsets.symmetric(
          horizontal: DswTokens.space16,
          vertical: DswTokens.space8,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DswTokens.radiusMd),
        ),
        textStyle: text.labelLarge,
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.textPrimary,
        minimumSize: const Size(0, 36),
        padding: EdgeInsets.symmetric(
          horizontal: DswTokens.space8,
          vertical: DswTokens.space4,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DswTokens.radiusSm),
        ),
        textStyle: text.labelLarge,
      ),
    ),

    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: t.textMenuIcon,
        highlightColor: t.hover,
        minimumSize: const Size(36, 36),
        padding: EdgeInsets.all(DswTokens.space8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DswTokens.radiusSm),
        ),
      ),
    ),

    switchTheme: SwitchThemeData(
      // 官方开关：黑色轨道 + 白色滑块（深色相反）。
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return t.switchThumb;
        return isDark ? t.textSecondary : t.bgPrimary;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return t.switchTrack;
        return t.bgModulePlatform;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.transparent
            : t.borderL2,
      ),
      trackOutlineWidth: const WidgetStatePropertyAll<double>(
        DswTokens.strokeWidth,
      ),
    ),

    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? t.brandPrimary
            : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll<Color>(t.textOnPrimaryFill),
      side: BorderSide(color: t.borderL3, width: DswTokens.strokeWidth + 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DswTokens.radiusXs),
      ),
    ),

    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? t.brandPrimary
            : t.borderL3,
      ),
    ),

    chipTheme: ChipThemeData(
      backgroundColor: t.bgMarkdownTag,
      selectedColor: t.accentTertiary,
      disabledColor: t.bgModulePlatform,
      side: BorderSide.none,
      labelStyle: text.labelMedium?.copyWith(color: t.textSecondary),
      secondaryLabelStyle: text.labelMedium?.copyWith(color: t.accent),
      padding: EdgeInsets.symmetric(
        horizontal: DswTokens.space8,
        vertical: DswTokens.space2,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DswTokens.radiusFull),
      ),
    ),

    tabBarTheme: TabBarThemeData(
      // 官方下划线型 Tab：选中黑字 + 黑色下划线，未选中中灰。
      labelColor: t.textPrimary,
      unselectedLabelColor: t.textSecondary,
      labelStyle: text.labelLarge,
      unselectedLabelStyle: text.labelLarge,
      indicatorColor: t.textPrimary,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: t.borderL2,
      overlayColor: WidgetStatePropertyAll<Color>(t.hover),
    ),

    dialogTheme: DialogThemeData(
      backgroundColor: t.bgLayer2,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DswTokens.radiusXl),
      ),
      titleTextStyle: text.titleLarge?.copyWith(color: t.textPrimary),
      contentTextStyle: text.bodyMedium?.copyWith(color: t.textSecondary),
      barrierColor: t.bgMask1,
    ),

    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.bgLayer1,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalBarrierColor: t.bgMask1,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(DswTokens.radiusPanel),
        ),
      ),
    ),

    popupMenuTheme: PopupMenuThemeData(
      color: t.bgMenu,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      textStyle: text.bodyMedium?.copyWith(color: t.textPrimary),
      iconColor: t.textMenuIcon,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DswTokens.radiusMd),
        side: BorderSide(color: t.borderL2, width: DswTokens.strokeWidth),
      ),
    ),

    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(t.bgMenu),
        surfaceTintColor: const WidgetStatePropertyAll<Color>(
          Colors.transparent,
        ),
        elevation: const WidgetStatePropertyAll<double>(0),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(vertical: DswTokens.space4),
        ),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DswTokens.radiusMd),
            side: BorderSide(color: t.borderL2, width: DswTokens.strokeWidth),
          ),
        ),
      ),
    ),

    tooltipTheme: TooltipThemeData(
      // 官方 tooltip 是深色浮层 + 白字，与亮/暗主题无关。
      decoration: BoxDecoration(
        color: t.bgTooltip,
        borderRadius: BorderRadius.circular(DswTokens.radiusSm),
      ),
      textStyle: text.bodySmall?.copyWith(color: t.textTooltip),
      padding: EdgeInsets.symmetric(
        horizontal: DswTokens.space8,
        vertical: DswTokens.space4,
      ),
      waitDuration: DswTokens.durationSlow,
    ),

    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.bgToast,
      contentTextStyle: text.bodyMedium?.copyWith(color: t.textTooltip),
      actionTextColor: t.textTooltip,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DswTokens.radiusMd),
      ),
      insetPadding: EdgeInsets.all(DswTokens.space16),
    ),

    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.brandPrimary,
      linearTrackColor: t.bgSkeleton,
      circularTrackColor: t.bgSkeleton,
    ),

    sliderTheme: SliderThemeData(
      activeTrackColor: t.brandPrimary,
      inactiveTrackColor: t.bgModulePlatform,
      thumbColor: t.brandPrimary,
      overlayColor: t.hover,
      trackHeight: 2,
    ),

    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? t.scrollbarThumbHover
            : t.scrollbarThumb,
      ),
      thickness: const WidgetStatePropertyAll<double>(6),
      radius: const Radius.circular(DswTokens.radiusFull),
    ),

    searchBarTheme: SearchBarThemeData(
      backgroundColor: WidgetStatePropertyAll<Color>(t.bgModulePlatform),
      surfaceTintColor: const WidgetStatePropertyAll<Color>(
        Colors.transparent,
      ),
      elevation: const WidgetStatePropertyAll<double>(0),
      textStyle: WidgetStatePropertyAll<TextStyle?>(
        text.bodyMedium?.copyWith(color: t.textPrimary),
      ),
      hintStyle: WidgetStatePropertyAll<TextStyle?>(
        text.bodyMedium?.copyWith(color: t.textTertiary),
      ),
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DswTokens.radiusMd),
        ),
      ),
      padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
        EdgeInsets.symmetric(horizontal: DswTokens.space12),
      ),
    ),

    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.accent,
      selectionColor: t.accentTertiary,
      selectionHandleColor: t.accent,
    ),

    // 去掉 Material 的水波纹，官方 Web 的反馈是纯色 hover/active 叠加。
    splashFactory: NoSplash.splashFactory,
  );
}

/// 把 token 映射到 M3 语义槽位。
///
/// 关键取舍：
/// - `primary` 用 `brandPrimary`（浅色近黑、深色近白），因为官方主按钮就是纯黑；
///   品牌蓝放在 `tertiary` 与 `secondary`，避免 M3 把主色算成蓝色。
/// - `surface` / `surfaceContainer*` 对齐官方 `bg-layer-1..3` 的四级浮层。
ColorScheme _colorScheme(DswTokens t, Brightness brightness) {
  return ColorScheme(
    brightness: brightness,
    primary: t.brandPrimary,
    onPrimary: t.textOnPrimaryFill,
    primaryContainer: t.buttonPrimaryDimmed,
    onPrimaryContainer: t.textPrimary,
    secondary: t.accent,
    onSecondary: t.textOnColor,
    secondaryContainer: t.accentTertiary,
    onSecondaryContainer: t.textPrimary,
    tertiary: t.accent,
    onTertiary: t.textOnColor,
    tertiaryContainer: t.accentTertiary,
    onTertiaryContainer: t.textPrimary,
    error: t.error,
    onError: t.textOnColor,
    errorContainer: t.errorSecondary.withValues(alpha: 0.16),
    onErrorContainer: t.error,
    surface: t.bgPrimary,
    onSurface: t.textPrimary,
    surfaceDim: t.bgDocumentPreview,
    surfaceBright: t.bgLayer1,
    surfaceContainerLowest: t.bgPrimary,
    surfaceContainerLow: t.bgLayer1,
    surfaceContainer: t.bgLayer2,
    surfaceContainerHigh: t.bgLayer3,
    surfaceContainerHighest: t.bgModulePlatform,
    onSurfaceVariant: t.textSecondary,
    outline: t.borderL2,
    outlineVariant: t.borderL1,
    shadow: const Color(0xFF000000),
    scrim: t.bgMask3,
    inverseSurface: t.bgToast,
    onInverseSurface: t.textTooltip,
    inversePrimary: t.brandPrimaryInvert,
    surfaceTint: Colors.transparent,
  );
}

/// 官方 `--dsw-font-*` 组合令牌 → M3 [TextTheme]。
///
/// 不设 `fontFamily`（中文走系统）；只固定字号 / 行高 / 字重。
TextTheme _textTheme(DswTokens t) {
  // 官方正文 14/22（--dsw-font-s-14），小字 13/20，极小 12/18。
  TextStyle s(double size, double height, FontWeight weight, Color color) =>
      TextStyle(
        fontSize: size,
        height: height / size,
        fontWeight: weight,
        color: color,
        // 不指定 letterSpacing：官方 Web 也没设，保持系统默认。
      );

  final Color primary = t.textPrimary;
  final Color secondary = t.textSecondary;

  return TextTheme(
    // display：极少用，沿用官方最大字号层级（24/32 之上按 1.25 倍放大）。
    displayLarge: s(36, 44, DswTokens.weightSemiBold, primary),
    displayMedium: s(32, 40, DswTokens.weightSemiBold, primary),
    displaySmall: s(28, 36, DswTokens.weightSemiBold, primary),

    // headline：--dsw-font-xl-24 (600/24/32) 与 --dsw-font-l-20 (500/20/28)。
    headlineLarge: s(24, 32, DswTokens.weightSemiBold, primary),
    headlineMedium: s(20, 28, DswTokens.weightMedium, primary),
    headlineSmall: s(20, 28, DswTokens.weightMedium, primary),

    // title：--dsw-font-m-18（实际 16/28，500）与 --dsw-font-base-strong-16。
    titleLarge: s(16, 28, DswTokens.weightMedium, primary),
    titleMedium: s(16, 24, DswTokens.weightMedium, primary),
    titleSmall: s(14, 22, DswTokens.weightMedium, primary),

    // body：--dsw-font-s-14 (14/22) 与 --dsw-font-xs-13 (13/20)。
    // 注意 bodyMedium 是 Flutter 里 `Text` 的默认样式（DefaultTextStyle 取它），
    // 所以必须用主文字色；把它设成灰色会让所有未显式指定颜色的 Text 变浅。
    bodyLarge: s(14, 22, DswTokens.weightRegular, primary),
    bodyMedium: s(14, 22, DswTokens.weightRegular, primary),
    bodySmall: s(13, 20, DswTokens.weightRegular, secondary),

    // label：--dsw-font-xs-strong-13 / --dsw-font-xxs-strong-12 / 11/14。
    labelLarge: s(13, 20, DswTokens.weightMedium, primary),
    labelMedium: s(12, 18, DswTokens.weightMedium, secondary),
    labelSmall: s(11, 14, DswTokens.weightMedium, t.textTertiary),
  );
}

OutlineInputBorder _inputBorder(Color color, {double width = DswTokens.strokeWidth}) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(DswTokens.radiusMd),
    borderSide: BorderSide(color: color, width: width),
  );
}
