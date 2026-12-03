import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/currency.dart';
import '../database.dart';
import 'account_matching.dart';
import 'ai_prompt.dart';
import 'import_parser.dart';

export 'account_matching.dart';

/// 匯入的第二步：把解析好的資料對應到資料庫，然後寫入或撤銷。
///
/// 1. [preview]：只讀資料庫，算出「會建立哪些帳戶、分類」「哪些已經匯入過」
/// 2. [run]：依使用者的選擇一次寫入（在同一個資料庫交易裡，全部成功或全部不算）
/// 3. [undo]：撤銷某一次匯入
class ImportService {
  ImportService(this.db);

  final AppDatabase db;

  /// 新建的分類用的圖示和顏色（「其他雜項」那一組），之後可以在分類管理修改。
  static const newCategoryIcon = 'more_horiz';
  static const newCategoryColor = 0xFF757575;

  /// [mapping]：檔案裡不認識的帳戶名稱要對應到哪裡（預覽頁的選擇）。
  /// 沒有指定的名稱依別名自動對應（[matchAlias]），對不上的新建。
  Future<ImportPreview> preview(
    ParsedImport parsed, {
    Map<String, AccountTarget> mapping = const {},
  }) async {
    final accounts = await db.select(db.accounts).get();
    final accountByName = {for (final a in accounts) a.name: a};
    final accountById = {for (final a in accounts) a.id: a};
    final categories = await db.select(db.categories).get();

    // 不認識的帳戶名稱：決定每一個對應到哪裡，再把紀錄改寫成對應後的樣子。
    final aliases = await db.accountAliasesDao.all();
    final unknown = <String, List<ImportEntry>>{};
    for (final e in parsed.entries) {
      for (final name in [e.account, ?e.toAccount]) {
        if (!accountByName.containsKey(name)) {
          unknown.putIfAbsent(name, () => []).add(e);
        }
      }
    }
    final unknownAccounts = <UnknownAccount>[];
    final effective = <String, AccountTarget>{};
    for (final MapEntry(key: name, value: list) in unknown.entries) {
      final canBeNotMine = list.every(
        (e) => e.type == TransactionType.transfer,
      );
      final match = matchAlias(name, aliases, accountById.keys.toSet());
      var target = mapping[name] ?? match?.target ?? AccountTarget.newAccount;
      if (target.isNotMine && !canBeNotMine) target = AccountTarget.newAccount;
      if (target.accountId != null &&
          !accountById.containsKey(target.accountId)) {
        target = AccountTarget.newAccount;
      }
      effective[name] = target;
      unknownAccounts.add(
        UnknownAccount(
          name: name,
          entryCount: list.length,
          canBeNotMine: canBeNotMine,
          match: match,
        ),
      );
    }
    final visible = categories.where((c) => !c.isHidden).toList();
    final rewritten = <ImportEntry>[];
    var skippedByMapping = 0;
    for (final e in parsed.entries) {
      final r = _applyMapping(
        e,
        effective,
        accountById,
        expenseCategory: fallbackExpenseCategory([
          for (final c in visible)
            if (c.type == CategoryType.expense) c,
        ]),
        incomeCategory: refundIncomeCategory([
          for (final c in visible)
            if (c.type == CategoryType.income) c,
        ]),
      );
      if (r == null) {
        skippedByMapping++;
      } else {
        rewritten.add(r);
      }
    }

    final existingKeys = {
      for (final row
          in await db
              .customSelect(
                'SELECT import_key FROM transactions WHERE import_key IS NOT NULL',
              )
              .get())
        row.read<String>('import_key'),
    };
    final fresh = [
      for (final e in rewritten)
        if (!existingKeys.contains(e.key)) e,
    ];

    final accountGroups = await db.accountGroupsDao.all();
    final names = <String, AccountPlan>{};
    for (final e in fresh) {
      for (final (name, delta) in _accountEffects(e)) {
        final plan = names.putIfAbsent(
          name,
          () => AccountPlan(
            name: name,
            existing: accountByName[name],
            guessedGroup: guessAccountGroup(name, accountGroups),
          ),
        );
        plan.netChange += delta;
        plan.entryCount++;
      }
    }

    final subcategories = await db.select(db.subcategories).get();
    final newCategories = <(CategoryType, String)>{};
    final newSubcategories = <(CategoryType, String, String)>{};
    for (final e in fresh) {
      if (e.category == null) continue;
      final type = _categoryType(e.type);
      final category = _findCategory(categories, type, e.category!);
      if (category == null) newCategories.add((type, e.category!));
      final sub = e.subcategory;
      if (sub == null) continue;
      final exists =
          category != null &&
          subcategories.any(
            (s) => s.categoryId == category.id && s.name == sub,
          );
      if (!exists) newSubcategories.add((type, e.category!, sub));
    }

    final groups = <String, List<ImportEntry>>{};
    for (final e in fresh) {
      groups.putIfAbsent(e.contentKey, () => []).add(e);
    }

    final possibleMatches = parsed.source == ImportSource.screenshot
        ? await _possibleMatches(fresh, accountByName, categories)
        : const <String, PossibleMatch>{};

    return ImportPreview(
      parsed: parsed,
      entries: fresh,
      alreadyImported: rewritten.length - fresh.length,
      accounts: names.values.toList(),
      newCategories: newCategories.toList(),
      newSubcategories: newSubcategories.toList(),
      duplicates: [
        for (final g in groups.values)
          if (g.length > 1) g,
      ],
      possibleMatches: possibleMatches,
      unknownAccounts: unknownAccounts,
      mapping: effective,
      skippedByMapping: skippedByMapping,
    );
  }

  /// 依對應改寫一筆紀錄；不能匯入的回傳 null：
  /// - 轉出、轉入兩邊都「不是我的帳戶」
  /// - 兩邊對應到同一個帳戶（自己轉給自己）
  ///
  /// 指紋不變：同一份資料再匯入一次，照樣認得出已經匯入過。
  static ImportEntry? _applyMapping(
    ImportEntry e,
    Map<String, AccountTarget> mapping,
    Map<int, Account> accountById, {
    required String expenseCategory,
    required String incomeCategory,
  }) {
    AccountTarget target(String name) =>
        mapping[name] ?? AccountTarget.newAccount;
    String rename(String name) => switch (target(name).accountId) {
      final id? => accountById[id]!.name,
      null => name,
    };
    String withParty(String party) =>
        e.note.isEmpty ? '對方：$party' : '${e.note}（對方：$party）';
    ImportEntry copy({
      required TransactionType type,
      required String account,
      String? toAccount,
      String? category,
      String? note,
      double? foreignAmount,
    }) => ImportEntry(
      type: type,
      date: e.date,
      amount: e.amount,
      account: account,
      toAccount: toAccount,
      category: category,
      subcategory: type == TransactionType.transfer ? null : e.subcategory,
      note: note ?? e.note,
      rows: e.rows,
      foreignAmount: foreignAmount ?? e.foreignAmount,
      toForeignAmount: toAccount == null ? null : e.toForeignAmount,
      contentKey: e.contentKey,
      key: e.key,
    );

    if (e.type != TransactionType.transfer) {
      if (target(e.account).isNotMine) return e;
      return copy(
        type: e.type,
        account: rename(e.account),
        category: e.category,
      );
    }
    final from = target(e.account);
    final to = target(e.toAccount!);
    if (from.isNotMine && to.isNotMine) return null;
    if (to.isNotMine) {
      return copy(
        type: TransactionType.expense,
        account: rename(e.account),
        category: expenseCategory,
        note: withParty(e.toAccount!),
      );
    }
    if (from.isNotMine) {
      return copy(
        type: TransactionType.income,
        account: rename(e.toAccount!),
        category: incomeCategory,
        note: withParty(e.account),
        foreignAmount: e.toForeignAmount ?? e.foreignAmount,
      );
    }
    final account = rename(e.account);
    final toAccount = rename(e.toAccount!);
    if (account == toAccount) return null;
    return copy(
      type: TransactionType.transfer,
      account: account,
      toAccount: toAccount,
    );
  }

  /// 截圖匯入：找出「可能已經記過」的紀錄（階段 13）。
  ///
  /// 指紋只能防止同一份資料匯入兩次；你先手動記了一筆午餐，之後又匯入同一張卡的帳單，
  /// 兩筆來源不同，指紋也不同。所以另外比對：同一天、同類型、同帳戶、同金額
  /// （轉帳還要同一個轉入帳戶）的現有紀錄。一筆現有紀錄只配對一筆要匯入的，
  /// 同一天買了兩杯一樣的飲料、只記過一杯時，另一杯不會被當成重複。
  ///
  /// 回傳 `{要匯入的紀錄的指紋: 配對到的現有紀錄}`。
  Future<Map<String, PossibleMatch>> _possibleMatches(
    List<ImportEntry> fresh,
    Map<String, Account> accountByName,
    List<Category> categories,
  ) async {
    if (fresh.isEmpty) return const {};
    final dates = {for (final e in fresh) e.date};
    final existing =
        await (db.select(db.transactions)
              ..where((t) => t.occurredOn.isIn(dates))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
    final pool = <String, List<TransactionEntry>>{};
    for (final t in existing) {
      pool
          .putIfAbsent(
            _matchKey(
              t.type,
              t.occurredOn,
              t.accountId,
              t.toAccountId,
              t.amount,
            ),
            () => [],
          )
          .add(t);
    }
    final categoryName = {for (final c in categories) c.id: c.name};
    final result = <String, PossibleMatch>{};
    for (final e in fresh) {
      final account = accountByName[e.account];
      if (account == null) continue;
      final toId = e.toAccount == null ? null : accountByName[e.toAccount]?.id;
      if (e.toAccount != null && toId == null) continue;
      final amount = account.currency == twd
          ? e.amount
          : ((e.foreignAmount ?? e.amount) * currencyOf(account.currency).scale)
                .round();
      final list = pool[_matchKey(e.type, e.date, account.id, toId, amount)];
      if (list == null || list.isEmpty) continue;
      final t = list.removeAt(0);
      result[e.key] = PossibleMatch(t, categoryName[t.categoryId]);
    }
    return result;
  }

  static String _matchKey(
    TransactionType type,
    String date,
    int accountId,
    int? toAccountId,
    int amount,
  ) => '${type.name}|$date|$accountId|$toAccountId|$amount';

  /// 依 [preview] 和使用者的選擇寫入資料庫。
  Future<ImportResult> run(
    ImportPreview preview, {
    ImportChoices choices = const ImportChoices(),
    required String fileName,
    required DateTime now,
  }) {
    final entries = choices.selectedEntries(preview);
    if (entries.isEmpty) throw StateError('沒有要匯入的紀錄');

    return db.transaction(() async {
      final undo = _UndoData();

      // 帳戶：同名的沿用，其他的新建。
      // 只處理真的有紀錄要匯入的帳戶（重複的紀錄可能被使用者取消了）。
      final used = {
        for (final e in entries) ...[e.account, ?e.toAccount],
      };
      final accountIds = <String, int>{};
      var accountOrder = await _nextSortOrder('accounts');
      final accountCurrency = <String, String>{};
      final groups = await db.accountGroupsDao.all();
      for (final plan in preview.accounts) {
        if (!used.contains(plan.name)) continue;
        final existing = await (db.select(
          db.accounts,
        )..where((a) => a.name.equals(plan.name))).getSingleOrNull();
        if (existing != null) {
          accountIds[plan.name] = existing.id;
          accountCurrency[plan.name] = existing.currency;
          continue;
        }
        final groupId =
            choices.accountGroups[plan.name] ?? plan.guessedGroup?.id;
        final group = groups.where((g) => g.id == groupId).firstOrNull;
        final currency = choices.currencies[plan.name] ?? twd;
        final id = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: plan.name,
                type: group?.defaultType ?? AccountType.other,
                groupId: Value(group?.id),
                sortOrder: Value(accountOrder++),
                currency: Value(currency),
                exchangeRate: Value(
                  currency == twd ? 1 : choices.rates[plan.name] ?? 1,
                ),
                includeInTotal: Value(
                  choices.includeInTotal[plan.name] ?? true,
                ),
              ),
            );
        accountIds[plan.name] = id;
        accountCurrency[plan.name] = currency;
        undo.accounts.add(id);
      }

      /// 存進資料庫的金額：台幣帳戶用換算後的台幣（和以前一樣）；
      /// 外幣帳戶用原始檔裡的外幣金額，單位是「分」。
      int stored(String account, double? original, int twdAmount) {
        final currency = accountCurrency[account] ?? twd;
        if (currency == twd) return twdAmount;
        return ((original ?? twdAmount) * currencyOf(currency).scale).round();
      }

      // 分類與子分類：同名的沿用，其他的新建（排在最後面）。
      final categories = await db.select(db.categories).get();
      final categoryIds = <(CategoryType, String), int>{};
      final subcategoryIds = <(int, String), int>{};
      for (final s in await db.select(db.subcategories).get()) {
        subcategoryIds[(s.categoryId, s.name)] = s.id;
      }
      var categoryOrder = await _nextSortOrder('categories');
      for (final e in entries) {
        if (e.category == null) continue;
        final type = _categoryType(e.type);
        final categoryId = categoryIds[(type, e.category!)] ??= await () async {
          final found = _findCategory(categories, type, e.category!);
          if (found != null) return found.id;
          final id = await db
              .into(db.categories)
              .insert(
                CategoriesCompanion.insert(
                  name: e.category!,
                  type: type,
                  icon: newCategoryIcon,
                  color: newCategoryColor,
                  sortOrder: Value(categoryOrder++),
                ),
              );
          undo.categories.add(id);
          return id;
        }();
        final sub = e.subcategory;
        if (sub != null && !subcategoryIds.containsKey((categoryId, sub))) {
          final order = await _nextSortOrder(
            'subcategories',
            where: 'category_id = $categoryId',
          );
          final id = await db
              .into(db.subcategories)
              .insert(
                SubcategoriesCompanion.insert(
                  categoryId: categoryId,
                  name: sub,
                  sortOrder: Value(order),
                ),
              );
          subcategoryIds[(categoryId, sub)] = id;
          undo.subcategories.add(id);
        }
      }

      final batchId = await db
          .into(db.importBatches)
          .insert(
            ImportBatchesCompanion.insert(
              source: preview.parsed.source,
              fileName: fileName,
              importedAt: now,
              entryCount: entries.length,
            ),
          );

      for (final e in entries) {
        final categoryId = e.category == null
            ? null
            : categoryIds[(_categoryType(e.type), e.category!)];
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: e.type,
                amount: stored(e.account, e.foreignAmount, e.amount),
                accountId: accountIds[e.account]!,
                toAccountId: Value(
                  e.toAccount == null ? null : accountIds[e.toAccount]!,
                ),
                // 不同幣別的轉帳：轉入帳戶收到的金額（轉入帳戶的單位）。
                toAmount: Value(
                  e.toAccount != null &&
                          accountCurrency[e.toAccount] !=
                              accountCurrency[e.account]
                      ? stored(
                          e.toAccount!,
                          e.toForeignAmount ?? e.foreignAmount,
                          e.amount,
                        )
                      : null,
                ),
                categoryId: Value(categoryId),
                subcategoryId: Value(
                  e.subcategory == null
                      ? null
                      : subcategoryIds[(categoryId!, e.subcategory!)],
                ),
                occurredOn: e.date,
                note: Value(e.note),
                importBatchId: Value(batchId),
                importKey: Value(e.key),
              ),
            );
      }

      // 目前餘額：反推期初餘額 = 目前餘額 − 所有紀錄造成的變化。
      for (final MapEntry(key: name, value: target)
          in choices.balances.entries) {
        final id = accountIds[name];
        if (id == null) continue;
        final account = await (db.select(
          db.accounts,
        )..where((a) => a.id.equals(id))).getSingle();
        final change = await _netChange(id);
        if (!undo.accounts.contains(id)) {
          undo.initialBalances[id] = account.initialBalance;
        }
        await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(
          AccountsCompanion(initialBalance: Value(target - change)),
        );
      }

      await (db.update(db.importBatches)..where((b) => b.id.equals(batchId)))
          .write(ImportBatchesCompanion(undoData: Value(undo.encode())));

      // 記住這次的對應，下次匯入同一個帳號時自動對上。撤銷匯入時不會忘記。
      for (final MapEntry(key: name, value: target)
          in preview.mapping.entries) {
        if (target.isNew || name.trim().length > 40) continue;
        await db.accountAliasesDao.remember(name, target.accountId);
      }

      return ImportResult(
        batchId: batchId,
        entryCount: entries.length,
        months: monthlyTotals(entries),
        balances: [
          for (final plan in preview.accounts)
            if (accountIds[plan.name] case final id?)
              (plan.name, await _balance(id), accountCurrency[plan.name]!),
        ],
      );
    });
  }

  /// 撤銷一次匯入：刪掉這一批的紀錄；這次匯入建立、而且沒有其他紀錄用到的
  /// 帳戶、分類、子分類也一起刪掉；改過的期初餘額改回原本的。
  ///
  /// [keepAccounts] 為 true 時，帳戶（包括期初餘額、群組、幣別這些匯入後改過的設定）
  /// 全部保留，只刪紀錄。用在「設定好外幣帳戶後重新匯入」：重新匯入時同名的帳戶會直接併入。
  /// 回傳刪掉的紀錄筆數。
  Future<int> undo(int batchId, {bool keepAccounts = false}) {
    return db.transaction(() async {
      final batch = await (db.select(
        db.importBatches,
      )..where((b) => b.id.equals(batchId))).getSingleOrNull();
      if (batch == null) throw StateError('找不到這次匯入，可能已經撤銷了');
      final undo = _UndoData.decode(batch.undoData);

      final deleted = await (db.delete(
        db.transactions,
      )..where((t) => t.importBatchId.equals(batchId))).go();

      for (final MapEntry(key: id, value: balance)
          in keepAccounts
              ? const <int, int>{}.entries
              : undo.initialBalances.entries) {
        await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(
          AccountsCompanion(initialBalance: Value(balance)),
        );
      }
      for (final id in undo.subcategories) {
        await db.customStatement(
          'DELETE FROM subcategories WHERE id = ?1 AND NOT EXISTS '
          '(SELECT 1 FROM transactions WHERE subcategory_id = ?1) AND NOT EXISTS '
          '(SELECT 1 FROM recurring_rules WHERE subcategory_id = ?1)',
          [id],
        );
      }
      for (final id in undo.categories) {
        final used = await db
            .customSelect(
              'SELECT EXISTS (SELECT 1 FROM transactions WHERE category_id = ?1) '
              'OR EXISTS (SELECT 1 FROM budgets WHERE category_id = ?1) '
              'OR EXISTS (SELECT 1 FROM recurring_rules WHERE category_id = ?1) AS used',
              variables: [Variable.withInt(id)],
            )
            .getSingle();
        if (used.read<bool>('used')) continue;
        await db.customStatement(
          'DELETE FROM subcategories WHERE category_id = ?',
          [id],
        );
        await db.customStatement('DELETE FROM categories WHERE id = ?', [id]);
      }
      for (final id in keepAccounts ? const <int>[] : undo.accounts) {
        await db.customStatement(
          'DELETE FROM accounts WHERE id = ?1 AND NOT EXISTS '
          '(SELECT 1 FROM transactions WHERE account_id = ?1 OR to_account_id = ?1) '
          'AND NOT EXISTS (SELECT 1 FROM recurring_rules '
          'WHERE account_id = ?1 OR to_account_id = ?1)',
          [id],
        );
      }
      await (db.delete(
        db.importBatches,
      )..where((b) => b.id.equals(batchId))).go();
      // customStatement 不會通知畫面，手動告訴 drift 哪些表變了。
      db.markTablesUpdated({db.accounts, db.categories, db.subcategories});
      return deleted;
    });
  }

  /// 所有匯入，新的在前。
  Stream<List<ImportBatch>> watchBatches() {
    return (db.select(db.importBatches)..orderBy([
          (b) => OrderingTerm.desc(b.importedAt),
          (b) => OrderingTerm.desc(b.id),
        ]))
        .watch();
  }

  /// 這次匯入的紀錄目前還剩幾筆（使用者可能刪掉了一些）。
  Future<int> remainingCount(int batchId) async {
    final row = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM transactions WHERE import_batch_id = ?',
          variables: [Variable.withInt(batchId)],
        )
        .getSingle();
    return row.read<int>('n');
  }

  Future<int> _nextSortOrder(String table, {String where = '1'}) async {
    final row = await db
        .customSelect(
          'SELECT COALESCE(MAX(sort_order) + 1, 0) AS n FROM $table WHERE $where',
        )
        .getSingle();
    return row.read<int>('n');
  }

  /// 所有紀錄對這個帳戶造成的變化（不含期初餘額）。
  Future<int> _netChange(int accountId) async {
    final row = await db
        .customSelect(
          '''
SELECT
  COALESCE((SELECT SUM(CASE type WHEN 'income' THEN amount ELSE -amount END)
            FROM transactions WHERE account_id = ?1), 0)
  + COALESCE((SELECT SUM(COALESCE(to_amount, amount)) FROM transactions
              WHERE type = 'transfer' AND to_account_id = ?1), 0) AS n
''',
          variables: [Variable.withInt(accountId)],
        )
        .getSingle();
    return row.read<int>('n');
  }

  Future<int> _balance(int accountId) async {
    final account = await (db.select(
      db.accounts,
    )..where((a) => a.id.equals(accountId))).getSingle();
    return account.initialBalance + await _netChange(accountId);
  }
}

/// 依名稱猜帳戶的種類，使用者可以在預覽畫面修改。
AccountType guessAccountType(String name) {
  final lower = name.toLowerCase();
  if (['悠遊', '一卡通', 'icash', 'pay'].any(lower.contains)) {
    return AccountType.other;
  }
  if (lower.contains('信用') || lower.contains('卡')) return AccountType.credit;
  if (lower.contains('現金') || lower.contains('錢包')) return AccountType.cash;
  if ([
    '銀行', '活存', '數存', '數位', '帳戶', '郵局', '儲蓄', '外幣', '證券', //
  ].any(lower.contains)) {
    return AccountType.bank;
  }
  return AccountType.other;
}

/// 依名稱猜帳戶要放在哪個群組：有「儲值卡」「電子支付」這類自己建的群組時優先用它們，
/// 否則依 [guessAccountType] 放進對應的預設群組。
AccountGroup? guessAccountGroup(String name, List<AccountGroup> groups) {
  AccountGroup? named(List<String> keywords) =>
      groups.where((g) => keywords.any(g.name.contains)).firstOrNull;
  final lower = name.toLowerCase();
  if (['悠遊', '一卡通', 'icash', '儲值', '點點卡', '捷利卡'].any(lower.contains)) {
    final group = named(['儲值']);
    if (group != null) return group;
  }
  if (lower.contains('pay') || lower.contains('支付')) {
    final group = named(['電子支付', '行動支付', '支付']);
    if (group != null) return group;
  }
  final type = guessAccountType(name);
  return groups.where((g) => g.defaultType == type).firstOrNull ??
      groups.firstOrNull;
}

/// 一筆紀錄對各帳戶餘額的影響。
List<(String, int)> _accountEffects(ImportEntry e) => switch (e.type) {
  TransactionType.income => [(e.account, e.amount)],
  TransactionType.expense => [(e.account, -e.amount)],
  TransactionType.transfer => [
    (e.account, -e.amount),
    (e.toAccount!, e.amount),
  ],
};

CategoryType _categoryType(TransactionType type) =>
    type == TransactionType.income ? CategoryType.income : CategoryType.expense;

/// 同類型、同名的分類；有隱藏和沒隱藏的同名分類時，優先用沒隱藏的。
Category? _findCategory(List<Category> all, CategoryType type, String name) {
  final matches = all.where((c) => c.type == type && c.name == name).toList()
    ..sort((a, b) => (a.isHidden ? 1 : 0) - (b.isHidden ? 1 : 0));
  return matches.firstOrNull;
}

/// 每個月的支出、收入合計（不含轉帳），月份由舊到新。
List<MonthTotal> monthlyTotals(List<ImportEntry> entries) {
  final map = <String, MonthTotal>{};
  for (final e in entries) {
    if (e.type == TransactionType.transfer) continue;
    final month = e.date.substring(0, 7);
    final t = map.putIfAbsent(month, () => MonthTotal(month));
    if (e.type == TransactionType.expense) {
      t.expense += e.amount;
    } else {
      t.income += e.amount;
    }
  }
  return map.values.toList()..sort((a, b) => a.month.compareTo(b.month));
}

class MonthTotal {
  MonthTotal(this.month);

  /// `YYYY-MM`
  final String month;
  int expense = 0;
  int income = 0;
}

/// 預覽：檔案裡的帳戶對應到哪裡。
class AccountPlan {
  AccountPlan({required this.name, this.existing, this.guessedGroup});

  final String name;

  /// 已經有同名的帳戶時，匯入的紀錄會記在它底下。
  final Account? existing;

  /// 新帳戶預設放的群組（依名稱猜的）。
  final AccountGroup? guessedGroup;

  /// 這次匯入的紀錄造成的餘額變化（台幣，原始檔換算後的金額）。
  int netChange = 0;
  int entryCount = 0;
}

/// 截圖匯入時，和要匯入的紀錄同一天、同帳戶、同金額的現有紀錄。
class PossibleMatch {
  const PossibleMatch(this.existing, this.categoryName);

  final TransactionEntry existing;

  /// 現有紀錄的分類名稱（轉帳沒有）。
  final String? categoryName;
}

class ImportPreview {
  const ImportPreview({
    required this.parsed,
    required this.entries,
    required this.alreadyImported,
    required this.accounts,
    required this.newCategories,
    required this.newSubcategories,
    required this.duplicates,
    this.possibleMatches = const {},
    this.unknownAccounts = const [],
    this.mapping = const {},
    this.skippedByMapping = 0,
  });

  final ParsedImport parsed;

  /// 檔案裡和現有帳戶名稱都不一樣的帳戶名稱（依第一次出現的順序）。
  final List<UnknownAccount> unknownAccounts;

  /// 每個不認識的名稱實際對應到哪裡（使用者的選擇，或自動對應）。
  /// [entries] 已經照這個改寫過。
  final Map<String, AccountTarget> mapping;

  /// 依對應改寫後不能匯入的筆數：兩邊都不是我的帳戶，或兩邊對應到同一個帳戶。
  final int skippedByMapping;

  /// 還沒匯入過的紀錄。
  final List<ImportEntry> entries;

  /// 之前已經匯入過、這次會略過的筆數。
  final int alreadyImported;
  final List<AccountPlan> accounts;
  final List<(CategoryType, String)> newCategories;

  /// （類型、主分類、子分類）
  final List<(CategoryType, String, String)> newSubcategories;

  /// 內容完全相同的紀錄，每組至少兩筆。
  final List<List<ImportEntry>> duplicates;

  /// 可能已經記過的紀錄（只有截圖匯入會比對）：`{指紋: 現有紀錄}`。
  /// 預設不匯入，使用者可以逐筆勾回來（[ImportChoices.skipKeys]）。
  final Map<String, PossibleMatch> possibleMatches;

  int count(TransactionType type) =>
      entries.where((e) => e.type == type).length;
}

/// 使用者在預覽畫面做的選擇。
class ImportChoices {
  const ImportChoices({
    this.accountGroups = const {},
    this.currencies = const {},
    this.rates = const {},
    this.includeInTotal = const {},
    this.balances = const {},
    this.duplicateKeep = const {},
    this.skipKeys = const {},
  });

  /// 新帳戶的群組 id（沒有指定的用猜的）。
  final Map<String, int> accountGroups;

  /// 新帳戶的幣別（沒有指定的是台幣）。外幣帳戶會用原始檔裡的外幣金額。
  final Map<String, String> currencies;

  /// 新的外幣帳戶的匯率（1 單位外幣等於多少台幣）。
  final Map<String, double> rates;

  /// 新帳戶是否計入總資產（沒有指定的計入）。
  final Map<String, bool> includeInTotal;

  /// 帳戶在原本 App 裡的目前餘額，帳戶幣別的單位（沒有填的不改期初餘額）。
  final Map<String, int> balances;

  /// 內容完全相同的紀錄要匯入幾筆（key 是 [ImportEntry.contentKey]；沒有指定的全部匯入）。
  final Map<String, int> duplicateKeep;

  /// 不匯入的紀錄的指紋（「可能已經記過」裡沒有勾的）。
  final Set<String> skipKeys;

  List<ImportEntry> selectedEntries(ImportPreview preview) {
    final taken = <String, int>{};
    return [
      for (final e in preview.entries)
        // 先看 skipKeys：略過的不算進「完全相同的紀錄要匯入幾筆」。
        if (!skipKeys.contains(e.key) &&
            taken.update(e.contentKey, (n) => n + 1, ifAbsent: () => 1) <=
                (duplicateKeep[e.contentKey] ?? 1 << 30))
          e,
    ];
  }
}

class ImportResult {
  const ImportResult({
    required this.batchId,
    required this.entryCount,
    required this.months,
    required this.balances,
  });

  final int batchId;
  final int entryCount;
  final List<MonthTotal> months;

  /// （帳戶名稱、匯入後的餘額、幣別）。餘額是帳戶幣別的單位。
  final List<(String, int, String)> balances;
}

/// 撤銷要用的資訊，存成 JSON 放在 import_batches.undo_data。
class _UndoData {
  _UndoData();

  factory _UndoData.decode(String text) {
    final map = jsonDecode(text) as Map<String, dynamic>;
    List<int> ids(String key) => [
      for (final v in (map[key] as List?) ?? const []) v as int,
    ];
    return _UndoData()
      ..accounts.addAll(ids('accounts'))
      ..categories.addAll(ids('categories'))
      ..subcategories.addAll(ids('subcategories'))
      ..initialBalances.addAll({
        for (final MapEntry(:key, :value)
            in ((map['initialBalances'] as Map?) ?? const {}).entries)
          int.parse(key as String): value as int,
      });
  }

  final accounts = <int>[];
  final categories = <int>[];
  final subcategories = <int>[];

  /// 既有帳戶原本的期初餘額。
  final initialBalances = <int, int>{};

  String encode() => jsonEncode({
    'accounts': accounts,
    'categories': categories,
    'subcategories': subcategories,
    'initialBalances': {
      for (final MapEntry(:key, :value) in initialBalances.entries)
        '$key': value,
    },
  });
}
