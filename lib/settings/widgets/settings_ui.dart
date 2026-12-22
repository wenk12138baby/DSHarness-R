/// 设置页的共享骨架组件：页头、卡片、行、空态。
///
/// 尺寸与颜色**全部**取自 [DswTokens] / [DswIcons]，与官方设置面板
/// （`dsh-client-ui-settings` 的 `.panel` / `.navCell` / `.options`，见规格 §5.2）
/// 对应：
/// - 标题字号 `--dsw-font-l-20`，页面左右留白 20（`.options` 的 24 取 token 的 20）；
/// - 设置行最小高度 48（官方 44–48）；
/// - 卡片背景 `--dsw-alias-settings-card-fill`、描边 `--dsw-alias-settings-card-stroke`
///   （= borderL4，规格 §5.2 / §2 表格）。
library;

import 'package:material_ui/material_ui.dart';

import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';

/// 一个设置页的通用外壳：标题行（可选返回 / 关闭）+ 内容区。
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.trailing,
    this.showBack = false,
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final Widget body;

  /// 标题行右侧、关闭按钮左边的附加控件。
  final Widget? trailing;

  /// 是否显示返回箭头（二级页用）。
  final bool showBack;

  /// 关闭动作；为 null 时 `Navigator.maybePop()`。
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final pop = onClose ?? () => Navigator.of(context).maybePop();
    return Scaffold(
      backgroundColor: t.bgPrimary,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DswTokens.space12,
                DswTokens.space12,
                DswTokens.space4,
                DswTokens.space4,
              ),
              child: Row(
                children: [
                  if (showBack)
                    IconButton(
                      tooltip: '返回',
                      onPressed: pop,
                      icon: DswIcon(DswIcons.chevronLeft, size: 18, color: t.textPrimary),
                    )
                  else
                    const SizedBox(width: DswTokens.space8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: DswTokens.fontSizeL,
                            fontWeight: DswTokens.weightSemiBold,
                            color: t.textPrimary,
                            height: 1.3,
                          ),
                        ),
                        if (subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: DswTokens.space2),
                            child: Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: DswTokens.fontSizeXs,
                                color: t.textSecondary,
                                height: 1.4,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  ?trailing,
                  IconButton(
                    tooltip: '关闭',
                    onPressed: pop,
                    icon: DswIcon(DswIcons.close, size: 18, color: t.textPrimary),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// 内容区的标准内边距（官方 `.options { padding: 0 24px 24px }` → token 20）。
EdgeInsets get kSettingsBodyPadding => const EdgeInsets.fromLTRB(
  DswTokens.pagePadding,
  0,
  DswTokens.pagePadding,
  DswTokens.space24,
);

/// 白底 + 1px 描边的设置卡片（官方 `.card`）。
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.child, this.padding, this.margin});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Container(
      margin: margin ?? const EdgeInsets.only(bottom: DswTokens.space12),
      padding: padding ?? const EdgeInsets.symmetric(horizontal: DswTokens.space16),
      decoration: BoxDecoration(
        color: t.bgSettingsCard,
        borderRadius: BorderRadius.circular(DswTokens.radiusLg),
        border: Border.all(color: t.borderSettingsCard, width: DswTokens.strokeWidth),
      ),
      child: child,
    );
  }
}

/// 设置分区内的小标题（官方 `h2.title` / 分组 `h3`）。
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({super.key, required this.title, this.subtitle, this.topPadding = true});

  final String title;
  final String? subtitle;
  final bool topPadding;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Padding(
      padding: EdgeInsets.only(
        top: topPadding ? DswTokens.space16 : 0,
        bottom: DswTokens.space8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: DswTokens.fontSizeM,
              fontWeight: DswTokens.weightSemiBold,
              color: t.textPrimary,
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: DswTokens.space4),
              child: Text(
                subtitle!,
                style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textSecondary, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }
}

/// 「左标题 + 说明 / 右控件」的设置行（官方 `settings.general.item` 的统一行式）。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.description,
    this.trailing,
    this.onTap,
    this.showDivider = true,
  });

  final String title;
  final String? description;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DswTokens.rowMinHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: DswTokens.space12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: DswTokens.fontSizeS,
                      fontWeight: DswTokens.weightMedium,
                      color: t.textPrimary,
                      height: 1.4,
                    ),
                  ),
                  if (description != null)
                    Padding(
                      padding: const EdgeInsets.only(top: DswTokens.space2),
                      child: Text(
                        description!,
                        style: TextStyle(
                          fontSize: DswTokens.fontSizeXs,
                          color: t.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) const SizedBox(width: DswTokens.space12),
            ?trailing,
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onTap == null) row else InkWell(onTap: onTap, child: row),
        if (showDivider) Divider(height: DswTokens.strokeWidth, color: t.borderL1),
      ],
    );
  }
}

/// 设置页里「图标 + 文字 + 右侧箭头」的二级入口。
class SettingsNavRow extends StatelessWidget {
  const SettingsNavRow({
    super.key,
    required this.label,
    required this.icon,
    this.subtitle,
    this.onTap,
  });

  final String label;
  final Widget icon;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return SizedBox(
      width: double.infinity,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DswTokens.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DswTokens.rowMinHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: DswTokens.space12,
              vertical: DswTokens.space8,
            ),
            child: Row(
              children: [
                icon,
                const SizedBox(width: DswTokens.space8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: DswTokens.fontSizeS,
                          color: t.textPrimary,
                          height: 1.5,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: TextStyle(fontSize: DswTokens.fontSizeXxs, color: t.textSecondary),
                        ),
                    ],
                  ),
                ),
                DswIcon(DswIcons.chevronRight, size: 14, color: t.textTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 空态 / 不可用提示。
class SettingsEmptyState extends StatelessWidget {
  const SettingsEmptyState({super.key, required this.message, this.icon});

  final String message;
  final Widget? icon;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: DswTokens.space16,
        vertical: DswTokens.space24,
      ),
      child: Column(
        children: [
          icon ?? DswIcon(DswIcons.settings, size: 24, color: t.textCaption),
          const SizedBox(height: DswTokens.space8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: DswTokens.fontSizeXs, color: t.textSecondary, height: 1.5),
          ),
        ],
      ),
    );
  }
}

/// 只读代码块（schema 里认不出的类型、JSON 片段）。
class SettingsCodeBlock extends StatelessWidget {
  const SettingsCodeBlock({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.dsw;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(DswTokens.space8),
      decoration: BoxDecoration(
        color: t.bgCodeBlock,
        borderRadius: BorderRadius.circular(DswTokens.radiusSm),
        border: Border.all(color: t.borderL1, width: DswTokens.strokeWidth),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: DswTokens.fontFamilyCode.first,
          fontSize: DswTokens.fontSizeXxs,
          color: t.textSecondary,
          height: 1.4,
        ),
      ),
    );
  }
}
