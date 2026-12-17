import 'dart:io';

import 'package:centsible/data/backup/backup_file.dart';
import 'package:centsible/data/backup/backup_service.dart';
import 'package:centsible/data/daos/recurring_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/data/recurring/schedule.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  // 每個測試都同時開兩個記憶體資料庫（備份來源、還原目標），是刻意的。
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory tmp;
  late AppDatabase source; // 要備份的資料
  late AppDatabase target; // 手機上目前的資料，會被還原覆蓋

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('xjz-backup-');
    source = AppDatabase(NativeDatabase.memory());
    target = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await source.close();
    await target.close();
    await tmp.delete(recursive: true);
  });

  Future<int> categoryId(AppDatabase db, String name) async {
    final list = await db.categoriesDao.watchByType(CategoryType.expense).first;
    return list.firstWhere((c) => c.name == name).id;
  }

  /// 備份來源：多一個帳戶、一個自訂分類、收支轉帳各種紀錄和預算。
  Future<void> seedSource() async {
    final card = await source.accountsDao.createAccount(
      name: '信用卡',
      type: AccountType.credit,
      initialBalance: -500,
    );
    final pet = await source.categoriesDao.createCategory(
      name: '寵物',
      type: CategoryType.expense,
      icon: 'pets',
      color: 0xFF8E24AA,
    );
    final dao = source.transactionsDao;
    await dao.addExpense(
      amount: 120,
      accountId: 1,
      categoryId: await categoryId(source, '飲食'),
      date: DateTime(2025, 9, 21),
      note: '早餐, 加蛋',
    );
    await dao.addExpense(
      amount: 900,
      accountId: card,
      categoryId: pet,
      date: DateTime(2026, 11, 28),
    );
    await dao.addTransfer(
      amount: 3000,
      fromAccountId: 2,
      toAccountId: 1,
      date: DateTime(2026, 10, 1),
    );
    await source.budgetsDao.setBudget(amount: 20000);
    await source.budgetsDao.setBudget(categoryId: pet, amount: 1000);
    // 固定收支，以及一筆由它自動記入的紀錄。
    await source.recurringDao.createRule(
      RecurringEntry(
        name: '寵物保險',
        type: TransactionType.expense,
        amount: 300,
        accountId: card,
        categoryId: pet,
      ),
      Schedule(unit: RepeatUnit.month, day: 1, start: DateTime(2026, 11, 1)),
      today: DateTime(2026, 11, 1),
    );
    await source.recurringDao.runDue(DateTime(2026, 11, 1));
    // 帳戶別名：一個對應到信用卡、一個「不是我的帳戶」（階段 16）。
    await source.accountAliasesDao.remember('822-****1234', card);
    await source.accountAliasesDao.remember('房東', null);
    // 常用範本（階段 19）。
    await source.templatesDao.createTemplate(
      name: '飼料',
      type: TransactionType.expense,
      amount: 450,
      accountId: card,
      categoryId: pet,
    );
  }

  /// 手機上原本的資料：一筆不同的紀錄。
  Future<void> seedTarget() async {
    await target.transactionsDao.addExpense(
      amount: 77,
      accountId: 1,
      categoryId: await categoryId(target, '娛樂'),
      date: DateTime(2026, 12, 1),
      note: '原本的資料',
    );
    await target.accountAliasesDao.remember('手機上原本的別名', null);
  }

  /// 每個資料表的所有內容，用來比較兩個資料庫是否完全一樣。
  Future<Map<String, List<Map<String, Object?>>>> dump(AppDatabase db) async {
    return {
      for (final table in [...backupTables, 'sqlite_sequence'])
        table: [
          for (final row
              in await db
                  .customSelect(
                    'SELECT * FROM $table ORDER BY ${table == 'sqlite_sequence' ? 'name' : 'id'}',
                  )
                  .get())
            row.data,
        ],
    };
  }

  BackupService serviceFor(AppDatabase db) =>
      BackupService(db, workDir: Directory('${tmp.path}/work'));

  Future<File> backupOfSource() async {
    await seedSource();
    return serviceFor(source).createBackup(DateTime(2026, 12, 2, 9, 5));
  }

  group('備份', () {
    test('檔名含日期時間，摘要正確', () async {
      final file = await backupOfSource();
      expect(file.path, endsWith('上帳了備份-2026-12-02-0905.db'));

      final summary = inspectBackup(file.path);
      expect(summary.schemaVersion, AppDatabase.currentSchemaVersion);
      expect(summary.transactionCount, 4); // 含一筆固定收支自動記入的
      expect(summary.accountCount, 3);
      expect(summary.categoryCount, 16);
      expect(summary.firstDate, '2025-09-21');
      expect(summary.lastDate, '2026-11-28');
    });

    test('改名前（小記帳）的備份檔照樣可以還原：看內容，不看檔名', () async {
      final file = await backupOfSource();
      final old = await file.rename(
        '${file.parent.path}/小記帳備份-2026-11-30-2000.db',
      );
      expect(inspectBackup(old.path).transactionCount, 4);
    });

    test('沒有紀錄的備份：日期範圍是空的', () async {
      final file = await serviceFor(source).createBackup(DateTime(2026));
      final summary = inspectBackup(file.path);
      expect(summary.transactionCount, 0);
      expect(summary.firstDate, isNull);
    });

    test('每次產生備份前清掉上一份，暫存資料夾不會越積越多', () async {
      final first = await serviceFor(source).createBackup(DateTime(2026, 1, 1));
      final second = await serviceFor(source)
          .createBackup(DateTime(2026, 1, 2));
      expect(await first.exists(), isFalse);
      expect(await second.exists(), isTrue);
    });
  });

  group('還原', () {
    test('還原後每個資料表都和備份完全一樣，包括自動編號', () async {
      final file = await backupOfSource();
      await seedTarget();

      await serviceFor(target).restore(file.path);

      expect(await dump(target), await dump(source));
      // 自動編號接著備份裡的往下編，不會和備份裡的紀錄撞號。
      final next = await target.transactionsDao.addExpense(
        amount: 1,
        accountId: 1,
        categoryId: await categoryId(target, '飲食'),
        date: DateTime(2026, 12, 2),
      );
      expect(next, 5);
    });

    test('還原後，畫面正在監看的查詢會收到新資料', () async {
      final file = await backupOfSource();
      await seedTarget();
      final names = target.accountsDao.watchBalances().map(
        (list) => [for (final a in list) a.account.name],
      );
      final updates = <List<String>>[];
      final sub = names.listen(updates.add);
      await pumpEventQueue();
      expect(updates.last, ['現金', '銀行']);

      await serviceFor(target).restore(file.path);
      await pumpEventQueue();
      expect(updates.last, ['現金', '銀行', '信用卡']);
      await sub.cancel();
    });

    test('帳戶別名跟著還原；手機上原本的別名被取代（1.4.1 以前會弄丟）', () async {
      final file = await backupOfSource();
      await seedTarget();

      await serviceFor(target).restore(file.path);

      final aliases = await target.accountAliasesDao.all();
      expect(
        {for (final a in aliases) a.alias: a.accountId},
        {'822-****1234': 3, '房東': null},
      );
    });

    test('資料庫裡每一張資料表都在備份清單裡（之後加新的表不會漏掉）', () async {
      final rows = await source
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      final tables = {for (final r in rows) r.read<String>('name')};
      expect(tables, isNotEmpty);
      expect(backupTables.toSet(), tables);
    });

    test('備份檔本身不會被改動', () async {
      final file = await backupOfSource();
      final before = await file.readAsBytes();
      await serviceFor(target).restore(file.path);
      expect(await file.readAsBytes(), before);
    });

    test('欄位順序不同的備份也能正確還原', () async {
      final file = await backupOfSource();
      // 模擬「升級過的資料庫」：budgets 表的欄位順序和新建的不一樣。
      final raw = sqlite.sqlite3.open(file.path);
      raw.execute('''
        CREATE TABLE budgets_new (amount INTEGER NOT NULL CHECK (amount > 0),
          category_id INTEGER NULL REFERENCES categories (id),
          id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT);
        INSERT INTO budgets_new (amount, category_id, id)
          SELECT amount, category_id, id FROM budgets;
        DROP TABLE budgets;
        ALTER TABLE budgets_new RENAME TO budgets;
      ''');
      raw.close();

      await serviceFor(target).restore(file.path);
      final budgets = await target.budgetsDao.watchAll().first;
      expect(
        {for (final b in budgets) b.categoryId: b.amount},
        {null: 20000, await categoryId(target, '寵物'): 1000},
      );
    });

    test('復原到還原前：回到原本的資料，而且只能復原一次', () async {
      final file = await backupOfSource();
      await seedTarget();
      final original = await dump(target);
      final service = serviceFor(target);
      expect(await service.undoSnapshotTime(), isNull);

      await service.restore(file.path);
      expect(await service.undoSnapshotTime(), isNotNull);

      await service.undoRestore();
      expect(await dump(target), original);
      expect(await service.undoSnapshotTime(), isNull);
      await expectLater(service.undoRestore(), throwsA(isA<BackupException>()));
    });
  });

  group('拒絕不合格的檔案，原本的資料不變', () {
    Future<void> expectRejected(String path, String message) async {
      await seedTarget();
      final before = await dump(target);
      final service = serviceFor(target);
      await expectLater(
        service.restore(path),
        throwsA(
          isA<BackupException>().having((e) => e.message, 'message', message),
        ),
      );
      expect(await dump(target), before);
      expect(await service.undoSnapshotTime(), isNull);
    }

    test('不是 SQLite 檔案', () async {
      final file = File('${tmp.path}/notes.db')
        ..writeAsStringSync('日期,金額\n2026/12/01,100\n');
      await expectRejected(file.path, '這不是「上帳了」的備份檔');
    });

    test('空檔案', () async {
      final file = File('${tmp.path}/empty.db')..writeAsBytesSync([]);
      await expectRejected(file.path, '這不是「上帳了」的備份檔');
    });

    test('別的 App 的 SQLite 資料庫', () async {
      final path = '${tmp.path}/other.db';
      sqlite.sqlite3.open(path)
        ..execute('CREATE TABLE notes (id INTEGER PRIMARY KEY, text TEXT)')
        ..execute('PRAGMA user_version = 1')
        ..close();
      await expectRejected(path, '這不是「上帳了」的備份檔');
    });

    test('比 App 新的版本', () async {
      final file = await backupOfSource();
      sqlite.sqlite3.open(file.path)
        ..execute('PRAGMA user_version = 99')
        ..close();
      await expectRejected(file.path, '這個備份來自較新版的「上帳了」，請先更新 App 再還原');
    });

    test('檔案損壞（例如下載到一半）', () async {
      final file = await backupOfSource();
      final bytes = await file.readAsBytes();
      // 保留檔頭，後面截掉一半並塞入亂碼。
      final broken = [
        ...bytes.sublist(0, 100),
        ...List.filled(bytes.length ~/ 2, 0x5A),
      ];
      await file.writeAsBytes(broken);
      await expectRejected(file.path, '備份檔已損壞，無法還原');
    });

    test('找不到檔案', () async {
      await expectRejected('${tmp.path}/missing.db', '找不到備份檔');
    });
  });

  test('開啟資料庫時寫入 App 的識別碼（0.6.0 的資料庫也會補上）', () async {
    final path = '${tmp.path}/phone.db';
    // 模擬 0.6.0 留下的資料庫：識別碼是 0。
    final old = AppDatabase(NativeDatabase(File(path)));
    await old.customSelect('SELECT 1').get();
    await old.customStatement('PRAGMA application_id = 0');
    await old.close();

    final reopened = AppDatabase(NativeDatabase(File(path)));
    await reopened.customSelect('SELECT 1').get();
    await reopened.close();

    final raw = sqlite.sqlite3.open(path);
    expect(
      raw.select('PRAGMA application_id').first.values.first,
      AppDatabase.applicationId,
    );
    raw.close();
  });
}
