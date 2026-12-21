import 'package:drift/drift.dart';

import '../../core/currency.dart';
import '../../core/local_date.dart';
import '../database.dart';
import 'record_search.dart';

export 'record_search.dart';

part 'transactions_dao.g.dart';

/// 一筆紀錄加上它的帳戶與分類，列表顯示時不用再另外查。
class TransactionDetails {
  const TransactionDetails({
    required this.entry,
    required this.account,
    this.toAccount,
    this.category,
    this.subcategory,
  });

  final TransactionEntry entry;

  /// 支出、收入：所屬帳戶；轉帳：轉出帳戶。
  final Account account;

  /// 只有轉帳有：轉入帳戶。
  final Account? toAccount;

  /// 轉帳沒有分類。
  final Category? category;

  /// 子分類；沒有指定時是 null。
  final Subcategory? subcategory;

  /// 換算成台幣的金額（依帳戶的匯率），統計、每月合計用這個。
  /// 台幣帳戶的紀錄就是原本的金額。
  int get twdAmount => account.twdValue(entry.amount);

  /// 轉入帳戶收到的金額（轉入帳戶的單位）：不同幣別時是 to_amount，否則等於 amount。
  int get receivedAmount => entry.toAmount ?? entry.amount;

  /// 列表上顯示的分類名稱：有子分類時是「飲食・午餐」，沒有時是「飲食」。
  String get categoryLabel {
    final name = category?.name ?? '';
    return subcategory == null ? name : '$name・${subcategory!.name}';
  }
}

@DriftAccessor(tables: [Transactions, Categories, Subcategories, Accounts])
class TransactionsDao extends DatabaseAccessor<AppDatabase>
    with _$TransactionsDaoMixin {
  TransactionsDao(super.attachedDatabase);

  Future<int> addExpense({
    required int amount,
    required int accountId,
    required int categoryId,
    int? subcategoryId,
    required DateTime date,
    String note = '',
  }) {
    return addEntry(
      type: TransactionType.expense,
      amount: amount,
      accountId: accountId,
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      date: date,
      note: note,
    );
  }

  Future<int> addIncome({
    required int amount,
    required int accountId,
    required int categoryId,
    int? subcategoryId,
    required DateTime date,
    String note = '',
  }) {
    return addEntry(
      type: TransactionType.income,
      amount: amount,
      accountId: accountId,
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      date: date,
      note: note,
    );
  }

  Future<int> addTransfer({
    required int amount,
    required int fromAccountId,
    required int toAccountId,
    int? toAmount,
    required DateTime date,
    String note = '',
  }) {
    return addEntry(
      type: TransactionType.transfer,
      amount: amount,
      accountId: fromAccountId,
      toAccountId: toAccountId,
      toAmount: toAmount,
      date: date,
      note: note,
    );
  }

  /// 新增任一種紀錄。表單用這個；程式裡直接呼叫時，
  /// [addExpense]、[addIncome]、[addTransfer] 的參數比較不容易填錯。
  Future<int> addEntry({
    required TransactionType type,
    required int amount,
    required int accountId,
    int? toAccountId,
    int? toAmount,
    int? categoryId,
    int? subcategoryId,
    required DateTime date,
    String note = '',
  }) async {
    final row = await validatedRow(
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: toAccountId,
      toAmount: toAmount,
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      date: date,
      note: note,
    );
    return into(transactions).insert(row);
  }

  /// 整筆替換一筆紀錄的內容（編輯表單用），可以連類型一起改，
  /// 例如把支出改成轉帳。驗證規則和新增相同。
  Future<void> replaceEntry(
    int id, {
    required TransactionType type,
    required int amount,
    required int accountId,
    int? toAccountId,
    int? toAmount,
    int? categoryId,
    int? subcategoryId,
    required DateTime date,
    String note = '',
  }) async {
    final row = await validatedRow(
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: toAccountId,
      toAmount: toAmount,
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      date: date,
      note: note,
    );
    final updated = await (update(transactions)..where((t) => t.id.equals(id)))
        .write(row.copyWith(updatedAt: Value(DateTime.now())));
    if (updated == 0) throw StateError('找不到紀錄 $id，可能已被刪除');
  }

  /// 檢查欄位組合，通過的話組出要寫入的資料。
  /// 固定收支（RecurringDao）也用它檢查，規則和紀錄完全一樣。
  ///
  /// 錯誤訊息是中文，可以直接顯示給使用者；資料庫的 CHECK 是最後防線，
  /// 它的錯誤訊息是英文 SQL 錯誤，不適合給使用者看。
  Future<TransactionsCompanion> validatedRow({
    required TransactionType type,
    required int amount,
    required int accountId,
    required int? toAccountId,
    int? toAmount,
    required int? categoryId,
    int? subcategoryId,
    required DateTime date,
    required String note,
  }) async {
    if (amount <= 0) throw ArgumentError('金額必須大於 0');

    if (type == TransactionType.transfer) {
      if (toAccountId == null) throw ArgumentError('請選擇轉入帳戶');
      if (toAccountId == accountId) throw ArgumentError('轉出與轉入帳戶不能相同');
      categoryId = null; // 轉帳一律沒有分類
      subcategoryId = null;
      // 幣別不同才需要轉入金額；同幣別時轉入金額就是轉出金額。
      final from = await _account(accountId);
      final to = await _account(toAccountId);
      if (from.currency != to.currency) {
        if (toAmount == null || toAmount <= 0) {
          throw ArgumentError('兩個帳戶的幣別不同，請輸入轉入金額');
        }
      } else {
        toAmount = null;
      }
    } else {
      toAmount = null;
      if (categoryId == null) throw ArgumentError('請選擇分類');
      final category = await (select(
        categories,
      )..where((c) => c.id.equals(categoryId!))).getSingleOrNull();
      if (category == null) throw ArgumentError('找不到分類 $categoryId');
      final expected = type == TransactionType.expense
          ? CategoryType.expense
          : CategoryType.income;
      if (category.type != expected) {
        final label = type == TransactionType.expense ? '支出' : '收入';
        throw ArgumentError('「${category.name}」不是$label分類');
      }
      toAccountId = null; // 收入、支出一律沒有轉入帳戶
      if (subcategoryId != null) {
        final sub = await (select(
          subcategories,
        )..where((s) => s.id.equals(subcategoryId!))).getSingleOrNull();
        if (sub == null) throw ArgumentError('找不到子分類 $subcategoryId');
        if (sub.categoryId != categoryId) {
          throw ArgumentError('「${sub.name}」不是「${category.name}」的子分類');
        }
      }
    }

    return TransactionsCompanion.insert(
      type: type,
      amount: amount,
      accountId: accountId,
      toAccountId: Value(toAccountId),
      toAmount: Value(toAmount),
      categoryId: Value(categoryId),
      subcategoryId: Value(subcategoryId),
      occurredOn: toDateKey(date),
      note: Value(note.trim()),
    );
  }

  Future<Account> _account(int id) async {
    final account = await (select(
      accounts,
    )..where((a) => a.id.equals(id))).getSingleOrNull();
    if (account == null) throw ArgumentError('找不到帳戶 $id');
    return account;
  }

  /// 修改一筆紀錄的部分欄位。[changes] 只需要放要改的欄位；更新時間會自動寫入。
  /// 注意：這個方法不做 [replaceEntry] 那些檢查，只適合改備註這類單純欄位。
  Future<void> updateEntry(int id, TransactionsCompanion changes) {
    return (update(transactions)..where((t) => t.id.equals(id))).write(
      changes.copyWith(updatedAt: Value(DateTime.now())),
    );
  }

  Future<void> deleteEntry(int id) {
    return (delete(transactions)..where((t) => t.id.equals(id))).go();
  }

  /// 最近新增的 [limit] 筆紀錄，後新增的在前（依編號，不是日期）。
  /// 新增紀錄畫面用來排常用分類、記住帳戶、建議備註（階段 19）。
  Stream<List<TransactionEntry>> watchRecent({int limit = 2000}) {
    return (select(transactions)
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(limit))
        .watch();
  }

  /// 監看某個月份的紀錄，日期新的在前；同一天內後新增的在前。
  Stream<List<TransactionEntry>> watchMonth(int year, int month) {
    final range = monthRange(year, month);
    return (select(transactions)
          ..where((t) => _inRange(t, range))
          ..orderBy([
            (t) => OrderingTerm.desc(t.occurredOn),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .watch();
  }

  /// 和 [watchMonth] 一樣，但每筆都附上帳戶與分類。
  Stream<List<TransactionDetails>> watchMonthDetails(int year, int month) {
    final range = monthRange(year, month);
    final (query, read) = _detailsQuery();
    query
      ..where(_inRange(transactions, range))
      ..orderBy([
        OrderingTerm.desc(transactions.occurredOn),
        OrderingTerm.desc(transactions.id),
      ]);
    return query.watch().map((rows) => rows.map(read).toList());
  }

  /// 監看所有紀錄（附帳戶與分類），從最舊排到最新。統計的趨勢、報表、淨資產走勢用。
  Stream<List<TransactionDetails>> watchAllDetails() {
    final (query, read) = _detailsQuery();
    query.orderBy([
      OrderingTerm.asc(transactions.occurredOn),
      OrderingTerm.asc(transactions.id),
    ]);
    return query.watch().map((rows) => rows.map(read).toList());
  }

  /// 某個帳戶的所有紀錄（轉出、轉入都算，附帳戶與分類），從最舊排到最新。
  /// 帳戶明細頁用（階段 16），由舊到新才能一路算出每一筆之後的餘額。
  Stream<List<TransactionDetails>> watchAccountDetails(int accountId) {
    final (query, read) = _detailsQuery();
    query
      ..where(
        transactions.accountId.equals(accountId) |
            transactions.toAccountId.equals(accountId),
      )
      ..orderBy([
        OrderingTerm.asc(transactions.occurredOn),
        OrderingTerm.asc(transactions.id),
      ]);
    return query.watch().map((rows) => rows.map(read).toList());
  }

  /// 所有紀錄（附帳戶與分類），從最舊排到最新。匯出 CSV 用。
  Future<List<TransactionDetails>> allDetails() async {
    final (query, read) = _detailsQuery();
    query.orderBy([
      OrderingTerm.asc(transactions.occurredOn),
      OrderingTerm.asc(transactions.id),
    ]);
    return (await query.get()).map(read).toList();
  }

  /// 指定的幾筆紀錄（附帳戶與分類），依日期排列。自動記入固定收支後，列出記了哪些。
  Future<List<TransactionDetails>> detailsByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final (query, read) = _detailsQuery();
    query
      ..where(transactions.id.isIn(ids))
      ..orderBy([
        OrderingTerm.asc(transactions.occurredOn),
        OrderingTerm.asc(transactions.id),
      ]);
    return (await query.get()).map(read).toList();
  }

  /// 一次載入幾筆搜尋結果（實際會多載幾筆，補滿最後一天）。
  static const searchPageSize = 200;

  /// 搜尋紀錄（階段 20）：符合 [search] 的筆數與合計，加上最新的約 [limit] 筆。
  ///
  /// 五萬筆紀錄的實測（桌機）：比對備註約 6 毫秒、合計約 20–40 毫秒、讀 200 筆約 6 毫秒；
  /// 但把五萬筆全部讀成 [TransactionDetails] 要 700 毫秒，所以分批載入。
  /// 載入的最後一天一定是完整的：先找出第 [limit] 筆的日期，再讀到那一天為止。
  Future<SearchResult> search(RecordSearch search, {required int limit}) async {
    final where = _searchWhere(search);

    // 合計：台幣帳戶直接加總；外幣依金額分組，每一筆各自換算、四捨五入，
    // 結果和 Totals.of 一筆一筆加完全相同。
    final key = CustomExpression<int>(
      "CASE WHEN accounts.currency = 'TWD' THEN 0 ELSE transactions.amount END",
    );
    final total = transactions.amount.sum();
    final count = transactions.id.count();
    final totalsQuery =
        selectOnly(transactions).join([
            innerJoin(
              accounts,
              accounts.id.equalsExp(transactions.accountId),
              useColumns: false,
            ),
          ])
          ..addColumns([
            transactions.type,
            accounts.currency,
            accounts.exchangeRate,
            key,
            total,
            count,
          ])
          ..where(where)
          ..groupBy([transactions.type, transactions.accountId, key]);
    var matched = 0;
    var income = 0;
    var expense = 0;
    for (final row in await totalsQuery.get()) {
      final n = row.read(count)!;
      matched += n;
      final type = transactions.type.converter.fromSql(
        row.read(transactions.type)!,
      );
      if (type == TransactionType.transfer) continue;
      final code = row.read(accounts.currency)!;
      final twdSum = code == twd
          ? row.read(total)!
          : n * toTwd(row.read(key)!, code, row.read(accounts.exchangeRate)!);
      if (type == TransactionType.income) {
        income += twdSum;
      } else {
        expense += twdSum;
      }
    }

    // 第 limit 筆的日期；不到 limit 筆時是 null，全部讀出來。
    String? cutoff;
    if (matched > limit) {
      final cutoffQuery =
          selectOnly(transactions).join([
              innerJoin(
                accounts,
                accounts.id.equalsExp(transactions.accountId),
                useColumns: false,
              ),
            ])
            ..addColumns([transactions.occurredOn])
            ..where(where)
            ..orderBy([
              OrderingTerm.desc(transactions.occurredOn),
              OrderingTerm.desc(transactions.id),
            ])
            ..limit(1, offset: limit - 1);
      cutoff = (await cutoffQuery.getSingle()).read(transactions.occurredOn);
    }

    final (query, read) = _detailsQuery();
    query
      ..where(
        cutoff == null
            ? where
            : where & transactions.occurredOn.isBiggerOrEqualValue(cutoff),
      )
      ..orderBy([
        OrderingTerm.desc(transactions.occurredOn),
        OrderingTerm.desc(transactions.id),
      ]);
    final items = (await query.get()).map(read).toList();
    return SearchResult(
      items: items,
      count: matched,
      income: income,
      expense: expense,
    );
  }

  /// 和 [search] 一樣，紀錄、帳戶、分類有變動時自動重新搜尋（例如在結果裡改了一筆）。
  Stream<SearchResult> watchSearch(RecordSearch search, {required int limit}) {
    final updates = attachedDatabase.tableUpdates(
      TableUpdateQuery.onAllTables([
        transactions,
        accounts,
        categories,
        subcategories,
      ]),
    );
    return Stream.multi((controller) {
      // 一次只跑一個查詢；跑的時候又有變動，跑完再補一次最新的。
      var running = false;
      var dirty = false;
      Future<void> run() async {
        if (running) {
          dirty = true;
          return;
        }
        running = true;
        do {
          dirty = false;
          try {
            final result = await this.search(search, limit: limit);
            if (!controller.isClosed) controller.add(result);
          } catch (error, stack) {
            if (!controller.isClosed) controller.addError(error, stack);
          }
        } while (dirty && !controller.isClosed);
        running = false;
      }

      run();
      final sub = updates.listen((_) => run());
      controller.onCancel = sub.cancel;
    });
  }

  Expression<bool> _searchWhere(RecordSearch search) {
    final conditions = <Expression<bool>>[
      for (final word in search.words)
        transactions.note.like('%${escapeLike(word)}%', escapeChar: r'\'),
      if (search.from != null)
        transactions.occurredOn.isBiggerOrEqualValue(search.from!),
      if (search.to != null)
        transactions.occurredOn.isSmallerOrEqualValue(search.to!),
      if (search.types.isNotEmpty) transactions.type.isInValues(search.types),
      if (search.accountIds.isNotEmpty)
        transactions.accountId.isIn(search.accountIds) |
            transactions.toAccountId.isIn(search.accountIds),
      if (search.hasCategoryFilter)
        Expression.or([
          if (search.categoryIds.isNotEmpty)
            transactions.categoryId.isIn(search.categoryIds),
          if (search.subcategoryIds.isNotEmpty)
            transactions.subcategoryId.isIn(search.subcategoryIds),
          if (search.bareCategoryIds.isNotEmpty)
            transactions.categoryId.isIn(search.bareCategoryIds) &
                transactions.subcategoryId.isNull(),
        ]),
      if (search.minAmount != null)
        const CustomExpression<double>(twdAmountSql)
            .isBiggerOrEqualValue(search.minAmount!.toDouble()),
      if (search.maxAmount != null)
        const CustomExpression<double>(twdAmountSql)
            .isSmallerOrEqualValue(search.maxAmount!.toDouble()),
    ];
    return conditions.isEmpty
        ? const Constant(true)
        : Expression.and(conditions);
  }

  /// 紀錄 join 帳戶與分類的查詢，以及把查詢結果的一列轉成 [TransactionDetails] 的函式。
  /// 條件和排序由呼叫的人加上。
  (
    JoinedSelectStatement<HasResultSet, dynamic>,
    TransactionDetails Function(TypedResult),
  )
  _detailsQuery() {
    // 同一張 accounts 表要 join 兩次（轉出、轉入），第二次要取別名，
    // 否則 SQL 分不出是哪一個。
    final toAccounts = alias(accounts, 'to_account');
    final query = select(transactions).join([
      innerJoin(accounts, accounts.id.equalsExp(transactions.accountId)),
      leftOuterJoin(
        toAccounts,
        toAccounts.id.equalsExp(transactions.toAccountId),
      ),
      leftOuterJoin(
        categories,
        categories.id.equalsExp(transactions.categoryId),
      ),
      leftOuterJoin(
        subcategories,
        subcategories.id.equalsExp(transactions.subcategoryId),
      ),
    ]);
    TransactionDetails read(TypedResult row) => TransactionDetails(
      entry: row.readTable(transactions),
      account: row.readTable(accounts),
      toAccount: row.readTableOrNull(toAccounts),
      category: row.readTableOrNull(categories),
      subcategory: row.readTableOrNull(subcategories),
    );
    return (query, read);
  }

  Expression<bool> _inRange($TransactionsTable t, MonthRange range) =>
      t.occurredOn.isBiggerOrEqualValue(range.start) &
      t.occurredOn.isSmallerThanValue(range.end);
}
