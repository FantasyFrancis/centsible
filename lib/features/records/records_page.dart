import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/daos/transactions_dao.dart';
import '../../data/tables.dart';
import '../../providers.dart';
import '../categories/categories_page.dart';
import '../search/search_criteria.dart';
import 'records_summary.dart';
import 'records_widgets.dart';
import 'calendar_view.dart';
import '../common/adaptive.dart';
import '../common/month_switcher.dart';
import 'transaction_form_page.dart';

/// 明細頁：切換月份、當月收支摘要、依日期分組的紀錄列表。
class RecordsPage extends ConsumerWidget {
  const RecordsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(selectedMonthProvider);
    final entriesAsync = ref.watch(monthEntriesProvider);
    final view = ref.watch(recordsViewProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('明細'),
        // 月份切換放在標題列下方的獨立一列：標題列右邊有三個按鈕，
        // 窄手機上放在中間會擠不下（400 寬的畫面會超出 24 像素）。
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: MonthSwitcher(month: month),
        ),
        actions: [
          // 切到搜尋分頁並跳出鍵盤（階段 20）。和導覽列的搜尋是同一頁、同一組條件。
          IconButton(
            key: const Key('records-search'),
            tooltip: '搜尋',
            icon: const Icon(Icons.search),
            onPressed: () {
              ref.read(homeTabProvider.notifier).select(HomeTab.search);
              ref.read(searchFocusRequestProvider.notifier).request();
            },
          ),
          // 圖示顯示「按下去會切換成什麼」，和多數 App 的習慣一致。
          IconButton(
            tooltip: view == RecordsView.list ? '月曆檢視' : '列表檢視',
            icon: Icon(
              view == RecordsView.list
                  ? Icons.calendar_month_outlined
                  : Icons.view_list_outlined,
            ),
            onPressed: ref.read(recordsViewProvider.notifier).toggle,
          ),
          IconButton(
            tooltip: '分類管理',
            icon: const Icon(Icons.category_outlined),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const CategoriesPage())),
          ),
        ],
      ),
      body: ReadableWidth(
        child: entriesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('讀取失敗：$error')),
          data: (entries) => switch (view) {
            RecordsView.list => _RecordsList(entries: entries),
            RecordsView.calendar => CalendarView(entries: entries),
          },
        ),
      ),
    );
  }
}

/// 新增一筆紀錄。預設日期：
/// - 月曆檢視：選到的那一天
/// - 列表檢視：正在看本月就是今天；看其他月份就是那個月的 1 號
/// 由 HomeShell 的新增按鈕呼叫。
Future<void> openNewTransactionForm(BuildContext context, WidgetRef ref) {
  final initialDate = switch (ref.read(recordsViewProvider)) {
    RecordsView.calendar => ref.read(selectedDayProvider),
    RecordsView.list => defaultDayOf(
      ref.read(selectedMonthProvider),
      ref.read(todayProvider),
    ),
  };
  return openTransactionForm(context, initialDate: initialDate);
}

/// 開啟表單，關閉後依結果顯示提示。新增和編輯共用。
Future<void> openTransactionForm(
  BuildContext context, {
  TransactionDetails? initial,
  DateTime? initialDate,
  TransactionType initialType = TransactionType.expense,
}) async {
  final result = await Navigator.of(context).push<FormResult>(
    MaterialPageRoute(
      builder: (_) => TransactionFormPage(
        initial: initial,
        initialDate: initialDate,
        initialType: initialType,
      ),
    ),
  );
  if (result == null || !context.mounted) return;
  final message = switch (result) {
    FormResult.created => '已新增',
    FormResult.updated => '已更新',
    FormResult.deleted => '已刪除',
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _RecordsList extends StatelessWidget {
  const _RecordsList({required this.entries});

  final List<TransactionDetails> entries;

  @override
  Widget build(BuildContext context) {
    final groups = groupByDay(entries);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: MonthSummaryCard(totals: Totals.of(entries))),
        if (groups.isEmpty)
          const SliverFillRemaining(hasScrollBody: false, child: _EmptyState())
        else
          // SliverList 只建立畫面上看得到的項目，紀錄很多時也不會卡。
          SliverList.builder(
            itemCount: groups.length,
            itemBuilder: (context, i) => DaySection(group: groups[i]),
          ),
        // 留空間給右下角的新增按鈕，避免擋住最後一筆。
        const SliverToBoxAdapter(child: SizedBox(height: 88)),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.outline;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.receipt_long_outlined, size: 48, color: color),
        const SizedBox(height: 12),
        Text('這個月還沒有紀錄', style: TextStyle(color: color)),
        const SizedBox(height: 4),
        Text('點右下角的 ＋ 開始記帳', style: TextStyle(color: color)),
      ],
    );
  }
}
