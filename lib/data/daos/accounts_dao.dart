import 'package:drift/drift.dart';

import '../../core/currency.dart';
import '../database.dart';

part 'accounts_dao.g.dart';

/// 帳戶加上即時計算出的目前餘額。
class AccountWithBalance {
  const AccountWithBalance(this.account, this.balance);

  final Account account;

  /// 帳戶本身的幣別與單位（見 core/currency.dart）。
  final int balance;

  /// 換算成台幣（依帳戶自己的匯率）。台幣帳戶就是 [balance]。
  int get twdBalance => account.twdValue(balance);
}

@DriftAccessor(tables: [Accounts, AccountGroups, Transactions])
class AccountsDao extends DatabaseAccessor<AppDatabase>
    with _$AccountsDaoMixin {
  AccountsDao(super.attachedDatabase);

  /// 餘額 = 期初餘額
  ///      + 本帳戶的收入 − 支出 − 轉出
  ///      + 從其他帳戶轉入（不同幣別的轉帳用轉入金額 to_amount）
  ///
  /// 排列：先依群組的順序，同一群組內依帳戶的順序。
  static const _balanceSql = '''
SELECT a.*,
  a.initial_balance
  + COALESCE((SELECT SUM(CASE t.type WHEN 'income' THEN t.amount ELSE -t.amount END)
              FROM transactions t WHERE t.account_id = a.id), 0)
  + COALESCE((SELECT SUM(COALESCE(t.to_amount, t.amount)) FROM transactions t
              WHERE t.type = 'transfer' AND t.to_account_id = a.id), 0)
  AS balance
FROM accounts a
LEFT JOIN account_groups g ON g.id = a.group_id
WHERE ?1 OR a.is_archived = 0
ORDER BY g.sort_order, a.sort_order, a.id
''';

  /// 監看所有帳戶與餘額。任何帳戶或交易變動時，Stream 會自動送出新結果。
  Stream<List<AccountWithBalance>> watchBalances({
    bool includeArchived = false,
  }) {
    return customSelect(
      _balanceSql,
      variables: [Variable.withBool(includeArchived)],
      readsFrom: {accounts, accountGroups, transactions},
    ).watch().map(
      (rows) => [
        for (final row in rows)
          AccountWithBalance(accounts.map(row.data), row.read<int>('balance')),
      ],
    );
  }

  /// 新增帳戶。
  ///
  /// [groupId] 沒有指定時，放進 [type] 對應的預設群組；
  /// 有指定時，[type] 跟著群組（預設群組對應的類型，其他群組是「其他」）。
  Future<int> createAccount({
    required String name,
    AccountType type = AccountType.other,
    int? groupId,
    int initialBalance = 0,
    String currency = twd,
    double exchangeRate = 1,
    bool includeInTotal = true,
  }) async {
    final trimmed = await _validatedName(name);
    final group = await _resolveGroup(groupId, type);
    _validateRate(currency, exchangeRate);
    final maxOrder = accounts.sortOrder.max();
    final row = await (selectOnly(
      accounts,
    )..addColumns([maxOrder])).getSingle();
    return into(accounts).insert(
      AccountsCompanion.insert(
        name: trimmed,
        type:
            group?.defaultType ?? (groupId == null ? type : AccountType.other),
        groupId: Value(group?.id),
        initialBalance: Value(initialBalance),
        sortOrder: Value((row.read(maxOrder) ?? -1) + 1),
        currency: Value(currency),
        exchangeRate: Value(currency == twd ? 1 : exchangeRate),
        includeInTotal: Value(includeInTotal),
      ),
    );
  }

  Future<void> updateAccount(
    int id, {
    String? name,
    AccountType? type,
    int? groupId,
    int? initialBalance,
    String? currency,
    double? exchangeRate,
    bool? includeInTotal,
  }) async {
    final trimmed = name == null
        ? null
        : await _validatedName(name, excludeId: id);
    final current = await (select(
      accounts,
    )..where((a) => a.id.equals(id))).getSingle();
    if (currency != null && currency != current.currency && await isInUse(id)) {
      throw ArgumentError('這個帳戶已有紀錄，不能改幣別');
    }
    if (currency != null &&
        currency != current.currency &&
        await attachedDatabase.recurringDao.usesAccount(id)) {
      throw ArgumentError('有固定收支用到這個帳戶，不能改幣別');
    }
    final newCurrency = currency ?? current.currency;
    if (exchangeRate != null) _validateRate(newCurrency, exchangeRate);
    AccountGroup? group;
    if (groupId != null) group = await _resolveGroup(groupId, null);
    await (update(accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        name: Value.absentIfNull(trimmed),
        type: group != null
            ? Value(group.defaultType ?? AccountType.other)
            : Value.absentIfNull(type),
        groupId: Value.absentIfNull(group?.id),
        initialBalance: Value.absentIfNull(initialBalance),
        currency: Value.absentIfNull(currency),
        exchangeRate: newCurrency == twd
            ? const Value(1)
            : Value.absentIfNull(exchangeRate),
        includeInTotal: Value.absentIfNull(includeInTotal),
      ),
    );
  }

  /// 依 [ids] 的順序重新排列帳戶（通常是同一個群組裡的帳戶）。
  Future<void> reorder(List<int> ids) {
    return transaction(() async {
      for (final (i, id) in ids.indexed) {
        await (update(accounts)..where((a) => a.id.equals(id))).write(
          AccountsCompanion(sortOrder: Value(i)),
        );
      }
    });
  }

  /// 指定的群組；沒有指定時，找 [type] 對應的預設群組（找不到就用第一個群組）。
  Future<AccountGroup?> _resolveGroup(int? groupId, AccountType? type) async {
    if (groupId != null) {
      final group = await (select(
        accountGroups,
      )..where((g) => g.id.equals(groupId))).getSingleOrNull();
      if (group == null) throw ArgumentError('找不到這個群組');
      return group;
    }
    final groups = await (select(
      accountGroups,
    )..orderBy([(g) => OrderingTerm(expression: g.sortOrder)])).get();
    return groups.where((g) => g.defaultType == type).firstOrNull ??
        groups.firstOrNull;
  }

  void _validateRate(String currency, double rate) {
    if (currency != twd && !(rate > 0)) {
      throw ArgumentError('匯率必須大於 0');
    }
  }

  /// 名稱去掉前後空白後不能是空的，也不能和其他帳戶重複（包含已封存的），
  /// 否則選單上會出現兩個一樣的名字，分不清楚。
  Future<String> _validatedName(String name, {int? excludeId}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('請輸入帳戶名稱');
    if (trimmed.length > 30) throw ArgumentError('帳戶名稱最多 30 個字');
    final query = select(accounts)..where((a) => a.name.equals(trimmed));
    if (excludeId != null) query.where((a) => a.id.equals(excludeId).not());
    final duplicate = await query.get();
    if (duplicate.isNotEmpty) throw ArgumentError('已經有叫「$trimmed」的帳戶');
    return trimmed;
  }

  /// 封存：帳戶不再出現在記帳的選單裡，但舊紀錄和餘額都保留。
  /// 至少要留一個未封存的帳戶，否則就沒辦法記帳了。
  Future<void> setArchived(int id, bool archived) {
    return transaction(() async {
      if (archived && !await _hasOtherActiveAccount(id)) {
        throw StateError('至少要保留一個使用中的帳戶');
      }
      await (update(accounts)..where((a) => a.id.equals(id))).write(
        AccountsCompanion(isArchived: Value(archived)),
      );
    });
  }

  /// 是否有任何紀錄用到這個帳戶（轉出或轉入都算）。
  Future<bool> isInUse(int id) async {
    final used =
        await (selectOnly(transactions)
              ..addColumns([transactions.id])
              ..where(
                transactions.accountId.equals(id) |
                    transactions.toAccountId.equals(id),
              )
              ..limit(1))
            .getSingleOrNull();
    return used != null;
  }

  /// 只能刪除沒有紀錄的帳戶；有紀錄的請改用 [setArchived] 封存。
  /// 刪除後也要至少留下一個使用中的帳戶。
  Future<void> deleteAccount(int id) {
    return transaction(() async {
      if (await isInUse(id)) {
        throw StateError('這個帳戶已有紀錄，只能封存，不能刪除');
      }
      if (await attachedDatabase.recurringDao.usesAccount(id)) {
        throw StateError('有固定收支用到這個帳戶，請先修改或刪除那些固定收支');
      }
      final account = await (select(
        accounts,
      )..where((a) => a.id.equals(id))).getSingleOrNull();
      if (account == null) return;
      if (!account.isArchived && !await _hasOtherActiveAccount(id)) {
        throw StateError('至少要保留一個使用中的帳戶');
      }
      await (delete(accounts)..where((a) => a.id.equals(id))).go();
    });
  }

  /// 除了 [id] 以外，是否還有其他未封存的帳戶。
  Future<bool> _hasOtherActiveAccount(int id) async {
    final other =
        await (select(accounts)
              ..where((a) => a.isArchived.equals(false) & a.id.equals(id).not())
              ..limit(1))
            .getSingleOrNull();
    return other != null;
  }
}
