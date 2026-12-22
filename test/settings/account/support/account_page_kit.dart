/// 账号二级页测试的公共数据构造器。
///
/// 与 `test/settings/support/test_kit.dart`（App 壳 / SchemaNode）分开：
/// 这里只放「账号读数」这一种 fixture，避免把账号语义塞进通用 test kit。
library;

import 'package:deepseek_harness_r/api/account_repository.dart';

export '../../support/test_kit.dart' show schemaOf, testApp, usePhoneScreen;

/// 一个已登录账号资料。
AccountProfile signedInProfile({
  String? name = '测试用户',
  String? contact = '139******00',
  String? avatarUrl,
}) => AccountProfile(displayName: name, contact: contact, avatarUrl: avatarUrl, loggedIn: true);

/// 已登录读数：默认 `¥91.53` / `¥0.62`（与用户定版图一致）。
AccountOverview signedInOverview({
  AccountProfile? profile,
  String? recharge = '¥91.53',
  String? bonus = '¥0.62',
  AccountLinks? links,
}) => AccountOverview(
  signedIn: true,
  profile: profile ?? signedInProfile(),
  links: links ?? AccountLinks.fallback,
  rechargeAmount: recharge,
  bonusAmount: bonus,
);

/// 未登录读数（没有任何金额）。
AccountOverview signedOutOverview({AccountLinks? links}) => AccountOverview(
  signedIn: false,
  profile: AccountProfile.signedOut,
  links: links ?? AccountLinks.fallback,
);
