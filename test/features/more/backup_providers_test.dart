import 'package:centsible/features/more/backup_providers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 2);

  test('上次備份的文字以日曆日期計算', () {
    expect(describeLastBackup(null, today), '還沒有備份過');
    expect(describeLastBackup(DateTime(2026, 12, 2, 0, 1), today), '今天');
    // 昨晚 11 點到今天，不到 24 小時，但已經是「昨天」。
    expect(describeLastBackup(DateTime(2026, 12, 1, 23), today), '昨天');
    expect(describeLastBackup(DateTime(2026, 11, 29), today), '3 天前');
    // 跨年
    expect(
      describeLastBackup(DateTime(2025, 12, 31), DateTime(2026, 1, 2)),
      '2 天前',
    );
  });

  test('從來沒備份過，或超過 7 天，要提醒', () {
    expect(backupIsStale(null, today), isTrue);
    expect(backupIsStale(DateTime(2026, 11, 26), today), isFalse); // 6 天
    expect(backupIsStale(DateTime(2026, 11, 25), today), isTrue); // 7 天
  });
}
