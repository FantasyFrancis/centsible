// 資料庫升級測試。
//
// generated/ 底下是 `dart run drift_dev make-migrations` 依 drift_schemas/ 產生的
// 「每個版本當時的資料表結構」，不要手動修改。
import 'package:centsible/data/daos/recurring_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/recurring/schedule.dart';
import 'package:centsible/data/seed.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('升級後的資料表結構，和全新安裝的完全一樣', () {
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('從版本 $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('升到版本 $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  // 這一組從版本 1 一路升到目前的版本（依序執行 from1To2、from2To3……），
  // 也一併驗證「0.7.0 直接更新到最新版」的情況。
  group('版本 1 → 2：手機上 0.7.0 的資料', () {
    late AppDatabase db;

    /// 模擬一支用過 0.7.0 的手機：
    /// - 預設分類：食（有紀錄）、衣（有預算）、住（沒用過）……、薪資（有紀錄）
    /// - 自己建的分類：寵物、飲食（和 舊記帳 App 的分類同名）
    /// - 自己建的帳戶、三種紀錄、預算
    setUp(() async {
      final schema = await verifier.schemaAt(1);
      schema.rawDatabase.execute('''
        INSERT INTO accounts (id, name, type, initial_balance, sort_order, is_archived, created_at)
          VALUES (1, '現金', 'cash', 0, 0, 0, 1764633600),
                 (2, '銀行', 'bank', 0, 1, 0, 1764633600),
                 (3, '信用卡', 'credit', -500, 2, 1, 1764633600);
        INSERT INTO categories (id, name, type, icon, color, sort_order, is_default, is_hidden) VALUES
          (1, '食', 'expense', 'restaurant', 4293880832, 0, 1, 0),
          (2, '衣', 'expense', 'checkroom', 4292418656, 1, 1, 0),
          (3, '住', 'expense', 'home', 4285353025, 2, 1, 0),
          (4, '行', 'expense', 'directions_car', 4280191205, 3, 1, 0),
          (5, '育', 'expense', 'school', 4282622023, 4, 1, 0),
          (6, '樂', 'expense', 'sports_esports', 4287505578, 5, 1, 0),
          (7, '其他', 'expense', 'more_horiz', 4285887861, 6, 1, 0),
          (8, '薪資', 'income', 'payments', 4278225275, 0, 1, 0),
          (9, '獎金', 'income', 'redeem', 4294551589, 1, 1, 0),
          (10, '其他', 'income', 'more_horiz', 4285887861, 2, 1, 0),
          (11, '寵物', 'expense', 'pets', 4287505578, 7, 0, 0),
          (12, '飲食', 'expense', 'local_cafe', 4293880832, 8, 0, 0);
        INSERT INTO transactions (id, type, amount, account_id, to_account_id, category_id, occurred_on, note, created_at, updated_at) VALUES
          (1, 'expense', 120, 1, NULL, 1, '2026-11-30', '早餐', 1764633600, 1764633600),
          (2, 'income', 50000, 2, NULL, 8, '2026-11-05', '', 1764633600, 1764633600),
          (3, 'transfer', 3000, 2, 1, NULL, '2026-11-06', '提款', 1764633600, 1764633600),
          (4, 'expense', 900, 3, NULL, 11, '2026-11-07', '飼料', 1764633600, 1764633600),
          (5, 'expense', 80, 1, NULL, 12, '2026-11-08', '', 1764633600, 1764633600);
        INSERT INTO budgets (id, category_id, amount) VALUES (1, NULL, 20000), (2, 2, 3000);
      ''');
      db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, AppDatabase.currentSchemaVersion);
    });
    tearDown(() => db.close());

    Future<List<Map<String, Object?>>> rows(String sql) async => [
      for (final row in await db.customSelect(sql).get()) row.data,
    ];

    test('帳戶、紀錄、預算完全不變；舊紀錄沒有子分類', () async {
      expect(
        await rows(
          'SELECT id, name, type, initial_balance, sort_order, is_archived FROM accounts',
        ),
        [
          {
            'id': 1,
            'name': '現金',
            'type': 'cash',
            'initial_balance': 0,
            'sort_order': 0,
            'is_archived': 0,
          },
          {
            'id': 2,
            'name': '銀行',
            'type': 'bank',
            'initial_balance': 0,
            'sort_order': 1,
            'is_archived': 0,
          },
          {
            'id': 3,
            'name': '信用卡',
            'type': 'credit',
            'initial_balance': -500,
            'sort_order': 2,
            'is_archived': 1,
          },
        ],
      );
      expect(
        await rows(
          'SELECT id, type, amount, account_id, to_account_id, category_id, subcategory_id, occurred_on, note FROM transactions',
        ),
        [
          {
            'id': 1,
            'type': 'expense',
            'amount': 120,
            'account_id': 1,
            'to_account_id': null,
            'category_id': 1,
            'subcategory_id': null,
            'occurred_on': '2026-11-30',
            'note': '早餐',
          },
          {
            'id': 2,
            'type': 'income',
            'amount': 50000,
            'account_id': 2,
            'to_account_id': null,
            'category_id': 8,
            'subcategory_id': null,
            'occurred_on': '2026-11-05',
            'note': '',
          },
          {
            'id': 3,
            'type': 'transfer',
            'amount': 3000,
            'account_id': 2,
            'to_account_id': 1,
            'category_id': null,
            'subcategory_id': null,
            'occurred_on': '2026-11-06',
            'note': '提款',
          },
          {
            'id': 4,
            'type': 'expense',
            'amount': 900,
            'account_id': 3,
            'to_account_id': null,
            'category_id': 11,
            'subcategory_id': null,
            'occurred_on': '2026-11-07',
            'note': '飼料',
          },
          {
            'id': 5,
            'type': 'expense',
            'amount': 80,
            'account_id': 1,
            'to_account_id': null,
            'category_id': 12,
            'subcategory_id': null,
            'occurred_on': '2026-11-08',
            'note': '',
          },
        ],
      );
      expect(await rows('SELECT * FROM budgets'), [
        {'id': 1, 'category_id': null, 'amount': 20000},
        {'id': 2, 'category_id': 2, 'amount': 3000},
      ]);
    });

    test('舊的預設分類：有紀錄或預算的隱藏，沒用過的移除', () async {
      expect(
        await rows(
          "SELECT id, name, is_hidden FROM categories WHERE id <= 10 ORDER BY id",
        ),
        [
          {'id': 1, 'name': '食', 'is_hidden': 1}, // 有紀錄
          {'id': 2, 'name': '衣', 'is_hidden': 1}, // 有預算
          {'id': 8, 'name': '薪資', 'is_hidden': 1}, // 有紀錄
        ],
      );
    });

    test('換成 舊記帳 App 的分類；自己建的分類保留，排在後面；同名的不重複建立', () async {
      final expense = await db.categoriesDao
          .watchByType(CategoryType.expense)
          .first;
      expect(expense.map((c) => c.name), [
        '飲食', '交通', '購物', '娛樂', '數位服務', '電信', //
        '醫療&健康', '學習', '送禮&捐贈', '金融&保險', '稅金', '其他雜項', //
        '寵物',
      ]);
      // 自己建的「飲食」直接沿用：編號、圖示都是原本的，紀錄也還在它底下。
      final food = expense.first;
      expect(food.id, 12);
      expect(food.icon, 'local_cafe');

      final income = await db.categoriesDao
          .watchByType(CategoryType.income)
          .first;
      expect(income.map((c) => c.name), ['主動收入', '被動收入', '意外收入']);
    });

    test('每個 舊記帳 App 分類的子分類都建好了，共 72 個', () async {
      expect(
        (await rows('SELECT COUNT(*) AS n FROM subcategories')).single['n'],
        72,
      );
      final subs = await rows(
        'SELECT name FROM subcategories WHERE category_id = 12 ORDER BY sort_order',
      );
      expect(subs.map((r) => r['name']), defaultCategories.first.subcategories);
    });

    test('升級後可以照常新增有子分類的紀錄', () async {
      final lunch =
          (await rows("SELECT id FROM subcategories WHERE name = '午餐'"))
                  .single['id']!
              as int;
      await db.transactionsDao.addExpense(
        amount: 150,
        accountId: 1,
        categoryId: 12,
        subcategoryId: lunch,
        date: DateTime(2026, 12, 2),
      );
      final details = await db.transactionsDao.allDetails();
      expect(details.last.subcategory?.name, '午餐');
    });
  });

  group('版本 2 → 3：手機上 0.8.0 的資料', () {
    late AppDatabase db;

    setUp(() async {
      final schema = await verifier.schemaAt(2);
      schema.rawDatabase.execute('''
        INSERT INTO accounts (id, name, type, initial_balance, sort_order, is_archived, created_at)
          VALUES (1, '現金', 'cash', 100, 0, 0, 1764633600);
        INSERT INTO categories (id, name, type, icon, color, sort_order, is_default, is_hidden)
          VALUES (1, '飲食', 'expense', 'restaurant', 4293880832, 0, 1, 0);
        INSERT INTO subcategories (id, category_id, name, sort_order, is_hidden)
          VALUES (1, 1, '午餐', 0, 0);
        INSERT INTO transactions (id, type, amount, account_id, to_account_id, category_id, subcategory_id, occurred_on, note, created_at, updated_at)
          VALUES (1, 'expense', 150, 1, NULL, 1, 1, '2026-12-01', '便當', 1764633600, 1764633600);
      ''');
      db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, AppDatabase.currentSchemaVersion);
    });
    tearDown(() => db.close());

    test('舊紀錄不變，不屬於任何一次匯入', () async {
      final row =
          (await db
                  .customSelect(
                    'SELECT amount, subcategory_id, note, import_batch_id, import_key FROM transactions',
                  )
                  .get())
              .single
              .data;
      expect(row, {
        'amount': 150,
        'subcategory_id': 1,
        'note': '便當',
        'import_batch_id': null,
        'import_key': null,
      });
      expect(
        (await db
                .customSelect('SELECT COUNT(*) AS n FROM import_batches')
                .getSingle())
            .data['n'],
        0,
      );
    });

    test('同一個匯入指紋只能有一筆；手動紀錄（沒有指紋）不受限制', () async {
      await db.customStatement(
        "INSERT INTO import_batches (source, file_name, imported_at, entry_count) "
        "VALUES ('cwmoney', 'a.csv', 1764633600, 1)",
      );
      Future<void> insert(String? key) => db.customStatement(
        "INSERT INTO transactions (type, amount, account_id, category_id, occurred_on, import_batch_id, import_key) "
        "VALUES ('expense', 10, 1, 1, '2026-12-02', ${key == null ? 'NULL' : 1}, ${key == null ? 'NULL' : "'$key'"})",
      );
      await insert('k1');
      await insert(null);
      await insert(null);
      await expectLater(insert('k1'), throwsA(anything));
    });
  });

  group('版本 3 → 4：手機上 0.9.0 的資料', () {
    late AppDatabase db;

    setUp(() async {
      final schema = await verifier.schemaAt(3);
      schema.rawDatabase.execute('''
        INSERT INTO accounts (id, name, type, initial_balance, sort_order, is_archived, created_at)
          VALUES (1, '現金', 'cash', 100, 0, 0, 1764633600),
                 (2, '甲銀行', 'bank', 5000, 1, 0, 1764633600),
                 (3, '甲銀信用卡', 'credit', -300, 2, 0, 1764633600),
                 (4, '悠遊卡', 'other', 50, 3, 1, 1764633600);
        INSERT INTO categories (id, name, type, icon, color, sort_order, is_default, is_hidden)
          VALUES (1, '飲食', 'expense', 'restaurant', 4293880832, 0, 1, 0);
        INSERT INTO transactions (id, type, amount, account_id, to_account_id, category_id, occurred_on, note, created_at, updated_at)
          VALUES (1, 'expense', 150, 1, NULL, 1, '2026-12-01', '便當', 1764633600, 1764633600),
                 (2, 'transfer', 1000, 2, 1, NULL, '2026-12-02', '', 1764633600, 1764633600);
      ''');
      db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, AppDatabase.currentSchemaVersion);
    });
    tearDown(() => db.close());

    test('建立四個預設群組，舊帳戶依種類放進對應的群組', () async {
      final groups = await db.accountGroupsDao.all();
      expect([for (final g in groups) g.name], ['現金', '銀行', '信用卡', '其他']);
      final byId = {for (final g in groups) g.id: g.name};
      final accounts = await (db.select(
        db.accounts,
      )..orderBy([(a) => OrderingTerm.asc(a.id)])).get();
      expect(
        [for (final a in accounts) byId[a.groupId]],
        ['現金', '銀行', '信用卡', '其他'],
      );
    });

    test('舊帳戶都是台幣、匯率 1、計入總資產；餘額不變', () async {
      final balances = await db.accountsDao
          .watchBalances(includeArchived: true)
          .first;
      for (final b in balances) {
        expect(b.account.currency, 'TWD');
        expect(b.account.exchangeRate, 1.0);
        expect(b.account.includeInTotal, isTrue);
      }
      final byName = {for (final b in balances) b.account.name: b.balance};
      expect(byName, {'現金': 950, '甲銀行': 4000, '甲銀信用卡': -300, '悠遊卡': 50});
    });

    test('舊紀錄沒有轉入金額；轉入金額只能用在轉帳', () async {
      final row =
          (await db
                  .customSelect(
                    'SELECT to_amount FROM transactions WHERE id = 2',
                  )
                  .getSingle())
              .data;
      expect(row['to_amount'], null);
      await expectLater(
        db.customStatement(
          'UPDATE transactions SET to_amount = 5 WHERE id = 1',
        ),
        throwsA(anything),
      );
    });
  });

  group('版本 4 → 5：手機上 0.10.0 的資料', () {
    late AppDatabase db;

    setUp(() async {
      final schema = await verifier.schemaAt(4);
      schema.rawDatabase.execute('''
        INSERT INTO account_groups (id, name, icon, sort_order, default_type)
          VALUES (1, '現金', 'cash', 0, 'cash');
        INSERT INTO accounts (id, name, type, initial_balance, sort_order, is_archived, created_at, group_id, currency, exchange_rate, include_in_total)
          VALUES (1, '現金', 'cash', 100, 0, 0, 1764633600, 1, 'TWD', 1.0, 1);
        INSERT INTO categories (id, name, type, icon, color, sort_order, is_default, is_hidden)
          VALUES (1, '飲食', 'expense', 'restaurant', 4293880832, 0, 1, 0);
        INSERT INTO transactions (id, type, amount, account_id, to_account_id, category_id, occurred_on, note, created_at, updated_at)
          VALUES (1, 'expense', 150, 1, NULL, 1, '2026-12-01', '便當', 1764633600, 1764633600);
      ''');
      db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, AppDatabase.currentSchemaVersion);
    });
    tearDown(() => db.close());

    test('舊紀錄不變，不屬於任何固定收支；固定收支是空的', () async {
      final row =
          (await db
                  .customSelect(
                    'SELECT amount, note, recurring_id FROM transactions',
                  )
                  .getSingle())
              .data;
      expect(row, {'amount': 150, 'note': '便當', 'recurring_id': null});
      expect(await db.recurringDao.all(), isEmpty);
      final balances = await db.accountsDao.watchBalances().first;
      expect(balances.single.balance, -50);
    });

    test('升級後可以新增固定收支並自動記入', () async {
      final id = await db.recurringDao.createRule(
        const RecurringEntry(
          name: '早餐',
          type: TransactionType.expense,
          amount: 60,
          accountId: 1,
          categoryId: 1,
        ),
        Schedule(unit: RepeatUnit.month, day: 2, start: DateTime(2026, 12, 1)),
        today: DateTime(2026, 12, 1),
      );
      final result = await db.recurringDao.runDue(DateTime(2026, 12, 2));
      expect(result.created, hasLength(1));
      final row =
          (await db
                  .customSelect(
                    'SELECT recurring_id FROM transactions WHERE id = ?',
                    variables: [Variable.withInt(result.created.single)],
                  )
                  .getSingle())
              .data;
      expect(row['recurring_id'], id);
    });
  });

  group('版本 5 → 6：手機上 1.0.2 的資料', () {
    late AppDatabase db;

    setUp(() async {
      final schema = await verifier.schemaAt(5);
      schema.rawDatabase.execute('''
        INSERT INTO account_groups (id, name, icon, sort_order, default_type)
          VALUES (1, '銀行', 'bank', 0, 'bank');
        INSERT INTO accounts (id, name, type, initial_balance, sort_order, is_archived, created_at, group_id, currency, exchange_rate, include_in_total)
          VALUES (1, '薪轉戶', 'bank', 1000, 0, 0, 1764633600, 1, 'TWD', 1.0, 1),
                 (2, '備用戶', 'bank', 0, 1, 0, 1764633600, 1, 'TWD', 1.0, 1);
        INSERT INTO transactions (id, type, amount, account_id, to_account_id, category_id, occurred_on, note, created_at, updated_at)
          VALUES (1, 'transfer', 300, 1, 2, NULL, '2026-12-01', '', 1764633600, 1764633600);
      ''');
      db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, AppDatabase.currentSchemaVersion);
    });
    tearDown(() => db.close());

    test('帳戶和紀錄不變；別名是空的', () async {
      final balances = await db.accountsDao.watchBalances().first;
      expect(
        {for (final b in balances) b.account.name: b.balance},
        {'薪轉戶': 700, '備用戶': 300},
      );
      expect(await db.accountAliasesDao.all(), isEmpty);
    });

    test('升級後可以新增別名；刪除帳戶時別名一起刪除', () async {
      final id = await db.accountsDao.createAccount(name: '新帳戶');
      await db.accountAliasesDao.setForAccount(id, ['5678']);
      expect(await db.accountAliasesDao.forAccount(id), ['5678']);
      await db.accountsDao.deleteAccount(id);
      expect(await db.accountAliasesDao.all(), isEmpty);
    });
  });

  group('版本 6 → 7：手機上 1.2.0 的資料', () {
    late AppDatabase db;

    setUp(() async {
      final schema = await verifier.schemaAt(6);
      schema.rawDatabase.execute('''
        INSERT INTO account_groups (id, name, icon, sort_order, default_type)
          VALUES (1, '銀行', 'bank', 0, 'bank');
        INSERT INTO accounts (id, name, type, initial_balance, sort_order, is_archived, created_at, group_id, currency, exchange_rate, include_in_total)
          VALUES (1, '薪轉戶', 'bank', 1000, 0, 0, 1764633600, 1, 'TWD', 1.0, 1);
        INSERT INTO categories (id, name, type, icon, color, sort_order, is_default, is_hidden)
          VALUES (1, '交通', 'expense', 'directions_car', 4293880832, 0, 1, 0);
        INSERT INTO recurring_rules (id, name, type, amount, account_id, category_id, note, unit, interval, day, start_date, end_date, next_due, confirm_first, is_paused, created_at)
          VALUES (1, '車貸', 'expense', 8000, 1, 1, '', 'month', 1, 5, '2026-01-01', '2027-12-05', '2026-12-05', 0, 0, 1764633600),
                 (2, '訂閱', 'expense', 300, 1, 1, '', 'month', 1, 10, '2026-01-01', NULL, '2026-12-10', 0, 0, 1764633600);
      ''');
      db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, AppDatabase.currentSchemaVersion);
    });
    tearDown(() => db.close());

    test('舊的固定收支不變：沒有期數，結束日期照舊', () async {
      final rules = {for (final r in await db.recurringDao.all()) r.name: r};
      expect(rules['車貸']!.endDate, '2027-12-05');
      expect(rules['車貸']!.nextDue, '2026-12-05');
      expect(rules['車貸']!.totalCount, isNull);
      expect(rules['車貸']!.paidBefore, 0);
      expect(rules['訂閱']!.endDate, isNull);
    });

    test('升級後可以設共幾期', () async {
      await db.recurringDao.updateRule(
        1,
        const RecurringEntry(
          name: '車貸',
          type: TransactionType.expense,
          amount: 8000,
          accountId: 1,
          categoryId: 1,
        ),
        Schedule(
          unit: RepeatUnit.month,
          day: 5,
          start: DateTime(2026, 12, 1),
          totalCount: 60,
          paidBefore: 48,
        ),
        today: DateTime(2026, 12, 1),
      );
      final rule = (await db.recurringDao.findById(1))!;
      expect(rule.totalCount, 60);
      expect(rule.endDate, '2027-11-05');
    });
  });

  group('版本 7 → 8：手機上 1.3.0 的資料', () {
    late AppDatabase db;

    setUp(() async {
      final schema = await verifier.schemaAt(7);
      schema.rawDatabase.execute('''
        INSERT INTO account_groups (id, name, icon, sort_order, default_type)
          VALUES (1, '現金', 'cash', 0, 'cash');
        INSERT INTO accounts (id, name, type, initial_balance, sort_order, is_archived, created_at, group_id, currency, exchange_rate, include_in_total)
          VALUES (1, '錢包', 'cash', 1000, 0, 0, 1764633600, 1, 'TWD', 1.0, 1);
        INSERT INTO categories (id, name, type, icon, color, sort_order, is_default, is_hidden)
          VALUES (1, '飲食', 'expense', 'restaurant', 4293880832, 0, 1, 0);
        INSERT INTO transactions (id, type, amount, account_id, category_id, occurred_on, note, created_at, updated_at)
          VALUES (1, 'expense', 60, 1, 1, '2026-12-01', '早餐', 1764633600, 1764633600);
      ''');
      db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, AppDatabase.currentSchemaVersion);
    });
    tearDown(() => db.close());

    test('舊資料不變，常用範本是空的，可以新增', () async {
      expect(await db.transactionsDao.allDetails(), hasLength(1));
      expect(await db.templatesDao.watchAll().first, isEmpty);
      await db.templatesDao.createTemplate(
        name: '早餐',
        type: TransactionType.expense,
        amount: 60,
        accountId: 1,
        categoryId: 1,
      );
      final list = await db.templatesDao.watchAll().first;
      expect(list.single.name, '早餐');
    });
  });
}
