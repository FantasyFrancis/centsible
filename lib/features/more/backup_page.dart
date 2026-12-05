import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/backup/backup_file.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'backup_providers.dart';

/// 備份與還原。
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  /// 正在處理中（產生備份、還原……）時，所有按鈕停用，避免重複操作。
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final last = ref.watch(lastBackupProvider).value;
    final undoTime = ref.watch(undoSnapshotProvider).value;
    final stale = backupIsStale(last, today);

    return Scaffold(
      appBar: AppBar(
        title: const Text('備份與還原'),
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              key: const Key('last-backup-card'),
              color: stale
                  ? theme.colorScheme.errorContainer
                  : theme.colorScheme.secondaryContainer,
              child: ListTile(
                leading: Icon(stale ? Icons.warning_amber : Icons.verified),
                title: Text('上次備份：${describeLastBackup(last, today)}'),
                subtitle: stale
                    ? const Text('「上帳了」的資料只存在這支手機裡。建議定期備份到雲端硬碟。')
                    : null,
              ),
            ),
            const SizedBox(height: 24),
            _SectionTitle('備份'),
            const Text('把所有資料存成一個檔案。建議存到雲端硬碟，手機遺失、壞掉或換手機時才救得回來。'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : () => _backup(share: true),
                  icon: const Icon(Icons.share),
                  label: const Text('分享備份檔'),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _backup(share: false),
                  icon: const Icon(Icons.save_alt),
                  label: const Text('存到手機'),
                ),
              ],
            ),
            const SizedBox(height: 32),
            _SectionTitle('還原'),
            const Text('從備份檔還原。目前手機上的資料會被備份檔的內容取代。'),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _pickAndRestore,
                icon: const Icon(Icons.restore),
                label: const Text('選擇備份檔'),
              ),
            ),
            if (undoTime != null) ...[
              const SizedBox(height: 16),
              Card(
                key: const Key('undo-card'),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('還原錯了嗎？', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        '上次還原前的資料保留在 '
                        '${DateFormat('M月d日 HH:mm').format(undoTime)}，可以回到那時候。',
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _busy ? null : _confirmUndo,
                        icon: const Icon(Icons.undo),
                        label: const Text('復原到還原前'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _backup({required bool share}) async {
    await _run(() async {
      final service = await ref.read(backupServiceProvider.future);
      final now = ref.read(nowProvider)();
      final file = await service.createBackup(now);
      final platform = ref.read(backupPlatformProvider);
      const mime = 'application/octet-stream';
      final done = share
          ? await platform.share(file, mimeType: mime)
          : await platform.saveAs(file, mimeType: mime);
      if (!done) return null;
      await ref.read(lastBackupProvider.notifier).record(now);
      return share ? '已送出備份檔' : '備份檔已儲存';
    });
  }

  Future<void> _pickAndRestore() async {
    String? path;
    BackupSummary? summary;
    final ok = await _run(() async {
      path = await ref.read(backupPlatformProvider).pickFile();
      if (path == null) return null;
      final service = await ref.read(backupServiceProvider.future);
      summary = await service.inspect(path!);
      return null;
    });
    if (!ok || path == null || summary == null || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('還原這個備份？'),
        content: Text(
          '${describeSummary(summary!)}\n\n'
          '目前手機上的資料會被取代。還原前會自動保留一份，還原錯了可以復原。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('還原'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _run(() async {
      final service = await ref.read(backupServiceProvider.future);
      await service.restore(path!);
      ref.invalidate(undoSnapshotProvider);
      return '已還原備份';
    });
  }

  Future<void> _confirmUndo() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('復原到還原前？'),
        content: const Text('目前的資料會被換回上次還原之前的樣子。只能復原一次。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('復原'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      final service = await ref.read(backupServiceProvider.future);
      await service.undoRestore();
      ref.invalidate(undoSnapshotProvider);
      return '已復原到還原前的資料';
    });
  }

  /// 執行 [action]，期間顯示處理中。[action] 回傳的文字用提示訊息顯示；
  /// 出錯時顯示錯誤。成功（包括使用者中途取消）回傳 true，出錯回傳 false。
  Future<bool> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    try {
      final message = await action();
      if (message != null) _snack(message);
      return true;
    } on BackupException catch (e) {
      _snack('${e.message}。原本的資料沒有變動。');
      return false;
    } on FileSystemException catch (e) {
      _snack('檔案讀寫失敗：${e.message}');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 還原前給使用者確認的摘要，例如：
/// 「紀錄 1,234 筆（2025/01/01 – 2025/12/31）\n帳戶 12 個、分類 80 個」。
String describeSummary(BackupSummary s) {
  String date(String d) => d.replaceAll('-', '/');
  final range = s.firstDate == null
      ? ''
      : '（${date(s.firstDate!)} – ${date(s.lastDate!)}）';
  return '紀錄 ${formatMoney(s.transactionCount)} 筆$range\n'
      '帳戶 ${s.accountCount} 個、分類 ${s.categoryCount} 個';
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    // header：告訴螢幕閱讀器這是段落標題，使用者可以在標題之間跳著聽。
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleLarge),
    ),
  );
}
