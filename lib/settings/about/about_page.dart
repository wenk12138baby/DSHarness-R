/// 「关于」二级页（用户 2026-11-29 定版；预览站 `app_17jywuux1ck` 为 ground truth）。
///
/// ## 结构（自上而下，逐像素照预览站）
///
/// ```text
/// ‹              关于              ← 页头：返回 44×44 + 居中标题 17/600
///              ┌──────┐
///              │ ICON │            ← 88×88、圆角 20、**全页唯一一处轻投影**
///              └──────┘
///            DS Harness R          ← 18/600
///             版本 x.y.z           ← 12 次要色、等宽数字（运行时读，不含 +N）
///
/// 简介第一段（预览站原文，逐字）
/// 简介第二段（预览站原文，逐字）
/// 非官方应用，项目已开源。
///
/// ┌───────────────────────────┐
/// │ 版本              x.y.z   │     ← 值行：右 13 灰字，无箭头
/// │ 原作者          温克Baby    │     ← 值行
/// │ 检查更新                  › │     ← 点击无反应（真的留空）
/// │ GitHub 地址     DSHarness-R › │   ← 名称本地显示，点击无反应
/// └───────────────────────────┘
///         Built with Flutter     ← 底部小字
///       非官方应用，项目已开源。
/// ```
///
/// ## 版本号：运行时读，不写死
///
/// 版本来自 `package_info_plus` 的 [PackageInfo.version]（= Android
/// `versionName`，构建期由 Flutter 从 `pubspec.yaml` 的 `version:` 写入
/// Manifest），**只显示三段**，`+N` 构建号不显示 —— 见 [appVersionDisplay]。
/// 以前写死的 `kAppVersion` 常量已删除：以后每版只改 `pubspec.yaml` 一处。
///
/// ## 为什么「检查更新」「GitHub 地址」点了没反应
///
/// 用户决策：两行都**保留行、点击留空**（不弹层、不提示、不跳转）。
/// 真实仓库地址不写进代码，所以这两行**没有 `onTap`、也没有按压反馈**。
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../widgets/dsh_bottom_sheet.dart'
    show DshSheetAction, showDshBottomSheet, showDshNoticeSheet;
import '../../shell/diag.dart' show currentLogFile;
import '../../shell/log_exporter.dart' show LogExportResult, exportLogToDownloads;
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../widgets/settings_footer_note.dart';
import '../widgets/settings_home.dart';

/// 应用名（用户可见的正式名称）。
const String kAppName = 'DS Harness R';

/// 作者。
const String kAppAuthor = '温克Baby';

/// GitHub 行的**显示名**（真实 URL 不写、不跳、不提示）。
const String kGitHubDisplayName = 'DSHarness-R';

/// 官方图标资源（`assets/branding/README.md` 的 `icon_256.png`）。
/// 图标保持原样，本轮**不动** launcher / mipmap / 自适应图标。
const String kBrandIconAsset = 'assets/branding/icon_256.png';

/// 简介第一段（预览站原文，**逐字保留**，含原文里 `HTTP/HTTPS 、SSH` 的空格与措辞）。
const String kAboutIntroLine1 =
    'DS Harness R 通过 HTTP/HTTPS 、SSH 隧道连接主机，实现远程使用会话、Agent 与设置。';

/// 简介第二段（预览站原文，**逐字保留**）。
const String kAboutIntroLine2 =
    '账号登录状态、个人资料与会话数据都保存在主机端；App 仅保存连接所需的主机地址与访问令牌，除你主动连接的主机外，不会向任何第三方发送数据。';

/// 简介第三段 / 底部小字（预览站出现两次，两处都保留，作为未来开源的表述）。
const String kAboutOpenSourceLine = '非官方应用，项目已开源。';

/// 底部小字（纯文字、不用 logo）。
const String kAboutBuiltWith = 'Built with Flutter';

/// 行标签。
const String kAboutVersionLabel = '版本';
const String kAboutAuthorLabel = '原作者';
const String kAboutCheckUpdateLabel = '检查更新';
const String kAboutGitHubLabel = 'GitHub 地址';

/// 日志下载（用户 2026-11-30 新增）：点击 → 底部弹层确认 → MediaStore 保存到下载目录。
const String kAboutDownloadLogLabel = '下载日志';
const String kAboutDownloadLogTitle = '下载日志';
const String kAboutDownloadLogMessage =
    '日志文件将保存到手机「下载」文件夹的 DSHR/ 目录中。';
const String kAboutDownloadLogCancel = '取消';
const String kAboutDownloadLogConfirm = '确认';
const String kAboutDownloadLogBarrierLabel = '关闭下载日志确认';

/// 复制按钮文案。
const String kAboutCopyLabel = '复制版本信息';

/// 版本号显示值：**只取三段**，丢掉 `+N` 构建号。
///
/// `PackageInfo.version` 在正常构建下已经是 `0.1.8`（不含构建号），这里再
/// 按 `+` 截一刀是防御：无论平台回的是 `0.1.8` 还是 `0.1.8+9`，界面都只显示
/// `0.1.8`，不会因为构建号递增让界面文字抖动。
String appVersionDisplay(String rawVersion) {
  final String trimmed = rawVersion.trim();
  if (trimmed.isEmpty) return '--';
  final int plus = trimmed.indexOf('+');
  return plus < 0 ? trimmed : trimmed.substring(0, plus);
}

/// 版本号来源：`package_info_plus`（构建期写入的 Android `versionName`）。
///
/// 测试用 `appVersionProvider.overrideWith((ref) async => '0.1.8')` 注入，
/// 页面本身不为测试开洞。
final appVersionProvider = FutureProvider<String>((ref) async {
  final PackageInfo info = await PackageInfo.fromPlatform();
  // 用 `version`（versionName），不是 `version + '+' + buildNumber`。
  return appVersionDisplay(info.version);
});

/// 「关于」页。
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    // 首帧没有版本号：显示 `--`（设计语言 §9「数据超时保留 --，不编造」）。
    final String version = ref.watch(appVersionProvider).value ?? '--';
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: DswTokens.space4),
              child: _AboutHeaderBar(title: '关于'),
            ),
            Expanded(
              child: ListView(
                // 预览站 `.screen-body{padding:6px 16px 28px}`。
                padding: const EdgeInsets.fromLTRB(
                  DswTokens.space16,
                  AboutMetrics.bodyPaddingTop,
                  DswTokens.space16,
                  AboutMetrics.bodyPaddingBottom,
                ),
                children: [
                  _AboutHero(appName: kAppName, version: version),
                  const _AboutIntro(),
                  const SizedBox(height: AboutMetrics.groupTopGap),
                  _AboutInfoCard(version: version),
                  const SizedBox(height: AboutMetrics.copyGap),
                  _AboutCopyButton(version: version),
                  const _AboutFoot(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 本页专用尺寸（预览站 CSS 的 pt 值；通用值一律复用 [SettingsHomeMetrics]）。
abstract final class AboutMetrics {
  /// 主图标 88×88、圆角 20（`.app-icon{width:88px;border-radius:20px}`）。
  static const double iconSize = 88;
  static const double iconRadius = 20;

  /// 全页**唯一**一处投影：`0 6px 18px rgba(24,25,28,.10)`。
  static const List<BoxShadow> iconShadow = <BoxShadow>[
    BoxShadow(color: Color(0x1A18191C), offset: Offset(0, 6), blurRadius: 18),
  ];

  /// 应用名字号 18（`.app-name{font-size:18px}`）。
  static const double appNameSize = 18;

  /// 版本号 / 简介 / 底部小字 12（`.app-ver` / `.intro` / `.foot`）。
  static const double smallSize = 12;

  /// 简介行高 1.8（`.intro{line-height:1.8}`）。
  static const double introLineHeight = 1.8;

  /// 简介段落间距 6（`.intro p + p{margin-top:6px}`）。
  static const double introParagraphGap = 6;

  /// 简介左右缩进 4（`.intro{padding:6px 4px 0}`）。
  static const double introPaddingX = 4;

  /// 信息卡与简介的间距 20（`.group{margin-top:20px}`）。
  static const double groupTopGap = 20;

  /// 值字号 13（`.row-value{font-size:13px}`）。
  static const double valueSize = 13;

  /// 行内缩进 16（`.row{padding:0 16px}`；分隔线也内缩 16 —— 本页没有图标列）。
  static const double rowPaddingX = 16;

  /// 复制按钮与信息卡的间距。
  static const double copyGap = 12;

  /// 底部小字与上方内容的间距 36（`.foot{margin-top:36px}`）。
  static const double footTopGap = 36;

  /// 底部小字行高 1.85（`.foot{line-height:1.85}`）。
  static const double footLineHeight = 1.85;

  /// 内容区上留白 6（`.screen-body{padding:6px 16px 28px}`）。
  static const double bodyPaddingTop = 6;

  /// 内容区下留白 28（同上）。
  static const double bodyPaddingBottom = 28;

  /// 页头返回按钮的语义标签。
  static const String backLabel = '返回';
}

/// 页头：左返回 44×44 + 居中「关于」17/600（设计语言 §7.1「居中版」）。
///
/// 复用 [SettingsSmallTitle] / [SettingsHomeMetrics]，不另造标题样式。
class _AboutHeaderBar extends StatelessWidget {
  const _AboutHeaderBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return SizedBox(
      height: SettingsHomeMetrics.topBarHeight,
      child: Row(
        children: [
          SizedBox(
            width: SettingsHomeMetrics.topBarHeight,
            height: SettingsHomeMetrics.topBarHeight,
            child: InkWell(
              key: const ValueKey<String>('about-back'),
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              onTap: () => Navigator.of(context).maybePop(),
              child: Semantics(
                button: true,
                label: AboutMetrics.backLabel,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: DswTokens.space4),
                    child: DswIcon(DswIcons.chevronLeft, size: 18, color: colors.textPrimary),
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: SettingsSmallTitle(title: title)),
          // 与左返回等宽，保证标题真的居中。
          const SizedBox(width: SettingsHomeMetrics.topBarHeight),
        ],
      ),
    );
  }
}

/// 上半部分：主图标 + 应用名 + 版本号（居中）。
class _AboutHero extends StatelessWidget {
  const _AboutHero({required this.appName, required this.version});

  final String appName;
  final String version;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Column(
        children: [
          // **全页唯一**一处投影（设计语言 §5 / 预览站 `.app-icon`）。
          Container(
            width: AboutMetrics.iconSize,
            height: AboutMetrics.iconSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AboutMetrics.iconRadius),
              boxShadow: AboutMetrics.iconShadow,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AboutMetrics.iconRadius),
              child: Image.asset(
                kBrandIconAsset,
                width: AboutMetrics.iconSize,
                height: AboutMetrics.iconSize,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: colors.placeholderFill,
                  child: DswIcon(DswIcons.settings, size: 32, color: colors.textSecondary),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            appName,
            style: TextStyle(
              fontSize: AboutMetrics.appNameSize,
              fontWeight: DswTokens.weightSemiBold,
              letterSpacing: 0.2,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$kAboutVersionLabel $version',
            style: TextStyle(
              fontSize: AboutMetrics.smallSize,
              color: colors.textSecondary,
              letterSpacing: 0.4,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// 简介：预览站原文三段（第一段、第二段 + 「非官方应用，项目已开源。」）。
class _AboutIntro extends StatelessWidget {
  const _AboutIntro();

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    final TextStyle style = TextStyle(
      fontSize: AboutMetrics.smallSize,
      height: AboutMetrics.introLineHeight,
      color: colors.textSecondary,
    );
    return Padding(
      padding: const EdgeInsets.only(
        top: DswTokens.space4 + DswTokens.space2,
        left: AboutMetrics.introPaddingX,
        right: AboutMetrics.introPaddingX,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kAboutIntroLine1, style: style),
          const SizedBox(height: AboutMetrics.introParagraphGap),
          Text(kAboutIntroLine2, style: style),
          const SizedBox(height: AboutMetrics.introParagraphGap),
          Text(kAboutOpenSourceLine, style: style),
        ],
      ),
    );
  }
}

/// 信息卡：白底 + 12 圆角 + 1px 描边、**无投影**；行间分隔线内缩 16。
///
/// 用 [SettingsHomeColors] 的令牌值 + [SettingsHomeDivider]（本页没有图标列，
/// 所以 inset 取 16，而不是首页的 `16 + 16 + 12`）。
class _AboutInfoCard extends StatelessWidget {
  const _AboutInfoCard({required this.version});

  final String version;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    final Widget divider = SettingsHomeDivider(
      color: colors.divider,
      inset: AboutMetrics.rowPaddingX,
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.cardFill,
        borderRadius: BorderRadius.circular(SettingsHomeMetrics.cardRadius),
        border: Border.all(
          color: colors.cardStroke,
          width: SettingsHomeMetrics.cardBorderWidth,
        ),
      ),
      child: Column(
        children: [
          _AboutValueRow(label: kAboutVersionLabel, value: version),
          divider,
          const _AboutValueRow(label: kAboutAuthorLabel, value: kAppAuthor),
          divider,
          // 点击无反应：不传 onTap、也不包按压反馈。
          const _AboutActionRow(label: kAboutCheckUpdateLabel),
          divider,
          const _AboutActionRow(label: kAboutGitHubLabel, value: kGitHubDisplayName),
          divider,
          _AboutActionRow(
            label: kAboutDownloadLogLabel,
            onTap: () => _confirmDownloadLog(context),
          ),
        ],
      ),
    );
  }
}

/// 值行：左标签 16/400 + 右值 13 次要色，无箭头（设计语言 §7.3「值行」）。
class _AboutValueRow extends StatelessWidget {
  const _AboutValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AboutMetrics.rowPaddingX),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: DswTokens.fontSizeM,
                  fontWeight: DswTokens.weightRegular,
                  color: colors.textPrimary,
                  height: 1,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: AboutMetrics.valueSize,
                color: colors.textSecondary,
                height: 1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 动作行：左标签 + 可选右值 + 箭头。
///
/// 「检查更新」「GitHub 地址」刻意不传 [onTap]（点击留空）；
/// 「下载日志」传 [onTap]，点击弹确认弹层。
class _AboutActionRow extends StatelessWidget {
  const _AboutActionRow({required this.label, this.value, this.onTap});

  final String label;
  final String? value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    final Widget row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: AboutMetrics.rowPaddingX),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: DswTokens.fontSizeM,
                fontWeight: DswTokens.weightRegular,
                color: colors.textPrimary,
                height: 1,
              ),
            ),
          ),
          if (value case final String v) ...[
            Text(
              v,
              style: TextStyle(
                fontSize: AboutMetrics.valueSize,
                color: colors.textSecondary,
                height: 1,
              ),
            ),
            const SizedBox(width: DswTokens.space8),
          ],
          SettingsHomeChevron(color: colors.chevron),
        ],
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
      child: onTap == null
          ? row
          : InkWell(
              onTap: onTap,
              splashFactory: NoSplash.splashFactory,
              child: row,
            ),
    );
  }
}

/// 下载日志：底部弹层确认 → MediaStore 导出 → 单按钮结果提示。
/// 单例守卫由 showDshBottomSheet 统一负责（每次只弹一个）。
Future<void> _confirmDownloadLog(BuildContext context) async {
  final bool? confirmed = await showDshBottomSheet(
    context,
    title: kAboutDownloadLogTitle,
    description: kAboutDownloadLogMessage,
    barrierLabel: kAboutDownloadLogBarrierLabel,
    actions: const [
      DshSheetAction(label: kAboutDownloadLogCancel, value: false),
      DshSheetAction(label: kAboutDownloadLogConfirm, value: true, isConfirm: true),
    ],
  );
  if (confirmed != true || !context.mounted) return;
  // 读私有目录最新日志内容（旁路：读不到也走失败提示）。
  String content = '';
  try {
    final file = await currentLogFile();
    if (file.existsSync()) content = await file.readAsString();
  } on Object {
    content = '';
  }
  final LogExportResult result = await exportLogToDownloads(content.isEmpty ? '（暂无日志）' : content);
  if (!context.mounted) return;
  await showDshNoticeSheet(
    context,
    title: result.success ? '日志已保存' : '日志保存失败',
    description: result.success ? result.displayPath : (result.error ?? '未知错误'),
  );
}

/// F5：复制成功提示的弹层标题。
const String kAboutCopiedTitle = '版本信息已复制';

/// 复制版本信息（保留原有剪贴板行为，内容改为 `DS Harness R 0.1.8 / DSHarness-R`）。
class _AboutCopyButton extends StatelessWidget {
  const _AboutCopyButton({required this.version});

  final String version;

  @override
  Widget build(BuildContext context) {
    final SettingsHomeColors colors = SettingsHomeColors.of(context);
    return Center(
      child: TextButton.icon(
        onPressed: () async {
          await Clipboard.setData(
            ClipboardData(text: '$kAppName $version / $kGitHubDisplayName'),
          );
          if (context.mounted) {
            // F5：提示统一走底部弹层（单按钮「确认」）。
            await showDshNoticeSheet(context, title: kAboutCopiedTitle);
          }
        },
        icon: DswIcon(DswIcons.copy, size: 14, color: colors.textSecondary),
        label: Text(
          kAboutCopyLabel,
          style: TextStyle(fontSize: AboutMetrics.smallSize, color: colors.textSecondary),
        ),
        style: TextButton.styleFrom(
          foregroundColor: colors.textSecondary,
          padding: const EdgeInsets.symmetric(
            horizontal: DswTokens.space12,
            vertical: DswTokens.space4,
          ),
        ),
      ),
    );
  }
}

/// 底部小字：Built with Flutter（纯文字）+ 非官方应用声明。
class _AboutFoot extends StatelessWidget {
  const _AboutFoot();

  @override
  Widget build(BuildContext context) {
    // 0.2.0：底部小字抽成公共组件（设置一级页也用），保留原度量值逐像素不变。
    return SettingsFooterNote(
      line1: kAboutBuiltWith,
      line2: kAboutOpenSourceLine,
      topGap: AboutMetrics.footTopGap,
      lineHeight: AboutMetrics.footLineHeight,
      fontSize: AboutMetrics.smallSize,
    );
  }
}
