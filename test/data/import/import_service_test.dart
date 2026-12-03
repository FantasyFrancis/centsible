import 'dart:io';

import 'package:centsible/data/backup/backup_service.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/import/import_parser.dart';
import 'package:centsible/data/import/import_service.dart';
import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late AppDatabase db;
  late ImportService service;
  final now = DateTime(2026, 12, 2, 15, 30);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    service = ImportService(db);
  });
  tearDown(() => db.close());

  Future<ImportPreview> previewOf(String csv) =>
      service.preview(parseImportFile(csv));

  Future<ImportResult> importSample({
    ImportChoices choices = const ImportChoices(),
  }) async => service.run(
    await previewOf(cwSample()),
    choices: choices,
    fileName: 'cwmoney.csv',
    now: now,
  );

  Future<Map<String, Object?>> counts() async =>
      (await db
              .customSelect(
                'SELECT (SELECT COUNT(*) FROM transactions) AS t, '
                '(SELECT COUNT(*) FROM accounts) AS a, '
                '(SELECT COUNT(*) FROM categories) AS c, '
                '(SELECT COUNT(*) FROM subcategories) AS s, '
                '(SELECT COUNT(*) FROM import_batches) AS b',
              )
              .getSingle())
          .data;

  Future<Map<String, int>> balances() async => {
    for (final a
        in await db.accountsDao.watchBalances(includeArchived: true).first)
      a.account.name: a.balance,
  };

  group('預覽', () {
    test('帳戶：同名的沿用，其他的新建並猜種類；算出每個帳戶的淨變化', () async {
      final preview = await previewOf(cwSample());
      final accounts = {for (final a in preview.accounts) a.name: a};
      expect(accounts.keys.toSet(), {'現金', '數位帳戶', '甲銀信用卡', '日幣帳戶'});
      expect(accounts['現金']!.existing?.name, '現金');
      expect(accounts['數位帳戶']!.existing, isNull);
      expect(accounts['數位帳戶']!.guessedGroup?.name, '銀行');
      expect(accounts['甲銀信用卡']!.guessedGroup?.name, '信用卡');
      // 現金：-120 ×2、轉入 +1,000、下午茶 -90
      expect(accounts['現金']!.netChange, 670);
      // 數位帳戶：薪水 +50,000、轉出 -3,000、-1,000、手續費 -15
      expect(accounts['數位帳戶']!.netChange, 45985);
      expect(accounts['甲銀信用卡']!.netChange, 3000 - 800);
    });

    test('分類：CWMoney 的分類都已經有了，只有「寵物」和兩個子分類要新建', () async {
      final preview = await previewOf(cwSample());
      expect(preview.newCategories, [(CategoryType.expense, '寵物')]);
      expect(preview.newSubcategories.toSet(), {
        (CategoryType.expense, '寵物', '飼料'),
        (CategoryType.expense, '飲食', '下午茶'),
      });
    });

    test('完全相同的紀錄分成一組', () async {
      final preview = await previewOf(cwSample());
      expect(preview.duplicates, hasLength(1));
      expect(preview.duplicates.single.map((e) => e.subcategory), ['午餐', '午餐']);
    });

    test('預覽不會改動資料庫', () async {
      final before = await counts();
      await previewOf(cwSample());
      expect(await counts(), before);
    });
  });

  group('匯入', () {
    test('寫入所有紀錄、帳戶、分類；紀錄都標記來自這次匯入', () async {
      final result = await importSample();
      expect(result.entryCount, 9);
      expect(await counts(), {'t': 9, 'a': 5, 'c': 16, 's': 74, 'b': 1});

      final details = await db.transactionsDao.allDetails();
      expect(
        details.every((d) => d.entry.importBatchId == result.batchId),
        isTrue,
      );
      expect(details.every((d) => d.entry.importKey != null), isTrue);
      final tea = details.firstWhere((d) => d.subcategory?.name == '下午茶');
      expect(tea.categoryLabel, '飲食・下午茶');
      expect(tea.account.name, '現金');
      final pet = details.firstWhere((d) => d.category?.name == '寵物');
      expect(pet.category!.icon, ImportService.newCategoryIcon);
      final transfer = details.firstWhere((d) => d.toAccount?.name == '甲銀信用卡');
      expect(transfer.account.name, '數位帳戶');
      // 從舊到新寫入：第一筆是最早的那天。
      expect(details.first.entry.occurredOn, '2026-10-29');
    });

    test('新帳戶的群組可以改；新帳戶排在既有帳戶後面', () async {
      final other = (await db.accountGroupsDao.all()).firstWhere(
        (g) => g.name == '其他',
      );
      await importSample(
        choices: ImportChoices(accountGroups: {'日幣帳戶': other.id}),
      );
      final accounts = await db.select(db.accounts).get();
      final yen = accounts.firstWhere((a) => a.name == '日幣帳戶');
      expect(yen.groupId, other.id);
      expect(yen.type, AccountType.other);
      expect(yen.sortOrder, greaterThan(1));
    });

    test('填了目前餘額：反推期初餘額，匯入後的餘額等於填的數字', () async {
      final result = await importSample(
        choices: const ImportChoices(
          balances: {'數位帳戶': 12000, '甲銀信用卡': -5000, '現金': 800},
        ),
      );
      final b = await balances();
      expect(b['數位帳戶'], 12000);
      expect(b['甲銀信用卡'], -5000);
      expect(b['現金'], 800);
      expect(b['日幣帳戶'], -101); // 沒填：期初餘額 0
      final accounts = await db.select(db.accounts).get();
      expect(
        accounts.firstWhere((a) => a.name == '數位帳戶').initialBalance,
        12000 - 45985,
      );
      expect(result.balances, contains(('數位帳戶', 12000, 'TWD')));
    });

    test('完全相同的紀錄可以只匯入一部分', () async {
      final preview = await previewOf(cwSample());
      final key = preview.duplicates.single.first.contentKey;
      final result = await service.run(
        preview,
        choices: ImportChoices(duplicateKeep: {key: 1}),
        fileName: 'a.csv',
        now: now,
      );
      expect(result.entryCount, 8);
      final details = await db.transactionsDao.allDetails();
      expect(details.where((d) => d.subcategory?.name == '午餐'), hasLength(1));
    });

    test('每個月的收支合計（不含轉帳）', () async {
      final result = await importSample();
      expect(
        [for (final m in result.months) (m.month, m.expense, m.income)],
        [('2026-10', 90 + 800 + 101, 0), ('2026-11', 120 * 2 + 15, 50000)],
      );
    });

    test('同一個檔案再匯入一次：沒有新的紀錄', () async {
      await importSample();
      final again = await previewOf(cwSample());
      expect(again.entries, isEmpty);
      expect(again.alreadyImported, 9);
    });

    test('期間重疊、比較新的檔案：只匯入新增的部分', () async {
      await importSample();
      final newer = await previewOf(
        cwSample(
          extraTop: [cwRow('2026/11/28', '支出', '飲食', '晚餐', '現金', '200.0')],
        ),
      );
      expect(newer.alreadyImported, 9);
      expect(newer.entries.single.subcategory, '晚餐');
      // 帳戶、分類都已經有了。
      expect(newer.accounts.single.existing, isNotNull);
      expect(newer.newCategories, isEmpty);
      expect(newer.newSubcategories, isEmpty);
    });

    test('寫入途中出錯：全部不算，資料庫不變', () async {
      final preview = await previewOf(cwSample());
      final before = await counts();
      // 讓第一筆寫入就違反資料庫的限制：先手動放一筆同樣指紋的紀錄。
      await db.customStatement(
        "INSERT INTO import_batches (source, file_name, imported_at, entry_count) "
        "VALUES ('cwmoney', 'x', 0, 1)",
      );
      await db.customStatement(
        "INSERT INTO transactions (type, amount, account_id, category_id, occurred_on, import_batch_id, import_key) "
        "VALUES ('expense', 1, 1, 1, '2026-01-01', 1, ?)",
        [preview.entries.last.key],
      );
      await expectLater(
        service.run(preview, fileName: 'a.csv', now: now),
        throwsA(anything),
      );
      final after = await counts();
      expect(after['a'], before['a']);
      expect(after['c'], before['c']);
      expect(after['s'], before['s']);
      expect(after['t'], 1);
      expect(after['b'], 1);
    });
  });

  group('撤銷', () {
    test('回到匯入前的樣子：紀錄、新建的帳戶與分類、改過的期初餘額', () async {
      final before = await counts();
      final result = await importSample(
        choices: const ImportChoices(balances: {'現金': 800}),
      );
      final deleted = await service.undo(result.batchId);
      expect(deleted, 9);
      expect(await counts(), before);
      final cash = (await db.select(db.accounts).get()).firstWhere(
        (a) => a.name == '現金',
      );
      expect(cash.initialBalance, 0);
    });

    test('手動記的紀錄不受影響；有被手動紀錄用到的新帳戶、新分類保留', () async {
      final result = await importSample();
      final accounts = await db.select(db.accounts).get();
      final card = accounts.firstWhere((a) => a.name == '甲銀信用卡');
      final categories = await db.select(db.categories).get();
      final pet = categories.firstWhere((c) => c.name == '寵物');
      await db.transactionsDao.addExpense(
        amount: 300,
        accountId: card.id,
        categoryId: pet.id,
        date: DateTime(2026, 12, 1),
        note: '手動',
      );

      await service.undo(result.batchId);
      final details = await db.transactionsDao.allDetails();
      expect(details.single.entry.note, '手動');
      final names = {
        for (final a in await db.select(db.accounts).get()) a.name,
      };
      expect(names, {'現金', '銀行', '甲銀信用卡'});
      final cats = {
        for (final c in await db.select(db.categories).get()) c.name,
      };
      expect(cats, contains('寵物'));
      // 「飼料」子分類沒有紀錄用到，移除；「下午茶」也移除。
      final subs = {
        for (final s in await db.select(db.subcategories).get()) s.name,
      };
      expect(subs, isNot(contains('飼料')));
      expect(subs, isNot(contains('下午茶')));
    });

    test('撤銷後可以重新匯入', () async {
      final first = await importSample();
      await service.undo(first.batchId);
      final again = await previewOf(cwSample());
      expect(again.entries, hasLength(9));
      expect((await importSample()).entryCount, 9);
    });

    test('匯入紀錄的清單，新的在前；撤銷後從清單消失', () async {
      final first = await importSample();
      final second = await service.run(
        await previewOf(
          cwSample(
            extraTop: [cwRow('2026/11/28', '支出', '飲食', '晚餐', '現金', '200.0')],
          ),
        ),
        fileName: '新的.csv',
        now: now.add(const Duration(days: 1)),
      );
      var batches = await service.watchBatches().first;
      expect(batches.map((b) => b.fileName), ['新的.csv', 'cwmoney.csv']);
      expect(batches.first.entryCount, 1);
      expect(batches.first.source, ImportSource.cwmoney);

      await service.undo(second.batchId);
      batches = await service.watchBatches().first;
      expect(batches.single.id, first.batchId);
      await expectLater(service.undo(second.batchId), throwsStateError);
    });
  });

  test('備份包含匯入紀錄：還原到另一支手機後，仍然可以撤銷那次匯入', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('xjz-import-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final result = await importSample();
    final file = await BackupService(db, workDir: dir).createBackup(now);

    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    await BackupService(
      other,
      workDir: Directory('${dir.path}/other'),
    ).restore(file.path);
    final otherService = ImportService(other);
    final batches = await otherService.watchBatches().first;
    expect(batches.single.id, result.batchId);
    expect(await otherService.undo(result.batchId), 9);
    expect(await other.transactionsDao.allDetails(), isEmpty);
  });

  test('猜帳戶種類', () {
    expect(guessAccountType('現金'), AccountType.cash);
    expect(guessAccountType('數位帳戶'), AccountType.bank);
    expect(guessAccountType('乙銀活存'), AccountType.bank);
    expect(guessAccountType('甲銀cube卡'), AccountType.credit);
    expect(guessAccountType('悠遊卡'), AccountType.other);
    expect(guessAccountType('line pay'), AccountType.other);
    expect(guessAccountType('家人代管'), AccountType.other);
  });

  group('外幣帳戶與帳戶設定', () {
    Future<Account> account(String name) async =>
        (await db.select(db.accounts).get()).firstWhere((a) => a.name == name);

    const yenChoices = ImportChoices(
      currencies: {'日幣帳戶': 'JPY'},
      rates: {'日幣帳戶': 0.2},
      includeInTotal: {'日幣帳戶': false},
      balances: {'日幣帳戶': 1000000}, // ¥10,000
    );

    test('外幣帳戶用原始的外幣金額；餘額用帳戶的幣別', () async {
      final result = await importSample(choices: yenChoices);
      final yen = await account('日幣帳戶');
      expect(yen.currency, 'JPY');
      expect(yen.exchangeRate, 0.2);
      expect(yen.includeInTotal, isFalse);
      final amounts = await db
          .customSelect(
            'SELECT amount FROM transactions WHERE account_id = ?',
            variables: [Variable.withInt(yen.id)],
          )
          .get();
      expect([for (final r in amounts) r.read<int>('amount')], [50000]);
      expect((await balances())['日幣帳戶'], 1000000);
      expect(yen.initialBalance, 1050000);
      expect(result.balances, contains(('日幣帳戶', 1000000, 'JPY')));
    });

    test('不同幣別的轉帳：轉入帳戶用轉入那一列的金額', () async {
      final csv = cwSample(
        extraTop: [
          cwRow('2026/11/25', '支出', '', '', '數位帳戶', '2000.0', transfer: true),
          cwRow(
            '2026/11/25',
            '收入',
            '',
            '',
            '日幣帳戶',
            '9500.5',
            subtotal: '2000.0',
            rate: '0.2105',
            transfer: true,
          ),
          cwRow(
            '2026/11/25',
            '支出',
            '金融&保險',
            '手續費',
            '數位帳戶',
            '0.0',
            transfer: true,
          ),
        ],
      );
      await service.run(
        await previewOf(csv),
        choices: const ImportChoices(
          currencies: {'日幣帳戶': 'JPY'},
          rates: {'日幣帳戶': 0.21},
        ),
        fileName: 'a.csv',
        now: now,
      );
      final row =
          (await db
                  .customSelect(
                    "SELECT amount, to_amount FROM transactions "
                    "WHERE occurred_on = '2026-11-25'",
                  )
                  .getSingle())
              .data;
      expect(row, {'amount': 2000, 'to_amount': 950050});
      // 日幣帳戶：+¥9,500.50 − ¥500
      expect((await balances())['日幣帳戶'], 950050 - 50000);
    });

    test('新帳戶依名稱猜群組；有自己建的「儲值卡」「電子支付」群組時優先', () async {
      await db.accountGroupsDao.createGroup(name: '儲值卡', icon: 'stored');
      await db.accountGroupsDao.createGroup(name: '電子支付', icon: 'epay');
      final groups = await db.accountGroupsDao.all();
      String? guess(String name) => guessAccountGroup(name, groups)?.name;
      expect(guess('悠遊卡'), '儲值卡');
      expect(guess('一卡通'), '儲值卡');
      expect(guess('LINE Pay'), '電子支付');
      expect(guess('街口支付'), '電子支付');
      expect(guess('數位帳戶'), '銀行');
      expect(guess('甲銀信用卡'), '信用卡');
      expect(guess('家人代管'), '其他');
    });

    test('撤銷時保留帳戶：帳戶和改過的設定都留著，只刪紀錄', () async {
      final first = await importSample();
      final yen = await account('日幣帳戶');
      expect(yen.currency, 'TWD');
      final categoriesBefore = (await counts())['c'];

      final deleted = await service.undo(first.batchId, keepAccounts: true);
      expect(deleted, 9);
      final c = await counts();
      expect(c['t'], 0);
      expect(c['a'], 5); // 現金、銀行 + 新建的 3 個
      // 分類照常清掉（沒有被用到的新分類）。
      expect(c['c'], lessThan(categoriesBefore! as int));

      // 改成外幣、設定期初餘額，再重新匯入：同名帳戶直接併入，用外幣金額。
      await db.accountsDao.updateAccount(
        yen.id,
        currency: 'JPY',
        exchangeRate: 0.2,
        initialBalance: 1000000,
      );
      final again = await previewOf(cwSample());
      final plan = again.accounts.firstWhere((a) => a.name == '日幣帳戶');
      expect(plan.existing?.currency, 'JPY');
      await service.run(again, fileName: 'b.csv', now: now);
      expect((await counts())['a'], 5);
      expect((await balances())['日幣帳戶'], 1000000 - 50000);
    });
  });
}
