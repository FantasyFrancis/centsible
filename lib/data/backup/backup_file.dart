import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../database.dart';

/// 備份或還原失敗。[message] 可以直接顯示給使用者看。
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

const _notBackup = '這不是「上帳了」的備份檔';
const _damaged = '備份檔已損壞，無法還原';

/// 備份檔的內容摘要，還原前給使用者確認。
class BackupSummary {
  const BackupSummary({
    required this.schemaVersion,
    required this.transactionCount,
    required this.accountCount,
    required this.categoryCount,
    this.firstDate,
    this.lastDate,
  });

  final int schemaVersion;
  final int transactionCount;
  final int accountCount;
  final int categoryCount;

  /// 最早、最晚一筆紀錄的日期（`YYYY-MM-DD`）；沒有紀錄時是 null。
  final String? firstDate;
  final String? lastDate;
}

/// 要備份的資料表，依「被參照的在前」排列：
/// 新增時照這個順序（先有帳戶、分類，紀錄才能指向它們），刪除時反過來。
const backupTables = [
  'account_groups',
  'accounts',
  // 帳戶別名（版本 6，階段 16）：1.4.1 以前漏了這張表，還原後截圖匯入記住的帳戶對應會不見。
  'account_aliases',
  'categories',
  'subcategories',
  'import_batches',
  'recurring_rules',
  'transactions',
  'budgets',
  'quick_templates',
];

/// 每個版本的備份都一定有的資料表。子分類表是版本 2 才加的，
/// 0.7.0（版本 1）的備份沒有它，要先升級才會有，所以檢查時不要求。
const _requiredTables = ['accounts', 'categories', 'transactions', 'budgets'];

/// 把整個資料庫複製到 [path]。
///
/// `VACUUM INTO` 由 SQLite 自己產生一份完整、一致的複本：
/// 就算 App 正在使用資料庫，也不會複製到寫到一半的資料。
/// 直接複製檔案則可能複製到不一致的內容。
Future<void> exportDatabase(AppDatabase db, String path) async {
  final file = File(path);
  // 目標檔案已經存在時，VACUUM INTO 會失敗。
  if (await file.exists()) await file.delete();
  await db.customStatement('VACUUM INTO ?', [path]);
}

/// 檢查 [path] 是不是可以還原的上帳了備份，並讀出內容摘要。
///
/// 不合格時丟出 [BackupException]。這個函式只用唯讀模式開啟檔案，
/// 不會改動備份檔，也不會碰到 App 目前的資料。
BackupSummary inspectBackup(
  String path, {
  int currentVersion = AppDatabase.currentSchemaVersion,
}) {
  final file = File(path);
  if (!file.existsSync()) throw const BackupException('找不到備份檔');

  // 1. SQLite 檔案的前 16 個位元組固定是 "SQLite format 3" 加上一個 0。
  final header = <int>[];
  final raf = file.openSync();
  try {
    header.addAll(raf.readSync(16));
  } finally {
    raf.closeSync();
  }
  if (String.fromCharCodes(header) != 'SQLite format 3\u0000') {
    throw const BackupException(_notBackup);
  }

  sqlite.Database? db;
  try {
    db = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
    Object? single(String sql) => db!.select(sql).first.values.first;

    // 2. 檔頭的識別碼：別的 App 的 SQLite 資料庫在這裡會被擋下。
    if (single('PRAGMA application_id') != AppDatabase.applicationId) {
      throw const BackupException(_notBackup);
    }

    // 3. 資料庫版本：比 App 新的備份，App 看不懂新的資料表結構。
    final version = single('PRAGMA user_version') as int;
    if (version > currentVersion) {
      throw const BackupException('這個備份來自較新版的「上帳了」，請先更新 App 再還原');
    }
    if (version < 1) throw const BackupException(_notBackup);

    // 4. 檔案內容有沒有損壞（例如下載到一半）。
    if (single('PRAGMA integrity_check') != 'ok') {
      throw const BackupException(_damaged);
    }

    final tables = {
      for (final row in db.select(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
        row['name'] as String,
    };
    if (!tables.containsAll(_requiredTables)) {
      throw const BackupException(_notBackup);
    }

    int count(String table) => single('SELECT COUNT(*) FROM $table') as int;
    final range = db
        .select(
          'SELECT MIN(occurred_on) AS first, MAX(occurred_on) AS last '
          'FROM transactions',
        )
        .first;
    return BackupSummary(
      schemaVersion: version,
      transactionCount: count('transactions'),
      accountCount: count('accounts'),
      categoryCount: count('categories'),
      firstDate: range['first'] as String?,
      lastDate: range['last'] as String?,
    );
  } on BackupException {
    rethrow;
  } on sqlite.SqliteException {
    // 檔頭正確但內容是亂的，開啟或查詢時 SQLite 會回報錯誤。
    throw const BackupException(_damaged);
  } finally {
    db?.close();
  }
}

/// 把 [path] 的備份升級到目前的資料庫版本。
///
/// 用上帳了的資料庫類別打開它，drift 就會照 onUpgrade 的步驟升級，
/// 和手機上的 App 更新後第一次開啟時一模一樣。只能用在檢查過的備份複本上。
Future<void> upgradeBackup(String path) async {
  // drift 在偵錯模式下，看到同時有兩個 AppDatabase 會發出警告（怕兩個共用同一個連線）。
  // 這裡開的是另一個檔案，是刻意的，所以暫時關掉警告。
  final warned = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = AppDatabase(NativeDatabase(File(path)));
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = warned;
  try {
    // drift 第一次執行查詢時才真正開啟資料庫、執行升級。
    await db.customSelect('SELECT 1').get();
  } finally {
    await db.close();
  }
}

/// 用 [path] 備份檔的內容，取代 [db] 裡所有的資料。
///
/// 全部在同一個交易裡完成：中途出錯時，原本的資料完全不變。
/// 備份檔必須是目前的資料庫版本（先呼叫 [upgradeBackup]）。
Future<void> replaceAllData(AppDatabase db, String path) async {
  // ATTACH：把另一個資料庫檔案掛上目前的連線，取名為 backup，
  // 之後就能用 backup.accounts 這樣的寫法讀它的資料表。
  // ATTACH 不能在交易裡執行，所以放在交易外面。
  await db.customStatement('ATTACH DATABASE ? AS backup', [path]);
  try {
    await db.transaction(() async {
      for (final table in backupTables.reversed) {
        await db.customStatement('DELETE FROM main.$table');
      }
      for (final table in backupTables) {
        // 明確列出欄位名稱，不用 SELECT *：
        // 升級過的資料庫，新欄位會加在最後面；新建的資料庫則照程式裡的順序。
        // 兩邊欄位一樣，順序卻可能不同，用 * 會把值放錯欄位。
        final columns = await _columnsOf(db, 'main', table);
        final names = columns.map((c) => '"$c"').join(', ');
        await db.customStatement(
          'INSERT INTO main.$table ($names) SELECT $names FROM backup.$table',
        );
      }
      // 自動編號的計數器也要一起還原，之後新增的資料才不會和備份裡的編號重複。
      final names = backupTables.map((t) => "'$t'").join(', ');
      await db.customStatement(
        'DELETE FROM main.sqlite_sequence WHERE name IN ($names)',
      );
      await db.customStatement(
        'INSERT INTO main.sqlite_sequence (name, seq) '
        'SELECT name, seq FROM backup.sqlite_sequence WHERE name IN ($names)',
      );

      final broken = await db
          .customSelect('PRAGMA main.foreign_key_check')
          .get();
      if (broken.isNotEmpty) throw const BackupException(_damaged);
    });
  } finally {
    await db.customStatement('DETACH DATABASE backup');
  }
  // customStatement 不知道改了哪些表，要手動通知 drift，
  // 畫面上監看中的查詢（列表、圖表、帳戶餘額）才會重新查詢。
  db.markTablesUpdated(db.allTables);
}

Future<List<String>> _columnsOf(
  AppDatabase db,
  String schema,
  String table,
) async {
  final rows = await db.customSelect('PRAGMA $schema.table_info($table)').get();
  return [for (final row in rows) row.read<String>('name')];
}
