import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import '../accounts/accounts_page.dart';
import '../common/adaptive.dart';
import '../more/more_page.dart';
import '../records/records_page.dart';
import '../records/records_widgets.dart';
import '../recurring/recurring_confirm_page.dart';
import '../search/search_page.dart';
import '../stats/stats_page.dart';

/// App 主框架：導覽列加上五個分頁（階段 20 加了搜尋）。
///
/// 導覽列在手機直放時在底部；iPad、手機橫放（寬度 600 以上）時改到左側（階段 17），
/// 螢幕比較寬、比較矮，放左邊才不會擠掉看圖表的高度。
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
  int get _index => ref.watch(homeTabProvider).index;

  void _select(int i) =>
      ref.read(homeTabProvider.notifier).select(HomeTab.values[i]);

  /// 手機轉向時，分頁從 body 搬到 Row 裡（或反過來）。有 GlobalKey 的話，
  /// Flutter 會把整棵分頁「搬過去」而不是重建，捲動位置、統計選到的分頁都還在。
  final _pagesKey = GlobalKey();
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

  /// 順序和 [HomeTab] 一樣。
  static const _pages = <Widget>[
    RecordsPage(),
    StatsPage(),
    AccountsPage(),
    SearchPage(),
    MorePage(),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = isWideLayout(context);
    // IndexedStack 會保留每個分頁的狀態，切回來時不會重新捲到最上面。
    //
    // 看不到的分頁用 TickerMode 關掉（階段 14 效能）：Riverpod 會暫停它們
    // 對資料的監聽。不然看過一次統計之後，每記一筆帳，背景都會把全部紀錄
    // （兩萬筆時要幾百毫秒）重新讀一次，給一個根本看不到的畫面用。
    // 切回統計時才讀一次最新的資料。
    final pages = IndexedStack(
      key: _pagesKey,
      index: _index,
      children: [
        for (var i = 0; i < _pages.length; i++)
          TickerMode(enabled: i == _index, child: _pages[i]),
      ],
    );
    final pending = ref.watch(pendingRecurringProvider);
    return Scaffold(
      body: wide
          ? Row(
              children: [
                _navigationRail(),
                const VerticalDivider(width: 1),
                Expanded(child: pages),
              ],
            )
          : pages,
      floatingActionButton: _buildFab(),
      // 大螢幕上導覽列在左邊，底部只剩「固定收支到期」的提示（有的話）。
      bottomNavigationBar: wide && pending.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pending.isNotEmpty) _PendingBanner(count: pending.length),
                if (!wide) _navigationBar(),
              ],
            ),
    );
  }

  /// 大螢幕的左側導覽列。目的地和底部導覽列一樣，只是換一種排法。
  Widget _navigationRail() {
    final rail = NavigationRail(
      selectedIndex: _index,
      onDestinationSelected: _select,
      labelType: NavigationRailLabelType.all,
      groupAlignment: -1, // 從上面開始排
      destinations: [
        for (final d in _destinations)
          NavigationRailDestination(
            icon: Icon(d.icon),
            selectedIcon: Icon(d.selectedIcon),
            label: Text(d.label),
          ),
      ],
    );
    // 手機橫放只有 390 高，字體放大時五個分頁放不下（階段 20 多了搜尋），
    // 放不下就讓導覽列可以上下捲；放得下時撐滿整個高度，和原本一樣。
    return SafeArea(
      right: false,
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(child: rail),
          ),
        ),
      ),
    );
  }

  /// 五個分頁的圖示和名稱，底部導覽列和左側導覽列共用。順序和 [HomeTab] 一樣。
  static const _destinations = [
    (
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long,
      label: '明細',
    ),
    (icon: Icons.pie_chart_outline, selectedIcon: Icons.pie_chart, label: '統計'),
    (
      icon: Icons.account_balance_wallet_outlined,
      selectedIcon: Icons.account_balance_wallet,
      label: '帳戶',
    ),
    (icon: Icons.search, selectedIcon: Icons.search, label: '搜尋'),
    (icon: Icons.more_horiz, selectedIcon: Icons.more_horiz, label: '更多'),
  ];

  Widget _navigationBar() {
    return NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: _select,
      destinations: [
        for (final d in _destinations)
          NavigationDestination(
            icon: Icon(d.icon),
            selectedIcon: Icon(d.selectedIcon),
            label: d.label,
          ),
      ],
    );
  }

  /// 依目前的分頁顯示對應的新增按鈕；統計、搜尋、更多頁沒有。
  Widget? _buildFab() => switch (HomeTab.values[_index]) {
    HomeTab.records => FloatingActionButton(
      key: const ValueKey('fab-record'),
      tooltip: '新增紀錄',
      onPressed: () => openNewTransactionForm(context, ref),
      child: const Icon(Icons.add),
    ),
    HomeTab.accounts => FloatingActionButton(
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
