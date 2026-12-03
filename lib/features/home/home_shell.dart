import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import '../accounts/accounts_page.dart';
import '../more/more_page.dart';
import '../records/records_page.dart';
import '../records/records_widgets.dart';
import '../recurring/recurring_confirm_page.dart';
import '../stats/stats_page.dart';

/// App 主框架：底部導覽列加上四個分頁。
///
/// 新增按鈕放在這一層（最外層的 Scaffold），不放在各分頁自己的 Scaffold：
/// 提示訊息（SnackBar）只會顯示在最外層的 Scaffold，只有同一層的按鈕
/// 才會被自動往上推；放在分頁裡的按鈕會被提示訊息蓋住。
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // 打開 App 時，把到期的固定收支記入。等第一個畫面出來再做，提示訊息才有地方顯示。
    WidgetsBinding.instance.addPostFrameCallback((_) => _runRecurring());
    // 從背景回到 App（例如隔天才再打開）時也再做一次。
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _onResume() {
    // 「今天」在 App 啟動時算一次；過了午夜才回到 App，要重新算。
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (today != ref.read(todayProvider)) ref.invalidate(todayProvider);
    _runRecurring();
  }

  Future<void> _runRecurring() async {
    final db = ref.read(databaseProvider);
    final result = await db.recurringDao.runDue(ref.read(todayProvider));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (result.created.isNotEmpty) {
      final ids = result.created;
      messenger.showSnackBar(
        SnackBar(
          content: Text('已自動記入 ${ids.length} 筆固定收支'),
          action: SnackBarAction(
            label: '查看',
            onPressed: () => _showCreated(ids),
          ),
        ),
      );
    }
    if (result.failed.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('「${result.failed.join('、')}」記不進去，請到「更多 → 固定收支」檢查設定'),
        ),
      );
    }
  }

  /// 列出剛剛自動記入的紀錄。
  Future<void> _showCreated(List<int> ids) async {
    final details = await ref
        .read(databaseProvider)
        .transactionsDao
        .detailsByIds(ids);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  '自動記入的固定收支',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final item in details) EntryTile(item: item),
            ],
          ),
        ),
      ),
    );
  }

  static const _pages = <Widget>[
    RecordsPage(),
    StatsPage(),
    AccountsPage(),
    MorePage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack 會保留每個分頁的狀態，切回來時不會重新捲到最上面。
      //
      // 看不到的分頁用 TickerMode 關掉（階段 14 效能）：Riverpod 會暫停它們
      // 對資料的監聽。不然看過一次統計之後，每記一筆帳，背景都會把全部紀錄
      // （兩萬筆時要幾百毫秒）重新讀一次，給一個根本看不到的畫面用。
      // 切回統計時才讀一次最新的資料。
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _pages.length; i++)
            TickerMode(enabled: i == _index, child: _pages[i]),
        ],
      ),
      floatingActionButton: _buildFab(),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (ref.watch(pendingRecurringProvider) case final pending
              when pending.isNotEmpty)
            _PendingBanner(count: pending.length),
          _navigationBar(),
        ],
      ),
    );
  }

  Widget _navigationBar() {
    return NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: (i) => setState(() => _index = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.receipt_long_outlined),
          selectedIcon: Icon(Icons.receipt_long),
          label: '明細',
        ),
        NavigationDestination(
          icon: Icon(Icons.pie_chart_outline),
          selectedIcon: Icon(Icons.pie_chart),
          label: '統計',
        ),
        NavigationDestination(
          icon: Icon(Icons.account_balance_wallet_outlined),
          selectedIcon: Icon(Icons.account_balance_wallet),
          label: '帳戶',
        ),
        NavigationDestination(icon: Icon(Icons.more_horiz), label: '更多'),
      ],
    );
  }

  /// 依目前的分頁顯示對應的新增按鈕；統計、更多頁沒有。
  Widget? _buildFab() => switch (_index) {
    0 => FloatingActionButton(
      key: const ValueKey('fab-record'),
      tooltip: '新增紀錄',
      onPressed: () => openNewTransactionForm(context, ref),
      child: const Icon(Icons.add),
    ),
    2 => FloatingActionButton(
      key: const ValueKey('fab-account'),
      tooltip: '新增帳戶',
      onPressed: () => openAccountForm(context),
      child: const Icon(Icons.add),
    ),
    _ => null,
  };
}

/// 有固定收支到期、等使用者確認時，顯示在底部導覽列上方。
class _PendingBanner extends StatelessWidget {
  const _PendingBanner({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const Key('pending-recurring-banner'),
      color: theme.colorScheme.secondaryContainer,
      child: ListTile(
        dense: true,
        leading: const Icon(Icons.notifications_active_outlined),
        title: Text('$count 筆固定收支到期，等你確認金額'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const RecurringConfirmPage())),
      ),
    );
  }
}
