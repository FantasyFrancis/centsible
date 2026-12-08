import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/backup/backup_service.dart';
import '../../providers.dart';

/// 和手機系統打交道的部分：分享、存檔、選檔案、App 的資料夾。
///
/// 獨立成一個介面，畫面測試時換成假的實作，就不必真的打開系統的分享選單。
abstract class BackupPlatform {
  /// App 私有的資料夾，放備份相關的檔案。
  Future<Directory> workDirectory();

  /// 用系統的分享選單送出檔案（雲端硬碟、LINE、Email……）。
  /// 使用者選了目標回傳 true；取消回傳 false。
  Future<bool> share(File file, {required String mimeType});

  /// 讓使用者選一個位置存檔。存好了回傳 true；取消回傳 false。
  Future<bool> saveAs(File file, {required String mimeType});

  /// 讓使用者選一個檔案，回傳 App 可以讀取的路徑；取消時回傳 null。
  Future<String?> pickFile();
}

class DeviceBackupPlatform implements BackupPlatform {
  const DeviceBackupPlatform();

  @override
  Future<Directory> workDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/backup').create(recursive: true);
  }

  @override
  Future<bool> share(File file, {required String mimeType}) async {
    final result = await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path, mimeType: mimeType)]),
    );
    // unavailable：系統沒有告訴我們結果（部分平台如此），當作已送出。
    return result.status != ShareResultStatus.dismissed;
  }

  @override
  Future<bool> saveAs(File file, {required String mimeType}) async {
    final uri = await FilePicker.saveFile(
      fileName: file.uri.pathSegments.last,
      bytes: await file.readAsBytes(),
      mimeType: mimeType,
    );
    return uri != null;
  }

  @override
  Future<String?> pickFile() async {
    // Android 上，選到的檔案會先複製到 App 的暫存資料夾，path 就是那份複本。
    final picked = await FilePicker.pickFile();
    return picked?.path;
  }
}

final backupPlatformProvider = Provider<BackupPlatform>(
  (ref) => const DeviceBackupPlatform(),
);

final backupServiceProvider = FutureProvider<BackupService>((ref) async {
  final dir = await ref.watch(backupPlatformProvider).workDirectory();
  return BackupService(ref.watch(databaseProvider), workDir: dir);
});

/// 記住「上次備份的時間」。不放在資料庫裡：還原備份會把資料庫整個換掉，
/// 這個時間也會跟著被換成舊的。
abstract class LastBackupStore {
  Future<DateTime?> read();
  Future<void> write(DateTime time);
}

class PrefsLastBackupStore implements LastBackupStore {
  static const _key = 'last_backup_at';
  final _prefs = SharedPreferencesAsync();

  @override
  Future<DateTime?> read() async {
    final ms = await _prefs.getInt(_key);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  Future<void> write(DateTime time) =>
      _prefs.setInt(_key, time.millisecondsSinceEpoch);
}

final lastBackupStoreProvider = Provider<LastBackupStore>(
  (ref) => PrefsLastBackupStore(),
);

/// 上次備份的時間；從來沒備份過是 null。
class LastBackup extends AsyncNotifier<DateTime?> {
  @override
  Future<DateTime?> build() => ref.watch(lastBackupStoreProvider).read();

  Future<void> record(DateTime time) async {
    await ref.read(lastBackupStoreProvider).write(time);
    state = AsyncData(time);
  }
}

final lastBackupProvider = AsyncNotifierProvider<LastBackup, DateTime?>(
  LastBackup.new,
);

/// 「還原前的資料」保留的時間；沒有可以復原的資料時是 null。
/// 還原或復原之後要 invalidate，重新檢查。
final undoSnapshotProvider = FutureProvider<DateTime?>((ref) async {
  final service = await ref.watch(backupServiceProvider.future);
  return service.undoSnapshotTime();
});

/// 超過幾天沒備份就提醒。
const backupReminderDays = 7;

/// 「上次備份：3 天前」裡的文字，以日曆上的日期計算。
String describeLastBackup(DateTime? last, DateTime today) {
  if (last == null) return '還沒有備份過';
  final days = daysSince(last, today);
  return switch (days) {
    <= 0 => '今天',
    1 => '昨天',
    _ => '$days 天前',
  };
}

/// 從 [last] 那天到 [today] 隔了幾天（只看日期，不看幾點）。
int daysSince(DateTime last, DateTime today) {
  final a = DateTime.utc(last.year, last.month, last.day);
  final b = DateTime.utc(today.year, today.month, today.day);
  return b.difference(a).inDays;
}

/// 要不要提醒備份：從來沒備份過，或已經超過 [backupReminderDays] 天。
bool backupIsStale(DateTime? last, DateTime today) =>
    last == null || daysSince(last, today) >= backupReminderDays;

/// 「現在幾點」。備份檔名、上次備份時間都用它；測試時換成固定的時間。
final nowProvider = Provider<DateTime Function()>((ref) => DateTime.now);
