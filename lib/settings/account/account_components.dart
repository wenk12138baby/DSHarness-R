/// 「账号与余额」二级页的私有组件（预览站 + 设计语言 §8.2）。
///
/// 这些组件只服务账号二级页，所以放在 `lib/settings/account/` 而不是
/// `lib/settings/widgets/`（那边是一级页共享件，且由别的子智能体维护）。
/// 设计语言常量**只读复用** [SettingsHomeMetrics] / [SettingsHomeColors]：
/// 一级页与二级页的卡片、按钮、弹层必须是同一套数值。
///
/// ## 层级与数值（对照预览站 CSS 原文）
///
/// | 组件 | 预览站 | 这里 |
/// | --- | --- | --- |
/// | 页面底色 | `--bg:#FBFBFC` | [AccountMetrics.lightPageBackground] |
/// | 大标题 | `.page-title` 24/600，下间距 18 | [AccountPageTitle] |
/// | 账号卡 | `.account` padding 16、头像 48、间距 14 | [AccountIdentityCard] |
/// | 余额列 | `.bal-label` 12 灰 / `.bal-value` 26/600 等宽 | [BalanceColumn] |
/// | 按钮 | `.btn` 46 高、圆角 10、间距 12 | [AccountActionButtons] |
/// | API Key 行 | `.kv` 56 高、图标 18、间距 12 | [AccountApiKeyRow] |
/// | 退出账号 | `.exit-btn` 52 高、透明底、黑字居中 | [AccountSignOutRow] |
library;

import 'package:material_ui/material_ui.dart';

import '../../api/account_repository.dart';
import '../../shell/dsw_context.dart';
import '../../theme/dsw_icons.dart';
import '../../theme/dsw_tokens.dart';
import '../widgets/settings_home.dart';
import '../widgets/settings_icons.dart';

/// 账号二级页自己的度量值（一级页没有的才放这里）。
abstract final class AccountMetrics {
  /// 页面底色 `#FBFBFC`（设计语言 §2；深色走 [DswTokens.bgPrimary]）。
  static const Color lightPageBackground = Color(0xFFFBFBFC);

  /// 大标题：24/600 左对齐（设计语言 §3「大标题」）。
  static const double pageTitleSize = 24;

  /// 大标题下间距（`.page-title{margin:0 0 18px}`）。
  static const double pageTitleBottomGap = 18;

  /// 账号卡 / 余额卡内边距 16（设计语言 §4「卡片内边距 16」）。
  static const double cardPadding = 16;

  /// 详情页头像 48（设计语言 §4「头像 44（列表）/ 48（详情页）」）。
  static const double detailAvatarSize = 48;

  /// 账号卡头像与文字的间距（`.account{gap:14px}`）。
  static const double identityGap = 14;

  /// 金额字号 26 / 字重 600（设计语言 §3「金额」）。
  static const double amountSize = 26;

  /// 金额里币种符号的字号（`.bal-value small` 16）。
  static const double amountSymbolSize = 16;

  /// 余额列标签 12 灰。
  static const double balanceLabelSize = 12;

  /// 余额列标签与金额的间距（`.bal-value{margin-top:8px}`）。
  static const double balanceLabelGap = 8;

  /// 余额卡内两列间距 16（`.bal-row{gap:16px}`）。
  static const double balanceColumnGap = 16;

  /// 余额列与按钮行的间距（`.btn-row{margin-top:18px}`）。
  static const double balanceButtonsGap = 18;

  /// 「更多账号信息」字号（`.acc-more` 13）。
  static const double moreLinkSize = 13;

  /// 退出账号行高（`.exit-btn{min-height:52px}`）。
  static const double signOutHeight = 52;

  /// 页面底部留白 28（`.screen-body{padding:2px 16px 28px}`）。
  static const double pagePaddingBottom = 28;

  /// 掩码手机号与账号名的间距（`.acc-phone{margin-top:3px}`）。
  static const double contactTopGap = 3;

  /// 余额币种符号后的 1px 间隙（`.bal-value small{margin-right:1px}`）。
  static const double amountSymbolGap = 1;
}

/// 页面底色：浅色走设计语言原值 `#FBFBFC`，深色跟 [DswTokens.bgPrimary]。
Color accountPageBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? context.dsw.bgPrimary
    : AccountMetrics.lightPageBackground;

/// 大标题（24/600 左对齐）。
class AccountPageTitle extends StatelessWidget {
  const AccountPageTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(
        left: DswTokens.space2,
        bottom: AccountMetrics.pageTitleBottomGap,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          title,
          style: TextStyle(
            fontSize: AccountMetrics.pageTitleSize,
            fontWeight: DswTokens.weightSemiBold,
            // `.page-title{letter-spacing:.3px}`
            letterSpacing: 0.3,
            color: colors.textPrimary,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

/// 页头：左返回 44×44 + 右侧刷新 44×44（设计语言 §7.1「右侧可放 1 个 44×44
/// 图标按钮」）。标题不在这里 —— 账号页走「大标题版」。
class AccountHeaderBar extends StatelessWidget {
  const AccountHeaderBar({
    super.key,
    this.onBack,
    this.onRefresh,
    this.refreshTurns,
  });

  final VoidCallback? onBack;

  /// 点刷新；为 null 时不显示刷新按钮。
  final VoidCallback? onRefresh;

  /// 刷新一句的旋转动画（`null` 表示不转）。
  final Animation<double>? refreshTurns;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SizedBox(
      height: SettingsHomeMetrics.topBarHeight,
      child: Row(
        children: [
          _barButton(
            key: const ValueKey<String>('account-back'),
            semanticLabel: '返回',
            onTap: onBack ?? () => Navigator.of(context).maybePop(),
            child: DswIcon(DswIcons.chevronLeft, size: 18, color: colors.textPrimary),
            alignment: Alignment.centerLeft,
          ),
          const Spacer(),
          if (onRefresh case final refresh?)
            _barButton(
              key: const ValueKey<String>('account-refresh'),
              semanticLabel: '刷新',
              onTap: refresh,
              child: refreshTurns == null
                  ? DswIcon(DswIcons.refresh, size: 19, color: colors.textPrimary)
                  : RotationTransition(
                      turns: refreshTurns!,
                      child: DswIcon(DswIcons.refresh, size: 19, color: colors.textPrimary),
                    ),
            )
          else
            const SizedBox(width: SettingsHomeMetrics.topBarHeight),
        ],
      ),
    );
  }

  Widget _barButton({
    required Key key,
    required String semanticLabel,
    required VoidCallback onTap,
    required Widget child,
    Alignment alignment = Alignment.center,
  }) {
    return SizedBox(
      width: SettingsHomeMetrics.topBarHeight,
      height: SettingsHomeMetrics.topBarHeight,
      child: InkWell(
        key: key,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        onTap: onTap,
        child: Semantics(
          button: true,
          label: semanticLabel,
          child: Align(alignment: alignment, child: child),
        ),
      ),
    );
  }
}

/// 头像：定版图的蓝紫渐变圆 + 首字母；无账号时灰底 [SettingsIcons.account]。
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.profile, required this.signedIn});

  final AccountProfile profile;
  final bool signedIn;

  /// 首字母：展示名第一个字符；缺失时退回定版图的 `W`。
  String get initial {
    final name = profile.displayName?.trim();
    if (name == null || name.isEmpty) return 'W';
    return name.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final double size = AccountMetrics.detailAvatarSize;
    if (!signedIn) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: colors.placeholderFill, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: SettingsIcon(SettingsIcons.account, size: 24, color: colors.textSecondary),
      );
    }
    final fallback = Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [SettingsHomeMetrics.memberAvatarFrom, SettingsHomeMetrics.memberAvatarTo],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: DswTokens.weightSemiBold,
          color: Colors.white,
          letterSpacing: 0.5,
        ),
      ),
    );
    final url = profile.avatarUrl;
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        // 头像加载失败只留渐变首字母，**不回落成未登录态**。
        child: url == null
            ? fallback
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback,
                loadingBuilder: (context, child, progress) => progress == null ? child : fallback,
              ),
      ),
    );
  }
}

/// 账号卡：头像 + 名字 + 掩码联系方式 + 右侧「更多账号信息 ›」。
class AccountIdentityCard extends StatelessWidget {
  const AccountIdentityCard({
    super.key,
    required this.profile,
    required this.signedIn,
    this.onMore,
    this.onTap,
  });

  final AccountProfile profile;
  final bool signedIn;

  /// 「更多账号信息」的点击（打开 Platform 控制台）。
  final VoidCallback? onMore;

  /// 整卡点击（未登录时是「去登录」）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final name = profile.displayName?.trim();
    final contact = maskContact(profile.contact);
    return SettingsGroupCard(
      children: [
        SettingsPressable(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AccountMetrics.cardPadding),
            child: Row(
              children: [
                AccountAvatar(profile: profile, signedIn: signedIn),
                const SizedBox(width: AccountMetrics.identityGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        signedIn
                            ? (name != null && name.isNotEmpty ? name : '已登录')
                            : '登录 Deepseek 账号',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          // 账号名 17/600（设计语言 §3）。
                          fontSize: SettingsHomeMetrics.titleFontSize,
                          fontWeight: DswTokens.weightSemiBold,
                          color: colors.textPrimary,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: AccountMetrics.contactTopGap),
                      Text(
                        signedIn ? (contact ?? '已登录') : '或填写 API Key',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: DswTokens.fontSizeXs,
                          fontWeight: DswTokens.weightRegular,
                          color: colors.textSecondary,
                          height: 1.3,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
                if (signedIn) ...[
                  const SizedBox(width: DswTokens.space8),
                  GestureDetector(
                    key: const ValueKey<String>('account-more'),
                    onTap: onMore,
                    child: Row(
                      children: [
                        Text(
                          '更多账号信息',
                          style: TextStyle(
                            fontSize: AccountMetrics.moreLinkSize,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 3),
                        SettingsHomeChevron(color: colors.textPrimary),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 一列余额：12 灰标签 + 26/600 等宽金额。金额为 `null` 时显示 `--`。
class BalanceColumn extends StatelessWidget {
  const BalanceColumn({super.key, required this.label, required this.amount});

  final String label;

  /// 已格式化的纯金额（`¥91.53`），`null` → `--`。
  final String? amount;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: AccountMetrics.balanceLabelSize,
            fontWeight: DswTokens.weightRegular,
            color: colors.textSecondary,
            height: 1.2,
          ),
        ),
        const SizedBox(height: AccountMetrics.balanceLabelGap),
        BalanceAmount(amount: amount),
      ],
    );
  }
}

/// 26/600 的金额文本：币种符号小一号，数字等宽（`tabular-nums`）。
class BalanceAmount extends StatelessWidget {
  const BalanceAmount({super.key, required this.amount});

  /// 已格式化金额；`null` → `--`（拿不到，不编造 0.00）。
  final String? amount;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    final String text = amount ?? '--';
    final String? symbol = _leadingSymbol(text);
    final String body = symbol == null ? text : text.substring(symbol.length);
    return Text.rich(
      TextSpan(
        children: [
          if (symbol != null)
            TextSpan(
              // `.bal-value small{margin-right:1px}`：符号小一号并与数字留 1px。
              // 用 letterSpacing 而不是插入空格字符，保证 Text.rich 的纯文本
              // 仍是 `¥91.53`（测试与无障碍读屏都按整串认）。
              text: symbol,
              style: TextStyle(
                fontSize: AccountMetrics.amountSymbolSize,
                fontWeight: DswTokens.weightSemiBold,
                letterSpacing: AccountMetrics.amountSymbolGap,
              ),
            ),
          TextSpan(text: body),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AccountMetrics.amountSize,
        fontWeight: DswTokens.weightSemiBold,
        color: amount == null ? colors.textSecondary : colors.textPrimary,
        height: 1.1,
        letterSpacing: -0.2,
        // 等宽数字：刷新时金额不左右抖动（设计语言 §3）。
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  /// 只把 `¥` / `$` 这类单字符符号拆出来；`HKD 12.00`、`<¥0.01` 保持整串。
  static String? _leadingSymbol(String text) {
    if (text.length < 2) return null;
    final first = text.substring(0, 1);
    if (first == '¥' || first == r'$') return first;
    return null;
  }
}

/// 余额卡：双余额两列 + 「查询用量 / 充值」两个等宽按钮。
class AccountBalanceCard extends StatelessWidget {
  const AccountBalanceCard({
    super.key,
    required this.rechargeAmount,
    required this.bonusAmount,
    required this.onUsage,
    required this.onTopUp,
  });

  /// 充值余额（`getBalance().value`，优先 CNY）。
  final String? rechargeAmount;

  /// 赠送余额（`getBalance().bonusWallets`，优先 CNY）。
  final String? bonusAmount;

  final VoidCallback onUsage;
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    return SettingsGroupCard(
      children: [
        Padding(
          padding: const EdgeInsets.all(AccountMetrics.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: BalanceColumn(label: '充值余额', amount: rechargeAmount),
                  ),
                  const SizedBox(width: AccountMetrics.balanceColumnGap),
                  Expanded(
                    child: BalanceColumn(label: '赠送余额', amount: bonusAmount),
                  ),
                ],
              ),
              const SizedBox(height: AccountMetrics.balanceButtonsGap),
              AccountActionButtons(onUsage: onUsage, onTopUp: onTopUp),
            ],
          ),
        ),
      ],
    );
  }
}

/// 「查询用量（次）/ 充值（主）」：等宽并排、间距 12、高 46、圆角 10。
class AccountActionButtons extends StatelessWidget {
  const AccountActionButtons({super.key, required this.onUsage, required this.onTopUp});

  final VoidCallback onUsage;
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: AccountButton(
            key: const ValueKey<String>('account-usage'),
            label: '查询用量',
            primary: false,
            onTap: onUsage,
          ),
        ),
        const SizedBox(width: SettingsHomeMetrics.buttonGap),
        Expanded(
          child: AccountButton(
            key: const ValueKey<String>('account-top-up'),
            label: '充值',
            primary: true,
            onTap: onTopUp,
          ),
        ),
      ],
    );
  }
}

/// 账号页按钮：主按钮黑底白字（`--accent:#111214`），次按钮白底描边黑字。
class AccountButton extends StatelessWidget {
  const AccountButton({
    super.key,
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    // 深色下主按钮仍用主文字色作底（浅色是 #111214 纯黑），保证对比度。
    final Color fill = primary ? (Theme.of(context).brightness == Brightness.dark ? colors.textPrimary : const Color(0xFF111214)) : colors.cardFill;
    final Color textColor = primary ? (Theme.of(context).brightness == Brightness.dark ? colors.cardFill : Colors.white) : colors.textPrimary;
    return SizedBox(
      height: SettingsHomeMetrics.buttonHeight,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          overlayColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.pressed)
                ? (primary ? Colors.white.withValues(alpha: 0.08) : colors.pressed)
                : Colors.transparent,
          ),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(SettingsHomeMetrics.buttonRadius),
              border: primary
                  ? null
                  : Border.all(
                      color: colors.sheetButtonBorder,
                      width: SettingsHomeMetrics.cardBorderWidth,
                    ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: DswTokens.fontSizeS + 1, // 15/600（设计语言 §3 按钮文字）
                fontWeight: DswTokens.weightSemiBold,
                color: textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// API Key 行：图标 18 + 标签 16 + 箭头。
///
/// 用户 2026-11-29 决策：**不显示「未设置」**状态文字；点击弹底部弹层
/// 提示「请到 模型 设置内添加」。
class AccountApiKeyRow extends StatelessWidget {
  const AccountApiKeyRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SettingsGroupCard(
      children: [
        SettingsPressable(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: SettingsHomeMetrics.rowHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: DswTokens.space16),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: DswIcon(DswIcons.api, size: 16, color: colors.rowIcon),
                  ),
                  const SizedBox(width: SettingsHomeMetrics.iconGap),
                  Expanded(
                    child: Text(
                      'DeepSeek API Key',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: DswTokens.fontSizeM,
                        fontWeight: DswTokens.weightRegular,
                        color: colors.textPrimary,
                        height: 1,
                      ),
                    ),
                  ),
                  SettingsHomeChevron(color: colors.chevron),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 退出账号：透明底、居中、黑色字（**不用红**，设计语言 §2/§9）。
class AccountSignOutRow extends StatelessWidget {
  const AccountSignOutRow({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: double.infinity,
        height: AccountMetrics.signOutHeight,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey<String>('account-sign-out'),
            onTap: onTap,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            overlayColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.pressed) ? colors.pressed : Colors.transparent,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SettingsIcon(SettingsIcons.logout, size: 17, color: colors.textPrimary),
                const SizedBox(width: DswTokens.space8),
                Text(
                  '退出账号',
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeS + 1,
                    fontWeight: DswTokens.weightRegular,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 未登录引导卡：一句引导 + 一个「打开官方登录页」入口。
///
/// **App 不能自己登录**：DeepSeek 账号的 grant/token 存在 Host 的
/// `ctx.credentials`（`dsh-deepseek-account/src/index.ts:207`），App 只调
/// `account/getState|getProfile|getBalance`，不持有凭据、不做 OAuth。
/// 所以这里只给「跳去官方登录」的入口，不做 App 内嵌登录表单。
class AccountSignedOutCard extends StatelessWidget {
  const AccountSignedOutCard({super.key, required this.onOpenLogin});

  final VoidCallback onOpenLogin;

  @override
  Widget build(BuildContext context) {
    final colors = SettingsHomeColors.of(context);
    return SettingsGroupCard(
      children: [
        Padding(
          padding: const EdgeInsets.all(AccountMetrics.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '登录 Deepseek 账号',
                style: TextStyle(
                  fontSize: DswTokens.fontSizeM,
                  fontWeight: DswTokens.weightSemiBold,
                  color: colors.textPrimary,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: DswTokens.space8),
              Text(
                '登录由主机端完成：在官方设置里登录后，这里会显示账号与余额。也可以在 模型 设置里填写 API Key。',
                style: TextStyle(
                  fontSize: DswTokens.fontSizeXxs + 1,
                  fontWeight: DswTokens.weightRegular,
                  color: colors.textSecondary,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: DswTokens.space16),
              AccountButton(
                key: const ValueKey<String>('account-open-login'),
                label: '打开官方登录页',
                primary: false,
                onTap: onOpenLogin,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
