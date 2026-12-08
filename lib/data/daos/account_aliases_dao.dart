import 'package:drift/drift.dart';

import '../database.dart';

part 'account_aliases_dao.g.dart';

/// 帳戶的別名（見 tables.dart 的 [AccountAliases]）。
@DriftAccessor(tables: [AccountAliases, Accounts])
class AccountAliasesDao extends DatabaseAccessor<AppDatabase>
    with _$AccountAliasesDaoMixin {
  AccountAliasesDao(super.attachedDatabase);

  /// 所有別名，包括「不是我的帳戶」（accountId 是 null）。
  Future<List<AccountAlias>> all() =>
      (select(accountAliases)..orderBy([(a) => OrderingTerm.asc(a.id)])).get();

  Stream<List<AccountAlias>> watchAll() => (select(
    accountAliases,
  )..orderBy([(a) => OrderingTerm.asc(a.id)])).watch();

  /// 某個帳戶的別名，依新增的順序。
  Future<List<String>> forAccount(int accountId) async {
    final rows =
        await (select(accountAliases)
              ..where((a) => a.accountId.equals(accountId))
              ..orderBy([(a) => OrderingTerm.asc(a.id)]))
            .get();
    return [for (final r in rows) r.alias];
  }

  /// 把帳戶的別名換成 [aliases]（帳戶表單儲存時用）。
  ///
  /// 別名去掉前後空白、去掉重複；空的忽略。已經屬於別的帳戶（或「不是我的帳戶」）
  /// 的別名改成屬於這個帳戶：同一個帳號只能對應一個地方。
  Future<void> setForAccount(int accountId, List<String> aliases) {
    return transaction(() async {
      final cleaned = cleanAliases(aliases);
      await (delete(accountAliases)..where(
            (a) => a.accountId.equals(accountId) & a.alias.isNotIn(cleaned),
          ))
          .go();
      for (final alias in cleaned) {
        await remember(alias, accountId);
      }
    });
  }

  /// 記住「[alias] 是 [accountId] 這個帳戶」；[accountId] 是 null 代表不是我的帳戶。
  /// 已經有這個別名時改成新的對應。
  Future<void> remember(String alias, int? accountId) async {
    final trimmed = alias.trim();
    if (trimmed.isEmpty) return;
    if (trimmed.length > 40) throw ArgumentError('帳號或識別文字最多 40 個字');
    await into(accountAliases).insert(
      AccountAliasesCompanion.insert(
        alias: trimmed,
        accountId: Value(accountId),
      ),
      onConflict: DoUpdate(
        (_) => AccountAliasesCompanion(accountId: Value(accountId)),
        target: [accountAliases.alias],
      ),
    );
  }

  Future<void> forget(String alias) =>
      (delete(accountAliases)..where((a) => a.alias.equals(alias))).go();
}

/// 去掉前後空白、空的、重複的別名，保留原本的順序。
List<String> cleanAliases(Iterable<String> aliases) {
  final seen = <String>{};
  return [
    for (final a in aliases)
      if (a.trim() case final t when t.isNotEmpty && seen.add(t)) t,
  ];
}
