/// The DeepSeek account (`account/*` Remote, `@deepseek-ai/dsh-deepseek-account`).
///
/// Verified against stock DSH 0.2.2-rc.5:
/// * `account/getBalance {client}` →
///   `null | {status:'ready', value: AccountWallet[], bonusWallets: AccountWallet[]}
///   | {status:'failed'}` (`lib/typert.remote-client.js:301`, `src/types.ts:62-70`);
/// * `value` is Platform's `normal_wallets` (**recharge**) and `bonusWallets` is
///   `bonus_wallets` (**granted / bonus**), projected in
///   `src/details.ts:55-58`; each entry is exactly `{currency, balance}`;
/// * `balance` is a decimal string that keeps the server precision (the
///   Platform decimal grammar also allows `0E-16`, `1e+3`). Never parse it to
///   `double`: the UI formats the string.
/// * `client` is `AccountClientMetadata`
///   `{version, locale, timezoneOffsetSeconds}` — all three required,
///   `additionalProperties: false` (strict codec, `lib/typert.remote-client.js:301`);
/// * a failure never becomes a zero balance
///   (`src/details.ts:68`, `README.zh.md:51`), so `balance:'0'` IS a valid
///   reading and must be rendered as `¥0.00`.
library;

import 'errors.dart';
import 'json.dart';
import 'session_api.dart';

/// One Platform wallet: a currency plus a decimal string balance.
class AccountWallet {
  const AccountWallet({required this.currency, required this.balance});

  /// Wire shape `{currency, balance}`; `null` when either field is unusable.
  static AccountWallet? fromJson(Object? json) {
    final map = asMap(json);
    final currency = asString(map?['currency'])?.trim();
    final balance = asString(map?['balance'])?.trim();
    if (currency == null || currency.isEmpty || balance == null || balance.isEmpty) return null;
    return AccountWallet(currency: currency, balance: balance);
  }

  /// `'CNY'` or `'USD'` on 0.2.2-rc.5; other codes are tolerated.
  final String currency;

  /// Wire: `balance`. Decimal string, untouched — formatting is the UI's job.
  final String balance;

  @override
  String toString() => 'AccountWallet($currency $balance)';
}

/// One `account/getBalance` reading: recharge wallets and bonus wallets.
///
/// A `null` result from [AccountApi.getBalance] means "no balance to show"
/// (signed out, `failed`, both arrays empty, or a Host without the `account`
/// namespace); this class is only built from a `status:'ready'` outcome that
/// carries at least one wallet.
class AccountBalance {
  const AccountBalance({required this.recharge, required this.bonus});

  /// Parses the wire outcome; `null` for every "unavailable" shape.
  static AccountBalance? fromJson(Object? json) {
    final map = asMap(json);
    if (map == null || map['status'] != 'ready') return null;
    final balance = AccountBalance(
      recharge: _wallets(map['value']),
      bonus: _wallets(map['bonusWallets']),
    );
    return balance.isEmpty ? null : balance;
  }

  /// Wire: `value` — Platform `normal_wallets`, the topped-up money.
  final List<AccountWallet> recharge;

  /// Wire: `bonusWallets` — Platform `bonus_wallets`, the granted money.
  final List<AccountWallet> bonus;

  /// Nothing to display (only possible for a hand-built instance).
  bool get isEmpty => recharge.isEmpty && bonus.isEmpty;

  /// The wallet the settings first-level card shows: the CNY recharge wallet,
  /// else the first recharge wallet, else the first bonus wallet.
  AccountWallet? get primaryWallet {
    for (final wallet in recharge) {
      if (wallet.currency == 'CNY') return wallet;
    }
    if (recharge.isNotEmpty) return recharge.first;
    if (bonus.isNotEmpty) return bonus.first;
    return null;
  }

  /// Raw amount of [primaryWallet] (e.g. `'91.53'`), or `null` when empty.
  String? get primaryAmount => primaryWallet?.balance;

  /// Currency of [primaryWallet], or `null` when empty.
  String? get primaryCurrency => primaryWallet?.currency;

  @override
  String toString() => 'AccountBalance(recharge=$recharge, bonus=$bonus)';

  static List<AccountWallet> _wallets(Object? json) =>
      asListOrEmpty(json).map(AccountWallet.fromJson).whereType<AccountWallet>().toList(growable: false);
}

/// `account/*` convenience methods on [DshClient].
extension AccountApi on DshClient {
  /// `account/getBalance`: the recharge (`value`) and bonus (`bonusWallets`)
  /// wallets.
  ///
  /// Returns `null` when there is no balance to show: signed out (`null`),
  /// `{status:'failed'}` (Platform failure / timeout / protocol), both arrays
  /// empty, or a Host without the `account` namespace. A readable `'0'` is a
  /// valid amount and is returned as-is.
  ///
  /// Other failures (transport, auth, protocol) are rethrown so callers can
  /// decide whether to degrade.
  Future<AccountBalance?> getBalance({
    String locale = 'zh',
    String clientVersion = '0.1.2',
    Duration? timeout,
  }) async {
    final Object? raw;
    try {
      raw = await rpc.call(
        'account/getBalance',
        {
          'client': {
            'version': clientVersion,
            'locale': locale,
            'timezoneOffsetSeconds': DateTime.now().timeZoneOffset.inSeconds,
          },
        },
        timeout,
      );
    } on DshRemoteException catch (error) {
      if (_isMissingNamespace(error)) return null;
      rethrow;
    }
    return AccountBalance.fromJson(raw);
  }
}

/// `gateway/not-found` / `gateway/unknown-endpoint` and friends: this Host has
/// no `account` namespace (older Host, slim profile, relay without it).
bool _isMissingNamespace(DshRemoteException error) =>
    error.code == 'gateway/not-found' ||
    error.code == 'gateway/unknown-endpoint' ||
    error.code == 'gateway/unknown-method' ||
    error.code == 'not-found' ||
    error.code == 'unknown';
