import '../database.dart';

/// 匯入時，檔案裡的帳戶名稱要對應到哪裡（階段 16）。
///
/// 銀行截圖上寫的是「轉出至 822-****1234」這種帳號，AI 不一定知道是你的哪個帳戶，
/// 匯入時就會出現一個你沒有的帳戶名稱。預覽頁讓你為每一個選：
/// - [AccountTarget.existing]：是我的某個帳戶，紀錄併入它
/// - [AccountTarget.newAccount]：新建一個帳戶（以前的做法）
/// - [AccountTarget.notMine]：不是我的帳戶（轉給房東、朋友）：轉出記成支出、轉入記成收入
class AccountTarget {
  const AccountTarget._(this.accountId, this.isNotMine);

  const AccountTarget.existing(int id) : this._(id, false);

  static const newAccount = AccountTarget._(null, false);
  static const notMine = AccountTarget._(null, true);

  /// 對應到的現有帳戶；新建、不是我的帳戶時是 null。
  final int? accountId;
  final bool isNotMine;

  bool get isNew => accountId == null && !isNotMine;

  @override
  bool operator ==(Object other) =>
      other is AccountTarget &&
      other.accountId == accountId &&
      other.isNotMine == isNotMine;

  @override
  int get hashCode => Object.hash(accountId, isNotMine);

  @override
  String toString() => isNotMine
      ? 'AccountTarget.notMine'
      : isNew
      ? 'AccountTarget.newAccount'
      : 'AccountTarget.existing($accountId)';
}

/// 自動對應的依據。
enum MatchReason {
  /// 之前匯入時選過（或在帳戶表單填過完全相同的文字）。
  remembered,

  /// 帳號末碼：名稱裡的數字以帳戶填的末碼結尾，例如「822-****1234」對上「1234」。
  accountNumber,
}

class AliasMatch {
  const AliasMatch(this.target, this.reason, this.alias);

  final AccountTarget target;
  final MatchReason reason;

  /// 對上的是哪一個別名。
  final String alias;
}

/// 比對用：去掉空白、英文字母一律小寫。
String normalizeAlias(String s) =>
    s.replaceAll(RegExp(r'\s'), '').toLowerCase();

final _nonDigits = RegExp(r'[^0-9]');
final _allDigits = RegExp(r'^[0-9]{3,}$');

/// 依別名自動對應：
/// 1. 去掉空白後完全相同的別名（包括「不是我的帳戶」）
/// 2. 帳號末碼：別名是 3 位以上的數字，名稱裡的數字（去掉 *、-）以它結尾。
///    有好幾個帳戶都對得上時不自動對應，讓使用者自己選。
///
/// [accountIds] 是目前存在的帳戶；別名指向的帳戶不在裡面時不算。
AliasMatch? matchAlias(
  String name,
  List<AccountAlias> aliases,
  Set<int> accountIds,
) {
  final key = normalizeAlias(name);
  for (final a in aliases) {
    if (normalizeAlias(a.alias) != key) continue;
    final id = a.accountId;
    if (id == null) {
      return AliasMatch(AccountTarget.notMine, MatchReason.remembered, a.alias);
    }
    if (accountIds.contains(id)) {
      return AliasMatch(
        AccountTarget.existing(id),
        MatchReason.remembered,
        a.alias,
      );
    }
  }
  final digits = name.replaceAll(_nonDigits, '');
  if (digits.length < 3) return null;
  final found = <int, String>{};
  for (final a in aliases) {
    final id = a.accountId;
    final alias = normalizeAlias(a.alias);
    if (id == null || !accountIds.contains(id) || !_allDigits.hasMatch(alias)) {
      continue;
    }
    if (digits.endsWith(alias)) found.putIfAbsent(id, () => a.alias);
  }
  if (found.length != 1) return null;
  final MapEntry(key: id, value: alias) = found.entries.single;
  return AliasMatch(
    AccountTarget.existing(id),
    MatchReason.accountNumber,
    alias,
  );
}

/// 檔案裡、和現有帳戶名稱都不一樣的帳戶名稱。
class UnknownAccount {
  const UnknownAccount({
    required this.name,
    required this.entryCount,
    required this.canBeNotMine,
    this.match,
  });

  final String name;

  /// 用到這個名稱的紀錄筆數。
  final int entryCount;

  /// 只有轉帳用到這個名稱時，才能選「不是我的帳戶」：
  /// 支出、收入的帳戶一定是自己的。
  final bool canBeNotMine;

  /// 依別名自動對應的結果；沒有的話預設新建。
  final AliasMatch? match;
}
