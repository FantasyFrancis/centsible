import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/database.dart';
import '../../data/import/import_parser.dart';
import '../../data/import/import_service.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'backup_page.dart';
import 'backup_providers.dart';
import 'import_preview_page.dart';
import 'screenshot_import_page.dart';

final importServiceProvider = Provider<ImportService>(
  (ref) => ImportService(ref.watch(databaseProvider)),
);

final importBatchesProvider = StreamProvider<List<ImportBatch>>(
  (ref) => ref.watch(importServiceProvider).watchBatches(),
);

/// 匯入格式的中文名稱。
String importSourceLabel(ImportSource source) => switch (source) {
  ImportSource.cwmoney => '記帳 App 匯出檔',
  ImportSource.xiaojizhang => '上帳了 CSV',
  ImportSource.screenshot => '截圖匯入',
};

/// 「更多 → 匯入紀錄」：選檔案、之前的匯入（可以撤銷）。
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key});

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final last = ref.watch(lastBackupProvider).value;
    final batches = ref.watch(importBatchesProvider).value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('匯入紀錄')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                '可以匯入的檔案：\n'
                '・其他記帳 App 匯出的 CSV\n'
                '・「上帳了」格式的 CSV（和「匯出 CSV」的格式相同）\n\n'
                '匯入前會先讓你看預覽，確認後才寫入。同一筆資料不會匯入兩次。',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('建議先備份'),
              subtitle: Text('上次備份：${describeLastBackup(last, today)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const BackupPage())),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                key: const Key('import-pick'),
                onPressed: _busy ? null : _pick,
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.file_open_outlined),
                label: const Text('選擇 CSV 檔案'),
              ),
            ),
            ListTile(
              key: const Key('import-screenshot'),
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('從截圖匯入'),
              subtitle: const Text('銀行、信用卡的截圖，透過 AI 轉成紀錄'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ScreenshotImportPage()),
              ),
            ),
            if (batches.isNotEmpty) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    '之前的匯入',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ),
              for (final batch in batches) _BatchTile(batch: batch),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _pick() async {
    final path = await ref.read(backupPlatformProvider).pickFile();
    if (path == null || !mounted) return;

    // 讀檔、解析、預覽時按鈕顯示轉圈；結束後才顯示訊息或換頁，
    // 不然對話框或預覽頁開著時，後面的按鈕還一直在轉。
    setState(() => _busy = true);
    final ImportPreview preview;
    try {
      preview = await _load(path);
    } on ImportFormatException catch (e) {
      _done();
      return _showMessage('無法匯入', e.message);
    } on FileSystemException catch (e) {
      _done();
      return _showMessage('無法讀取檔案', e.message);
    }
    _done();
    if (!mounted) return;

    if (preview.entries.isEmpty) {
      final problems = preview.parsed.problems.length;
      return _showMessage(
        '沒有新的紀錄',
        preview.alreadyImported > 0
            ? '這個檔案的 ${formatMoney(preview.alreadyImported)} 筆紀錄之前都匯入過了。'
            : '這個檔案裡沒有可以匯入的紀錄'
                  '${problems == 0 ? '' : '（$problems 列無法辨識）'}。',
      );
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ImportPreviewPage(
          preview: preview,
          fileName: File(path).uri.pathSegments.last,
        ),
      ),
    );
  }

  Future<ImportPreview> _load(String path) async {
    final String text;
    try {
      text = utf8.decode(await File(path).readAsBytes());
    } on FormatException {
      throw const ImportFormatException('這個檔案不是 UTF-8 編碼的文字檔，可能不是 CSV');
    }
    return ref.read(importServiceProvider).preview(parseImportFile(text));
  }

  void _done() {
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _showMessage(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}

class _BatchTile extends ConsumerWidget {
  const _BatchTile({required this.batch});

  final ImportBatch batch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final time = DateFormat('yyyy-MM-dd HH:mm').format(batch.importedAt);
    return ListTile(
      title: Text(batch.fileName, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '$time・${importSourceLabel(batch.source)}・'
        '${formatMoney(batch.entryCount)} 筆',
      ),
      trailing: TextButton(
        onPressed: () => _undo(context, ref),
        child: const Text('撤銷'),
      ),
    );
  }

  Future<void> _undo(BuildContext context, WidgetRef ref) async {
    final service = ref.read(importServiceProvider);
    final remaining = await service.remainingCount(batch.id);
    if (!context.mounted) return;
    // 回傳 null：取消；false：撤銷並刪除新建的帳戶；true：撤銷但保留帳戶。
    final keepAccounts = await showDialog<bool>(
      context: context,
      builder: (context) => _UndoDialog(remaining: remaining),
    );
    if (keepAccounts == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await service.undo(batch.id, keepAccounts: keepAccounts);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('已撤銷，刪除 ${formatMoney(deleted)} 筆紀錄')),
      );
  }
}

class _UndoDialog extends StatefulWidget {
  const _UndoDialog({required this.remaining});

  final int remaining;

  @override
  State<_UndoDialog> createState() => _UndoDialogState();
}

class _UndoDialogState extends State<_UndoDialog> {
  bool _keepAccounts = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('撤銷這次匯入？'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _keepAccounts
                ? '會刪除這次匯入的 ${formatMoney(widget.remaining)} 筆紀錄'
                      '（包括匯入後修改過的）。帳戶全部保留，'
                      '包括你改過的期初餘額、群組、幣別。你手動記的紀錄不受影響。'
                : '會刪除這次匯入的 ${formatMoney(widget.remaining)} 筆紀錄'
                      '（包括匯入後修改過的），以及這次新建、沒有其他紀錄用到的帳戶和分類。'
                      '你手動記的紀錄不受影響。',
          ),
          CheckboxListTile(
            key: const Key('undo-keep-accounts'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _keepAccounts,
            onChanged: (v) => setState(() => _keepAccounts = v ?? false),
            title: const Text('保留這次建立的帳戶'),
            subtitle: const Text('要修改帳戶設定（例如外幣帳戶）再重新匯入時勾選'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_keepAccounts),
          child: const Text('撤銷'),
        ),
      ],
    );
  }
}
