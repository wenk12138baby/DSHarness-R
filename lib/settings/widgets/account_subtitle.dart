/// 账号卡**副行**的双槽模型（S2 补充决策 2026-11-29）。
///
/// 用户决策：一级页账号卡要**显示余额**；只有余额拿不到时才回退显示账号
/// （如 `138*******00` 这种掩码手机号）。
///
/// 所以副行不是单一字符串，而是一个可切换的双槽：
///
/// 1. [balanceText] **优先**（形如「余额 ￥12.34」，由 Host 的余额接口算出，
///    这里**不编造任何金额**）；
/// 2. [accountText] 回退（账号 / 掩码手机号 / 邮箱）；
/// 3. 两者都没有时，由 [SettingsAccountCard] 用「已登录」兜底。
///
/// ## 接线（已由 dev-balance 接上）
///
/// 余额接口 `account/getBalance`（`value` = 充值余额、`bonusWallets` = 赠金）
/// 的协议封装在 `packages/dsh_client/lib/src/account_api.dart`，app 层的
/// `AccountRepository.fetchBalanceView` 把它和 `getProfile` 合成为
/// `AccountBalanceView`（`balanceText` / `fallbackText`），再由
/// `accountBalanceProvider`（`lib/api/api_providers.dart`）暴露。
///
/// [accountSubtitleProvider] 只做一次形状映射，不含取数逻辑：
///
/// ```dart
/// final view = ref.watch(accountBalanceProvider).value;
/// return AccountSubtitle(balanceText: view.balanceText, accountText: view.fallbackText);
/// ```
///
/// 加载中 / 出错 / 未登录 / 余额失败的降级都在 api 层完成（静默回退账号文本），
/// 这里只会拿到 `null` 或已就绪的值，所以一级页不会闪错误、不阻塞首帧。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../api/api_providers.dart';

/// 账号卡副行的两个候选文案（都可为空）。
@immutable
class AccountSubtitle {
  const AccountSubtitle({this.balanceText, this.accountText});

  /// 什么都不知道。
  static const AccountSubtitle empty = AccountSubtitle();

  /// 优先展示：余额（如「余额 ￥12.34」）。**由真实接口填充，不写死**。
  final String? balanceText;

  /// 回退展示：账号 / 掩码手机号 / 邮箱。
  final String? accountText;

  /// 实际要显示的那一行；两者都没有时为 `null`（调用方决定兜底文案）。
  String? get preferred => balanceText ?? accountText;

  @override
  String toString() => 'AccountSubtitle(balance=$balanceText, account=$accountText)';
}

/// 账号卡副行的数据源。
///
/// 读 `accountBalanceProvider`（`AsyncValue<AccountBalanceView?>`，见
/// `lib/api/account_repository.dart`）：`balanceText` 来自真实的
/// `account/getBalance`（充值余额；为空时不编造金额），拿不到余额时回退
/// `fallbackText`（掩码 contact）。两者都没有时返回 [AccountSubtitle.empty]，
/// 由 [SettingsAccountCard] 用「已登录」兜底。
///
/// 加载中 / 出错都当作「还没有余额」，不阻塞首帧、不报错。
final accountSubtitleProvider = Provider<AccountSubtitle>((ref) {
  final view = ref.watch(accountBalanceProvider).value;
  if (view == null) return AccountSubtitle.empty;
  return AccountSubtitle(balanceText: view.balanceText, accountText: view.fallbackText);
}, name: 'accountSubtitle');

/// 把手机号 / 邮箱 / 昵称统一掩码成账号文案（余额拿不到时的回退）。
///
/// - 纯数字 11 位手机号 → `138*******00`（保留前 3 后 2，与用户给的样式一致）；
/// - 邮箱 → 保留首字符与域名（`w***@example.com`）；
/// - 其它（昵称 / 已带 `*` 的串）原样返回，避免二次破坏；
/// - `null` / 空白 → `null`。
String? maskAccountContact(String? raw) {
  final String? value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  if (value.contains('*')) return value;

  final String digits = value.replaceAll(RegExp(r'\D'), '');
  final bool isPhoneLike = value.length >= 7 && digits.length == value.length;
  if (isPhoneLike) {
    if (digits.length <= 5) return digits;
    final String head = digits.substring(0, 3);
    final String tail = digits.substring(digits.length - 2);
    return '$head${'*' * (digits.length - 5)}$tail';
  }

  final int at = value.indexOf('@');
  if (at > 0) {
    final String name = value.substring(0, at);
    final String domain = value.substring(at);
    return '${name.characters.first}***$domain';
  }
  return value;
}
