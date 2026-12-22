/// DeepSeek 账号资料（侧边栏底部头像 / 用户名）。
///
/// ## 官方接口
///
/// Host 侧由 `@deepseek-ai/dsh-deepseek-account` 提供 Remote 命名空间
/// `account`（`dsh-deepseek-account/lib/typert.remote-client.js:414-444`）：
///
/// ```text
/// account/getState      ()        -> {status:'signed-out'|'credential-stored', links, attempt}
/// account/getProfile    {client}  -> {status:'ready', value:{id,name,contact,avatarUrl}} | {status:'failed'} | null
/// account/getBalance    {client}  -> {status:'ready', value:[{currency,balance}], bonusWallets:[...]} | {status:'failed'} | null
/// account/watch         (stream)  -> AccountView ...
/// ```
///
/// `client` 是 `AccountClientMetadata`（`{version, locale, timezoneOffsetSeconds}`，
/// 生成于 `dsh-client-ui-settings-account/src/client/client-metadata.ts:20-25`）。
/// `avatarUrl` 来自 Platform 的 `id_profile.picture`（`dsh-deepseek-account/src/details.ts:32`），
/// `name` 来自 `id_profile.name`，两者都可能是 `null`（同文件 `:30-33`）。
///
/// ## stock Host 能不能拿到？
///
/// **能。** 这条链在 stock `dsh web` 上默认就挂着：
/// * Host 行 `deepseek-account` 在 `dsh-base/cordis.patch.yml:120-124`（base 层，
///   web profile 全量继承），并注入 `credentials`（`:126-127`）；
/// * 浏览器半边 `dsh-client-ui-settings-account` / `dsh-client-ui-account-notifications`
///   在 `dsh-web-app/cordis.patch.yml:140-145` 注册 —— 但那只影响 Web UI，
///   **Remote 端点本身属于 Host**，所以安卓端不依赖这些客户端插件；
/// * 不需要 dsh-go 桥接，也没有 `dsh-go/v1/*` 前缀。
///
/// 唯一的真实门槛是**用户是否登录**：`getProfile` 在未登录 / 授权失效时返回
/// `null`（`dsh-deepseek-account/src/index.ts:225-236`：`readCurrentGrant` 返回
/// `null` 就直接 `return null`）。因此：
/// * `null` 结果 → `AccountProfile(loggedIn: false)`；
/// * `status == 'failed'` → 也是 `loggedIn: false`（Platform 侧读失败，不展示半份资料）；
/// * 端点根本不存在（旧 Host / 精简 profile，`gateway/*` 错误）→ `loggedIn: false`
///   （不抛异常，侧边栏不该因为没账号就报错）；其他网络/鉴权错误照常抛 [ApiException]。
library;

import 'dart:async';

import 'package:dsh_client/dsh_client.dart';

import 'api_exceptions.dart';

/// 一级页账号卡余额请求的默认总预算（调研 §4.2：官方 Host 默认 30s，
/// 一级页不该等那么久）。
const Duration balanceTimeout = Duration(seconds: 8);

/// 币种符号；未知币种退回代码加空格（`HKD 12.00`），绝不悄悄丢掉币种。
String _currencySymbol(String currency) => switch (currency) {
  'CNY' => '¥',
  'USD' => r'$',
  _ => '$currency ',
};

/// 把钱包格式化成**纯金额**（不带「余额」前缀），给二级页的双余额列用：
/// `¥91.53` / `<¥0.01` / `HKD 12.00` / `-¥12.00`。
///
/// 规则与 [formatBalanceText] 完全同一套（同一个实现，二级页只去掉前缀），
/// 所以 `0` 仍然是有效读数 `¥0.00`，`0.615` 仍然截断成 `¥0.61`。
String? formatWalletAmount(AccountWallet? wallet) {
  if (wallet == null) return null;
  final symbol = _currencySymbol(wallet.currency);
  final amount = wallet.balance.trim();
  if (amount.isEmpty) return null;

  final negative = amount.startsWith('-');
  final body = negative ? amount.substring(1) : amount;

  // 尾数为 0 的指数形式（`0E-16`、`0.0e+3`）：Platform 的十进制文法等价的 0。
  if (RegExp(r'^0+(?:\.0+)?[eE][+-]?\d+$').hasMatch(body)) {
    return '${negative ? '-' : ''}${symbol}0.00';
  }

  // 纯数字 + 可选小数。其它形状（真正的指数、脏数据）原样显示，不臆造数值。
  final parsed = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(body);
  if (parsed == null) {
    return '${negative ? '-' : ''}$symbol$amount';
  }
  final intPart = parsed.group(1)!;
  final fracPart = parsed.group(2) ?? '';

  final isZero = BigInt.tryParse(intPart) == BigInt.zero && (!fracPart.contains(RegExp('[1-9]')));
  if (isZero) return '$symbol${negative ? '-' : ''}0.00';

  // 非零但小于 0.01（整数部分全 0，小数前两位也全 0）。
  final smallFrac = fracPart.padRight(2, '0').substring(0, 2);
  if (BigInt.tryParse(intPart) == BigInt.zero && smallFrac == '00' && fracPart.length > 2) {
    return '${negative ? '-' : ''}<${symbol}0.01';
  }

  final shownFrac = fracPart.padRight(2, '0').substring(0, 2);
  return '${negative ? '-' : ''}$symbol$intPart.$shownFrac';
}

/// 把钱包格式化成一级页副行文案：`余额 ¥91.53`。
///
/// **不把字符串转 `double`**（会丢服务端精度、出现 `0.615` 之类），只做格式化；
/// 具体规则见 [formatWalletAmount]（二级页双余额列不带这个前缀）。
String? formatBalanceText(AccountWallet? wallet) {
  final amount = formatWalletAmount(wallet);
  return amount == null ? null : '余额 $amount';
}

/// 掩码规则（一级页**永不显示完整明文**）。
///
/// * 已含 `*`（Platform 通常已脱敏）→ 原样返回，不二次破坏；
/// * 手机号（`^\+?\d{6,}$`）→ 前 3 + `*` + 后 2，如 `138******00`；
/// * 邮箱 → 本地部分首字符 + `***` + `@域名`，如 `a***@x.com`；
/// * 其他（昵称等）原样返回；`null` / 空白 → `null`。
String? maskContact(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  if (value.contains('*')) return value;

  final phone = RegExp(r'^\+?\d{6,}$');
  if (phone.hasMatch(value)) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length <= 5) return digits;
    return '${digits.substring(0, 3)}${'*' * (digits.length - 5)}${digits.substring(digits.length - 2)}';
  }

  final at = value.indexOf('@');
  if (at > 0) {
    final name = value.substring(0, at);
    final domain = value.substring(at);
    return '${name.substring(0, 1)}***$domain';
  }
  return value;
}

/// 侧边栏要展示的账号信息。
class AccountProfile {
  const AccountProfile({this.displayName, this.avatarUrl, this.contact, required this.loggedIn});

  /// 展示名：Platform 的 `id_profile.name`；缺失时为 `null`，由 UI 决定回退文案。
  final String? displayName;

  /// 头像 URL（`id_profile.picture`）；无头像时为 `null`。
  final String? avatarUrl;

  /// 掩码后的联系方式：Platform 的 `mobile || mobile_number || email`
  /// （`dsh-deepseek-account/src/details.ts:33`），**通常已由 Platform 脱敏**
  /// （`src/types.ts:53`「contacts retain Platform masking」），Host 原样透传。
  /// 是手机号还是邮箱只能看内容形状（含 `@` 即邮箱）。未登录 / 无联系方式为 `null`。
  final String? contact;

  /// 是否已登录（Host 存有可用授权）。
  final bool loggedIn;

  /// 未登录 / 读不到时的空资料。
  static const AccountProfile signedOut = AccountProfile(loggedIn: false);

  @override
  String toString() =>
      'AccountProfile(loggedIn=$loggedIn, name=$displayName, avatar=$avatarUrl, contact=$contact)';
}

/// `account/getState` 里的两个平台外链（`src/index.ts:216`）。
///
/// Host 用自己配置的 `platformOrigin` 拼出 `new URL('/usage', origin)` 与
/// `new URL('/top_up', origin)`，所以**客户端不硬编码域名**：正常情况直接用
/// Host 给的地址，只有拿不到 `getState`（旧 Host / 精简 profile / 超时）时才
/// 落到 [fallback]。
class AccountLinks {
  const AccountLinks({required this.usageUrl, required this.topUpUrl});

  /// 查询用量（`/usage`）。
  final Uri usageUrl;

  /// 充值（`/top_up`）。
  final Uri topUpUrl;

  /// Host 没给 links 时的兜底（与调研文档 §2.3 记录的默认 origin 一致）。
  ///
  /// 只是**可达性兜底**，不代表我们假定域名；一旦 `getState` 通了就用它的值。
  static final AccountLinks fallback = AccountLinks(
    usageUrl: Uri.parse('https://platform.deepseek.com/usage'),
    topUpUrl: Uri.parse('https://platform.deepseek.com/top_up'),
  );

  /// 解析 `{usageUrl, topUpUrl}`；两个字段都必须是非空合法 URL，否则整组作废
  /// （半组回退没有意义：用户点到的那一半可能已经是错的域名）。
  static AccountLinks? fromJson(Object? json) {
    if (json is! Map) return null;
    final fields = json.cast<String, Object?>();
    final usage = _httpUri(fields['usageUrl']);
    final topUp = _httpUri(fields['topUpUrl']);
    if (usage == null || topUp == null) return null;
    return AccountLinks(usageUrl: usage, topUpUrl: topUp);
  }

  /// 只接受 http(s) 绝对地址（WebView 里加载其它 scheme 没有意义）。
  static Uri? _httpUri(Object? value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri;
  }

  @override
  String toString() => 'AccountLinks(usage=$usageUrl, topUp=$topUpUrl)';
}

/// `account/getState` 的轻量快照（无参数、不碰 Platform 网络）。
///
/// `status` 只有两态：`signed-out`（本地没有 grant）与 `credential-stored`
/// （本地存着 grant）。**注意**：后者只代表「存过凭据」，不代表 Platform 已经
/// 认可它（`types.ts` 原文 "Stored-account presence is not a claim that the
/// server has validated its token."），所以判定「已登录」时仍以 `getProfile`
/// 是否 `ready` 为准 —— 这里只用来**提前排除未登录**，省一次 RPC。
class AccountState {
  const AccountState({required this.signedIn, required this.links});

  /// Host 本地是否存有账号 grant。
  final bool signedIn;

  /// 平台外链（`usageUrl` / `topUpUrl`）。
  final AccountLinks links;

  static AccountState? fromJson(Object? json) {
    if (json is! Map) return null;
    final fields = json.cast<String, Object?>();
    return AccountState(
      signedIn: fields['status'] == 'credential-stored',
      // 拿不到 links 时用兜底，页面仍可打开两个平台页（不失能）。
      links: AccountLinks.fromJson(fields['links']) ?? AccountLinks.fallback,
    );
  }

  @override
  String toString() => 'AccountState(signedIn=$signedIn, $links)';
}

/// 二级页「账号与余额」一次读数（一次 `getState` + 资料 / 双余额）。
///
/// 设计原则（设计语言 §9「数据超时保留上次值，显示「--」，不退回未登录」）：
/// 每一块单独降级，**任何一块失败都不抛异常**，用 `null` 表示「这次没拿到」，
/// 由 UI 显示 `--`。
class AccountOverview {
  const AccountOverview({
    required this.signedIn,
    required this.profile,
    required this.links,
    this.rechargeAmount,
    this.bonusAmount,
  });

  /// 是否已登录（`getProfile` 真的读到 `ready`，或 `getState` 说存了凭据
  /// 但资料这次没读到 —— 后者按「已登录 + 数值占位」处理，不退回未登录）。
  final bool signedIn;

  /// 账号资料（未登录时为 [AccountProfile.signedOut]）。
  final AccountProfile profile;

  /// 两个平台外链（Host 给了就用 Host 的）。
  final AccountLinks links;

  /// 充值余额：**已格式化**的纯金额（`¥91.53`），`null` = 这次拿不到。
  final String? rechargeAmount;

  /// 赠送余额：同上（`¥0.62`）。
  final String? bonusAmount;

  @override
  String toString() =>
      'AccountOverview(signedIn=$signedIn, recharge=$rechargeAmount, bonus=$bonusAmount, $links)';
}

/// 设置页一级页账号卡**副行**的一次读数（余额优先、账号回退）。
///
/// 由 [AccountRepository.fetchBalanceView] 生成；`null` 表示「未登录 / 拿不到账号
/// 资料」，此时卡片不该展示任何余额或账号文案。
class AccountBalanceView {
  const AccountBalanceView({this.balanceText, this.fallbackText});

  /// 优先展示：`余额 ¥91.53`（充值余额；`value` 为空时退回赠金）。
  ///
  /// **只有真读到数才有值**：`0` 是有效读数（`余额 ¥0.00`），但 `failed` /
  /// 两个数组都空 / 超时一律为 `null`，绝不编造 `0.00`。
  final String? balanceText;

  /// 回退展示：掩码后的 `contact`（手机号 `138******00` / 邮箱 `a***@x.com`）。
  /// 已带 `*` 的串原样保留；**一级页永不显示完整明文**。
  final String? fallbackText;

  /// 是否有可用余额读数。
  bool get hasBalance => balanceText != null;

  @override
  String toString() => 'AccountBalanceView(balance=$balanceText, fallback=$fallbackText)';
}

/// 读 Host 的 DeepSeek 账号资料。
class AccountRepository {
  AccountRepository(this._client, {this.locale = 'zh', this.clientVersion = '0.1.2'});

  final DshClient _client;

  /// `client.locale`（Host 只取主语言，`zh-CN` → `zh`）。
  final String locale;

  /// `client.version`。官方要求非空（`accountClientMetadata` 在构建版本为空时抛错），
  /// 这里给一个稳定的客户端版本占位。
  final String clientVersion;

  /// 读一次账号资料。
  ///
  /// 永不因为「没登录 / Host 不支持 account 命名空间」抛错，统一返回
  /// `AccountProfile(loggedIn: false)`；链路与鉴权失败仍映射成 [ApiException]。
  Future<AccountProfile> fetch() => guardApi(() async {
    final Object? raw;
    try {
      raw = await _client.rpc.call('account/getProfile', {
        'client': {
          'version': clientVersion,
          'locale': locale,
          'timezoneOffsetSeconds': DateTime.now().timeZoneOffset.inSeconds,
        },
      });
    } on DshRemoteException catch (error) {
      if (_isMissingNamespace(error)) return AccountProfile.signedOut;
      rethrow;
    }
    if (raw == null) return AccountProfile.signedOut;
    final map = raw is Map ? raw.cast<String, Object?>() : const <String, Object?>{};
    if (map['status'] != 'ready') return AccountProfile.signedOut;
    final value = map['value'];
    if (value is! Map) return AccountProfile.signedOut;
    final fields = value.cast<String, Object?>();
    final name = _trimmed(fields['name']);
    final avatar = _trimmed(fields['avatarUrl']);
    final contact = _trimmed(fields['contact']);
    return AccountProfile(displayName: name, avatarUrl: avatar, contact: contact, loggedIn: true);
  });

  /// 一级页账号卡副行：读 `getProfile`，已登录再读 `getBalance`。
  ///
  /// 规则（用户 2026-11-29 决策 + 调研 §5.2）：
  /// * **未登录不发 `getBalance`**：先读 `getProfile`，`loggedIn == false`
  ///   （`null` / `failed` / 旧 Host 无命名空间）直接返回 `null`，省一次 RPC；
  ///   这条门控与「并行 `Future.wait`」互斥，按「省一次 RPC」的要求取前者
  ///   （未登录本来也没有余额）；
  /// * 已登录后两次 RPC 共享**一个 8s 总预算**（[balanceTimeout]），一级页不该
  ///   等 Host 的 30s；
  /// * 余额失败 / 超时 / 两个数组都空 → 只留账号回退文本，**静默降级不抛错**；
  /// * `balance:'0'` 是有效读数 → `余额 ¥0.00`，不当失败。
  ///
  /// `getProfile` 自己的链路失败仍抛 [ApiException]（不与「没有余额」混淆）。
  Future<AccountBalanceView?> fetchBalanceView({Duration timeout = balanceTimeout}) {
    final deadline = DateTime.now().add(timeout);
    Duration remaining() {
      final left = deadline.difference(DateTime.now());
      return left.isNegative ? Duration.zero : left;
    }

    return guardApi(() async {
      final AccountProfile profile;
      try {
        profile = await fetch().timeout(remaining());
      } on TimeoutException {
        // 一级页静默降级：拿不到资料就什么都不显示，不阻塞首帧。
        return null;
      }
      if (!profile.loggedIn) return null;

      AccountBalance? balance;
      try {
        balance = await _client
            .getBalance(locale: locale, clientVersion: clientVersion, timeout: remaining())
            .timeout(remaining());
      } on TimeoutException {
        balance = null; // 余额超时 → 回退账号文本
      } on ApiException {
        balance = null; // 已被映射过的失败 → 回退账号文本
      } on DshException {
        balance = null; // 链路 / 协议失败 → 静默降级（一级页不报错）
      }

      return AccountBalanceView(
        balanceText: balance == null ? null : formatBalanceText(balance.primaryWallet),
        fallbackText: maskContact(profile.contact) ?? maskContact(profile.displayName),
      );
    });
  }

  /// `account/getState`：本地有没有存账号 grant，以及两个平台外链。
  ///
  /// 无参数（`typert.remote-client.js:446`，`invocation.kind: 'direct'`），
  /// 也**不碰 Platform 网络**，所以很便宜；二级页用它先判未登录，
  /// 未登录就不再发 `getBalance`（调研 §5.2）。
  ///
  /// 返回 `null` 表示「这个 Host 没有 account 命名空间 / 调用失败」——
  /// 调用方据此退回 [AccountLinks.fallback]，不用当错误弹出来。
  Future<AccountState?> fetchState({Duration timeout = balanceTimeout}) => guardApi(() async {
    final Object? raw;
    try {
      raw = await _client.rpc.call('account/getState', const <String, Object?>{}, timeout);
    } on DshRemoteException catch (error) {
      if (_isMissingNamespace(error)) return null;
      rethrow;
    } on DshException {
      // 旧 Host 把无参方法当非法参数等：都按「拿不到状态」处理。
      return null;
    }
    return AccountState.fromJson(raw);
  });

  /// 二级页「账号与余额」的一次完整读数。
  ///
  /// 取数顺序（用户 2026-11-29 决策 + 调研 §5.2）：
  ///
  /// 1. `account/getState` → `signed-out` 就直接返回未登录视图，
  ///    **不发 `getProfile` / `getBalance`**（省两次 RPC，也不会有 30s 等待）；
  /// 2. 否则 `getProfile` 与 `getBalance` 并行（官方 `index.ts:80-92` 同款），
  ///    共享一个 [timeout] 总预算；
  /// 3. 每一块单独降级：资料读不到 → `profile` 空；余额读不到 → 两个金额为
  ///    `null`（UI 显示 `--`）；**任何失败都不抛异常**（二级页要能静默重试）。
  ///
  /// `getState` 本身失败（旧 Host）不算未登录：退化成「先读资料再读余额」的
  /// 老路径，资料读到了就当已登录，行为与 [fetchBalanceView] 一致。
  Future<AccountOverview> fetchOverview({Duration timeout = balanceTimeout}) {
    final deadline = DateTime.now().add(timeout);
    Duration remaining() {
      final left = deadline.difference(DateTime.now());
      return left.isNegative ? Duration.zero : left;
    }

    return guardApi(() async {
      AccountState? state;
      try {
        state = await fetchState(timeout: remaining());
      } on ApiException {
        state = null; // getState 的链路失败也退化成「直接读资料」
      }

      final links = state?.links ?? AccountLinks.fallback;

      // 未登录：一次余额都不查（`signed-out` 是 Host 的明确结论，不是推断）。
      if (state != null && !state.signedIn) {
        return AccountOverview(
          signedIn: false,
          profile: AccountProfile.signedOut,
          links: links,
        );
      }

      // 已登录（或不知道）：资料与余额并行，各自独立降级。
      final results = await Future.wait<Object?>([
        _profileOrNull(remaining()),
        _balanceOrNull(remaining()),
      ]);
      final profile = results[0] as AccountProfile?;
      final balance = results[1] as AccountBalance?;

      final signedIn = profile != null || (state?.signedIn ?? false);
      return AccountOverview(
        signedIn: signedIn,
        profile: profile ?? AccountProfile.signedOut,
        links: links,
        rechargeAmount: formatWalletAmount(_preferredWallet(balance?.recharge)),
        bonusAmount: formatWalletAmount(_preferredWallet(balance?.bonus)),
      );
    });
  }

  /// 退出账号：`account/signOut`（`src/index.ts:552`）。
  ///
  /// Host 会删掉本地 grant，并在后台向 Platform 撤销 token（`revoke`），
  /// 返回退出后的 `AccountView`。**只有 Host 明确成功才返回 `true`**：
  /// 失败（旧 Host 没有该端点 / 链路错误 / 本地凭据读不出来）一律 `false`，
  /// 由 UI 提示「请在官方设置中退出账号」并给官方入口，**绝不假装退出成功**。
  Future<bool> signOut() => guardApi(() async {
    try {
      await _client.rpc.call('account/signOut', {
        'client': {
          'version': clientVersion,
          'locale': locale,
          'timezoneOffsetSeconds': DateTime.now().timeZoneOffset.inSeconds,
        },
      });
      return true;
    } on DshException {
      // 任何失败（旧 Host 无端点 / 本地凭据读不出 / 链路断）都是「没退成功」：
      // 页面据此提示去官方设置退出，**不能假装成功**。
      return false;
    }
  });

  /// 资料读取：失败 / 超时 / 未授权 → `null`（不抛）。
  Future<AccountProfile?> _profileOrNull(Duration timeout) async {
    try {
      final profile = await fetch().timeout(timeout);
      return profile.loggedIn ? profile : null;
    } on Object {
      return null;
    }
  }

  /// 余额读取：失败 / 超时 / 两个数组皆空 → `null`（不抛）。
  Future<AccountBalance?> _balanceOrNull(Duration timeout) async {
    try {
      return await _client.getBalance(locale: locale, clientVersion: clientVersion, timeout: timeout).timeout(timeout);
    } on Object {
      return null;
    }
  }

  /// 双余额各取一个钱包：**优先 CNY**，其次数组第一个（与调研 §5.2 一致）。
  static AccountWallet? _preferredWallet(List<AccountWallet>? wallets) {
    if (wallets == null || wallets.isEmpty) return null;
    for (final wallet in wallets) {
      if (wallet.currency == 'CNY') return wallet;
    }
    return wallets.first;
  }

  /// `gateway/not-found` / `gateway/unknown-endpoint` 一类：该 Host 没有 account 命名空间。
  ///
  /// stock Host 上是 `gateway/not-found`（见 `dsh-api-gateway`）；旧版本或精简
  /// profile 也可能给出 `unknown`。都当「拿不到」处理。
  static bool _isMissingNamespace(DshRemoteException error) =>
      error.code == 'gateway/not-found' ||
      error.code == 'gateway/unknown-endpoint' ||
      error.code == 'gateway/unknown-method' ||
      error.code == 'not-found' ||
      error.code == 'unknown';

  static String? _trimmed(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }
}
