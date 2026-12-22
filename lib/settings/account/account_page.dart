/// 「账号与余额」二级页（设计语言 §8.2 + 用户 2026-11-29 定版预览）。
///
/// ## 结构（自上而下，与预览站一致）
///
/// ```text
/// ‹                        ⟳            ← 页头：返回 44×44 / 刷新 44×44
/// 账号与余额                             ← 大标题 24/600 左对齐
/// ┌───────────────────────────────┐
/// │ (W) 测试用户                  │      ← 账号卡：头像 / 名字 / 掩码手机号
/// │     139******00  更多账号信息 › │
/// └───────────────────────────────┘
/// ┌───────────────────────────────┐
/// │ 充值余额        赠送余额        │      ← 余额卡：两列等宽、金额 26/600 等宽
/// │ ¥91.53          ¥0.62          │
/// │ [ 查询用量 ]    [    充值    ]  │      ← 次按钮 / 主按钮，等宽、高 46、间距 12
/// └───────────────────────────────┘
/// ┌───────────────────────────────┐
/// │ 🔑 DeepSeek API Key          › │      ← 不显示「未设置」，点击弹提示
/// └───────────────────────────────┘
///            退出账号                     ← 底部，黑字（不用红）
/// ```
///
/// ## 未登录态
///
/// DeepSeek 账号的 grant/token **存在主机端**的 `ctx.credentials`
/// （`dsh-deepseek-account/src/index.ts:207`），App 只调 Host 的
/// `account/getState|getProfile|getBalance`，**不持有凭据、不做 OAuth、不能自己
/// 登录**。所以未登录时：引导文案 + 「打开官方登录页」入口（走本仓库的轻量
/// WebView 打开 Platform 登录页），**不做 App 内嵌登录表单**。
///
/// ## 数据取法
///
/// 一次 [AccountRepository.fetchOverview]：先 `getState` 判未登录（省 RPC），
/// 已登录则 `getProfile` + `getBalance` 并行；两块各自降级 —— 余额拿不到显示
/// `--`，不编造金额、不退回未登录态（设计语言 §9）。
///
/// 本页是**公开 Widget**，一级页接线由后续子智能体用
/// `Navigator.push(MaterialPageRoute(builder: (_) => const AccountPage()))` 完成；
/// 「右侧弹出」转场由 `MaterialApp` 侧统一挂，本页不自己管转场。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/account_repository.dart';
import '../../api/api_providers.dart';
import '../../theme/dsw_tokens.dart';
import '../widgets/dsh_bottom_sheet.dart';
import '../widgets/settings_home.dart';
import 'account_components.dart';
import 'light_webview_page.dart';

/// API Key 行的弹层标题 / 说明（测试断言这两句）。
const String kAccountApiKeySheetTitle = 'DeepSeek API Key';
const String kAccountApiKeySheetMessage = '请到 模型 设置内添加';

/// 退出账号弹层的标题 / 说明 / 按钮文案。
const String kAccountSignOutTitle = '退出账号';
const String kAccountSignOutMessage = '退出后本机不再保存该账号的授权，需要重新登录才能查看余额。';
const String kAccountSignOutConfirm = '退出';
const String kAccountSignOutCancel = '取消';

/// 退出失败（Host 不支持 / 链路错误）时的提示文案。
const String kAccountSignOutUnavailable = '未能在主机端退出账号，请到官方设置中退出。';

/// 未登录时「打开官方登录页」的标题。
const String kAccountLoginTitle = '登录 Deepseek 账号';

/// 「账号与余额」二级页。
class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> with SingleTickerProviderStateMixin {
  late final AnimationController _refreshSpin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

  /// 当前这一次读数（首帧在 [initState] 里发起，刷新时整个换掉）。
  ///
  /// 不复用 `accountOverviewProvider` 的缓存：本页有「右上角刷新」，
  /// 每次进出 / 每次点刷新都应该是**新的一次**读数。
  late Future<AccountOverview> _overview;

  @override
  void initState() {
    super.initState();
    _overview = _read();
  }

  /// 走 [accountOverviewProvider]（而不是直接 `ref.read(repository)`），
  /// 这样测试可以用 `overrideWith` 注入假读数，页面逻辑不需要为测试开洞。
  ///
  /// [refresh] 为 true 时走 `ref.refresh`（失效并立即重算，右上角刷新 / 退出
  /// 成功后的重读用）；首帧用它会白跑一次，所以 [initState] 用默认的 `false`。
  Future<AccountOverview> _read({bool refresh = false}) {
    // `ref.refresh` 既 invalidate 又立刻重算，返回的是**新**那次的 future；
    // 只 `invalidate` 再 `read(.future)` 可能仍拿到旧的 future（invalidate 是
    // 惰性的），刷新就会「点了没反应」。
    if (refresh) return ref.refresh(accountOverviewProvider.future);
    return ref.read(accountOverviewProvider.future);
  }

  @override
  void dispose() {
    _refreshSpin.dispose();
    super.dispose();
  }

  /// 刷新：图标转一圈 + 重新取数（不盖 loading 遮罩，设计语言 §9）。
  Future<void> _refresh() async {
    unawaited(_refreshSpin.forward(from: 0));
    final future = _read(refresh: true);
    setState(() {
      _overview = future;
    });
    // 失败也不弹错：面板自己显示 `--`。
    await future.whenComplete(() {
      if (mounted) _refreshSpin.reset();
    });
  }

  /// 打开一个平台页：用本仓的**轻量 WebView 页**（独立 controller，不碰聊天）。
  void _openWebView(String title, Uri url) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LightWebViewPage(title: title, url: url),
      ),
    );
  }

  /// API Key 行：统一底部弹层提示去「模型」设置里加。
  Future<void> _showApiKeyHint() async {
    await showDshBottomSheet(
      context,
      title: kAccountApiKeySheetTitle,
      description: kAccountApiKeySheetMessage,
      barrierLabel: '关闭 $kAccountApiKeySheetTitle 提示',
      actions: const [DshSheetAction(label: '知道了', value: true)],
    );
  }

  /// 退出账号：确认 → Host `account/signOut` → 刷新。
  ///
  /// **只有 Host 真的成功才刷新成未登录**；失败一律提示「请到官方设置中退出」，
  /// 绝不假装退出成功（用户明确要求）。
  Future<void> _confirmSignOut() async {
    final confirmed = await showDshBottomSheet(
      context,
      title: kAccountSignOutTitle,
      description: kAccountSignOutMessage,
      barrierLabel: '关闭$kAccountSignOutTitle确认',
      actions: const [
        DshSheetAction(label: kAccountSignOutCancel, value: false),
        DshSheetAction(label: kAccountSignOutConfirm, value: true, isConfirm: true),
      ],
    );
    if (confirmed != true || !mounted) return;

    bool ok;
    try {
      ok = await ref.read(accountRepositoryProvider).signOut();
    } on Object {
      ok = false;
    }
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text(kAccountSignOutUnavailable)),
      );
      return;
    }
    unawaited(_refresh());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: accountPageBackground(context),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: DswTokens.space4),
              child: AccountHeaderBar(
                onRefresh: _refresh,
                refreshTurns: _refreshSpin,
              ),
            ),
            Expanded(
              child: FutureBuilder<AccountOverview>(
                future: _overview,
                builder: (context, snapshot) {
                  final overview = snapshot.data;
                  return ListView(
                    // 预览站 `.screen-body{padding:2px 16px 28px}`。
                    padding: const EdgeInsets.fromLTRB(
                      DswTokens.space16,
                      DswTokens.space2,
                      DswTokens.space16,
                      AccountMetrics.pagePaddingBottom,
                    ),
                    children: [
                      const AccountPageTitle('账号与余额'),
                      if (overview == null)
                        // 首帧 / 首次刷新：卡片骨架，**不先闪「未登录」**
                        // （未登录是 Host 的结论，没读到之前不能假设）。
                        const _OverviewSkeleton()
                      else if (!overview.signedIn) ...[
                        AccountSignedOutCard(onOpenLogin: () => _openLogin(overview)),
                        const SizedBox(height: DswTokens.space12),
                        // 设计语言 §8.2：「API Key 行常显」—— 未登录时也在
                        // （用户可能只填 API Key 而不登录账号）。
                        AccountApiKeyRow(onTap: _showApiKeyHint),
                      ] else ...[
                        AccountIdentityCard(
                          profile: overview.profile,
                          signedIn: true,
                          onMore: () => _openWebView('账号信息', _consoleUrl(overview)),
                        ),
                        const SizedBox(height: DswTokens.space12),
                        AccountBalanceCard(
                          rechargeAmount: overview.rechargeAmount,
                          bonusAmount: overview.bonusAmount,
                          onUsage: () => _openWebView('查询用量', overview.links.usageUrl),
                          onTopUp: () => _openWebView('充值', overview.links.topUpUrl),
                        ),
                        const SizedBox(height: DswTokens.space12),
                        AccountApiKeyRow(onTap: _showApiKeyHint),
                        const SizedBox(height: DswTokens.space12),
                        AccountSignOutRow(onTap: _confirmSignOut),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 未登录时的「打开官方登录页」。
  ///
  /// 走轻量 WebView 打开 **Platform 控制台**（`links.usageUrl` 的 origin）——
  /// 那里有 Platform 自己的登录表单。这样既不发明一个我们没有的 URL，
  /// 也不做 App 内嵌登录。
  void _openLogin(AccountOverview? overview) {
    final links = overview?.links ?? AccountLinks.fallback;
    final origin = Uri(scheme: links.usageUrl.scheme, host: links.usageUrl.host);
    _openWebView(kAccountLoginTitle, origin);
  }

  /// 「更多账号信息」：打开 Platform 控制台根地址（官方也是用 `links` 的 origin）。
  Uri _consoleUrl(AccountOverview overview) {
    final usage = overview.links.usageUrl;
    return Uri(scheme: usage.scheme, host: usage.host);
  }
}

/// 首次读数未到时的卡片骨架。
///
/// 只是两张空卡（**不出现任何数字、也不出现「未登录」**）：读数一到就被真实
/// 内容替换，用户不会看到「未登录 → 已登录」的闪变。设计语言 §9 的
/// 「不盖 loading 遮罩」也适用于这里 —— 用占位而不是全屏 loading。
class _OverviewSkeleton extends StatelessWidget {
  const _OverviewSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupCard(
          children: [
            SizedBox(
              height: 80,
              child: Center(
                child: Text(
                  '读取账号信息…',
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeXs,
                    color: SettingsHomeColors.of(context).textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: DswTokens.space12),
        SettingsGroupCard(
          children: [
            SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  '读取余额…',
                  style: TextStyle(
                    fontSize: DswTokens.fontSizeXs,
                    color: SettingsHomeColors.of(context).textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
