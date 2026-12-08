import 'dart:io';

import '../database.dart';
import 'backup_file.dart';
import 'csv_export.dart';

/// 備份、還原、匯出 CSV 的完整流程。
///
/// 檔案都放在 [workDir]（App 私有的資料夾）底下：
/// - `exports/`：剛產生、準備分享或儲存的檔案，每次產生新檔前先清空
/// - `還原前的資料.db`：上一次還原前自動保留的資料，用來「復原到還原前」
class BackupService {
  BackupService(this.db, {required this.workDir});

  final AppDatabase db;
  final Directory workDir;

  File get _undoFile => File('${workDir.path}/還原前的資料.db');

  /// 產生一份備份檔，檔名例如 `上帳了備份-2026-12-02-1530.db`。
  Future<File> createBackup(DateTime now) async {
    final dir = await _freshExportDir();
    final file = File('${dir.path}/上帳了備份-${_stamp(now, withTime: true)}.db');
    await exportDatabase(db, file.path);
    return file;
  }

  /// 把所有紀錄匯出成 CSV，檔名例如 `上帳了紀錄-2026-12-02.csv`。
  Future<File> createCsv(DateTime now) async {
    final dir = await _freshExportDir();
    final file = File('${dir.path}/上帳了紀錄-${_stamp(now)}.csv');
    final rows = await db.transactionsDao.allDetails();
    await file.writeAsString(transactionsToCsv(rows));
    return file;
  }

  /// 檢查備份檔，回傳內容摘要；不合格時丟出 [BackupException]。
  Future<BackupSummary> inspect(String path) async => inspectBackup(path);

  /// 用備份檔取代目前所有的資料。
  ///
  /// 1. 再檢查一次備份檔（使用者可能在確認對話框開著時換了檔案）
  /// 2. 複製一份到 App 的資料夾，升級到目前的資料庫版本（不改動原本的備份檔）
  /// 3. 把目前的資料另存一份，作為「還原前的資料」
  /// 4. 取代資料；失敗時原本的資料不變，上一份「還原前的資料」也保留
  Future<void> restore(String path) async {
    inspectBackup(path);
    await workDir.create(recursive: true);
    final copy = File('${workDir.path}/還原中.db');
    final snapshot = File('${workDir.path}/還原前的資料-暫存.db');
    try {
      await File(path).copy(copy.path);
      await upgradeBackup(copy.path);
      await exportDatabase(db, snapshot.path);
      await replaceAllData(db, copy.path);
      await snapshot.rename(_undoFile.path);
    } finally {
      for (final file in [copy, snapshot]) {
        if (await file.exists()) await file.delete();
      }
    }
  }

  /// 有「還原前的資料」時，回傳它保留的時間；沒有時回傳 null。
  Future<DateTime?> undoSnapshotTime() async {
    final file = _undoFile;
    return await file.exists() ? file.lastModified() : null;
  }

  /// 回到上一次還原之前的資料。只能復原一次。
  Future<void> undoRestore() async {
    final file = _undoFile;
    if (!await file.exists()) {
      throw const BackupException('沒有可以復原的資料');
    }
    await replaceAllData(db, file.path);
    await file.delete();
  }

  Future<Directory> _freshExportDir() async {
    final dir = Directory('${workDir.path}/exports');
    if (await dir.exists()) await dir.delete(recursive: true);
    return dir.create(recursive: true);
  }

  static String _stamp(DateTime t, {bool withTime = false}) {
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${t.year}-${two(t.month)}-${two(t.day)}';
    return withTime ? '$date-${two(t.hour)}${two(t.minute)}' : date;
  }
}
