import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../core/app_links.dart';
import '../../core/money.dart';
import '../../providers.dart';
import '../templates/templates_page.dart';
import '../budget/budget_page.dart';
import '../categories/categories_page.dart';
import '../common/adaptive.dart';
import '../recurring/recurring_page.dart';
import 'appearance_settings.dart';
import 'backup_page.dart';
import 'backup_providers.dart';
import 'import_page.dart';
import 'screenshot_import_page.dart';

/// 「更多」分頁：所有設定集中在這裡（階段 14 整理成四組）。
///
/// - 資料：備份與還原、匯入、截圖匯入、匯出 CSV
/// - 記帳設定：固定收支、預算、常用範本、分類管理
/// - 外觀：跟著系統／淺色／深色
/// - 關於：版本、授權
class MorePage extends ConsumerWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final last = ref.watch(lastBackupProvider).value;
    final stale = backupIsStale(last, today);

    return Scaffold(
      appBar: AppBar(title: const Text('更多')),
      body: ReadableWidth(
        child: ListView(
          children: [
            const _GroupTitle('資料'),
            ListTile(
              leading: const Icon(Icons.backup_outlined),
              title: const Text('備份與還原'),
              subtitle: Text(
                '上次備份：${describeLastBackup(last, today)}',
                style: stale ? TextStyle(color: theme.colorScheme.error) : null,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const BackupPage())),
            ),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: const Text('匯入紀錄'),
              subtitle: const Text('從其他記帳 App 或 CSV 檔匯入'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ImportPage())),
            ),
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('截圖匯入'),
              subtitle: const Text('銀行、信用卡的截圖，透過 AI 轉成紀錄'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ScreenshotImportPage()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.table_view_outlined),
              title: const Text('匯出 CSV'),
              subtitle: const Text('所有紀錄匯出成表格，可以用 Excel、Google 試算表打開'),
              onTap: () => _exportCsv(context, ref),
            ),
            const Divider(),
            const _GroupTitle('記帳設定'),
            ListTile(
              leading: const Icon(Icons.event_repeat_outlined),
              title: const Text('固定收支'),
              subtitle: Text(_recurringSummary(ref)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const RecurringPage())),
            ),
            ListTile(
              leading: const Icon(Icons.savings_outlined),
              title: const Text('預算'),
              subtitle: Text(_budgetSummary(ref)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const BudgetPage())),
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_outline),
              title: const Text('常用範本'),
              subtitle: Text(_templatesSummary(ref)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const TemplatesPage())),
            ),
            ListTile(
              leading: const Icon(Icons.category_outlined),
              title: const Text('分類管理'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const CategoriesPage())),
            ),
            const Divider(),
            const _GroupTitle('外觀'),
            ListTile(
              key: const Key('appearance-tile'),
              leading: const Icon(Icons.dark_mode_outlined),
              title: const Text('深色模式'),
              subtitle: Text(ref.watch(themeModeProvider).label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _chooseThemeMode(context, ref),
            ),
            const Divider(),
            const _GroupTitle('關於'),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('關於上帳了'),
              subtitle: const Text('版本 $appVersion'),
              onTap: () => showAboutDialog(
                context: context,
                applicationName: '上帳了',
                applicationVersion: appVersion,
                applicationIcon: Image.asset(
                  'assets/app_icon.png',
                  width: 48,
                  height: 48,
                ),
                applicationLegalese:
                    '記帳資料存在這支手機裡，「上帳了」不會把它傳到任何伺服器。'
                    'Android 的自動備份會存一份到你自己的 Google 雲端硬碟。\n'
                    '按「查看授權」可以看到 App 用到的開放原始碼套件。',
              ),
            ),
            // 還沒設定 GitHub 網址時不顯示（core/app_links.dart）。
            if (ref.watch(appLinksProvider) case final links?) ...[
              ListTile(
                key: const Key('privacy-policy'),
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text('隱私權政策'),
                trailing: const Icon(Icons.open_in_new),
                onTap: () => _openLink(context, ref, links.privacyPolicy),
              ),
              ListTile(
                key: const Key('feedback'),
                leading: const Icon(Icons.feedback_outlined),
                title: const Text('意見回饋'),
                subtitle: const Text('在 GitHub 回報問題或提出建議'),
                trailing: const Icon(Icons.open_in_new),
                onTap: () => _openLink(context, ref, links.feedback),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 用瀏覽器打開網址；打不開時顯示網址，讓使用者自己複製。
  Future<void> _openLink(
    BuildContext context,
    WidgetRef ref,
    String url,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await ref.read(urlOpenerProvider).open(url);
    if (!ok) {
      messenger.showSnackBar(SnackBar(content: Text('沒有可以打開網頁的 App：$url')));
    }
  }

  /// 選擇跟著系統、淺色或深色。選了立刻套用，並記住。
  Future<void> _chooseThemeMode(BuildContext context, WidgetRef ref) async {
    final current = ref.read(themeModeProvider);
    final chosen = await showDialog<ThemeMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('深色模式'),
        children: [
          for (final mode in ThemeMode.values)
            ListTile(
              key: ValueKey('theme-${mode.name}'),
              leading: Icon(
                mode == current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: mode == current
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
              title: Text(mode.label),
              subtitle: mode == ThemeMode.system
                  ? const Text('手機設定成深色時，「上帳了」也變深色')
                  : null,
              onTap: () => Navigator.of(context).pop(mode),
            ),
        ],
      ),
    );
    if (chosen != null) await ref.read(themeModeProvider.notifier).set(chosen);
  }

  static String _templatesSummary(WidgetRef ref) {
    final count = ref.watch(templatesProvider).value?.length ?? 0;
    return count == 0 ? '常記的花費，點一下就記好' : '$count 個';
  }

  static String _budgetSummary(WidgetRef ref) {
    final budgets = ref.watch(budgetsProvider).value ?? const [];
    if (budgets.isEmpty) return '每個月最多花多少';
    final total = budgets.where((b) => b.categoryId == null).firstOrNull;
    final count = budgets.length - (total == null ? 0 : 1);
    return [
      if (total != null) '每月 ${formatMoneyWithSign(total.amount)}',
      if (count > 0) '$count 個分類',
    ].join('・');
  }

  static String _recurringSummary(WidgetRef ref) {
    final rules = ref.watch(recurringRulesProvider).value ?? const [];
    final pending = ref.watch(pendingRecurringProvider).length;
    if (rules.isEmpty) return '車貸、訂閱、薪水，到期自動記入';
    return ['${rules.length} 項', if (pending > 0) '$pending 筆等你確認'].join('・');
  }

  /// 先問要分享還是存到手機，再產生 CSV。
  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    final share = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('分享'),
              subtitle: const Text('傳到雲端硬碟、LINE、Email'),
              onTap: () => Navigator.of(context).pop(true),
            ),
            ListTile(
              leading: const Icon(Icons.save_alt),
              title: const Text('存到手機'),
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    if (share == null || !context.mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    try {
      final service = await ref.read(backupServiceProvider.future);
      final file = await service.createCsv(ref.read(nowProvider)());
      final platform = ref.read(backupPlatformProvider);
      final done = share
          ? await platform.share(file, mimeType: 'text/csv')
          : await platform.saveAs(file, mimeType: 'text/csv');
      if (done && !share) {
        messenger.showSnackBar(const SnackBar(content: Text('CSV 已儲存')));
      }
    } on FileSystemException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('匯出失敗：${e.message}')));
    }
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    ),
  );
}
