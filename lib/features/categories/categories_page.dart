import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'category_form_page.dart';

/// 分類管理：支出、收入兩個分頁，可以拖拉排序、點擊編輯、新增。
class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key, this.initialType = CategoryType.expense});

  /// 一開始顯示哪個分頁。從收入表單進來時直接顯示收入分類。
  final CategoryType initialType;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: initialType == CategoryType.income ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('分類管理'),
          bottom: const TabBar(
            tabs: [
              Tab(text: '支出'),
              Tab(text: '收入'),
            ],
          ),
        ),
        body: ReadableWidth(
          child: TabBarView(
            children: [
              _CategoryList(type: CategoryType.expense),
              _CategoryList(type: CategoryType.income),
            ],
          ),
        ),
        // Builder：取得 DefaultTabController 底下的 context，才讀得到目前的分頁。
        floatingActionButton: Builder(
          builder: (context) => FloatingActionButton(
            heroTag: 'add-category',
            tooltip: '新增分類',
            onPressed: () {
              final index = DefaultTabController.of(context).index;
              openCategoryForm(
                context,
                type: index == 1 ? CategoryType.income : CategoryType.expense,
              );
            },
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
  }
}

/// 開啟分類表單，關閉後依結果顯示提示。
Future<void> openCategoryForm(
  BuildContext context, {
  required CategoryType type,
  Category? initial,
}) async {
  final result = await Navigator.of(context).push<CategoryFormResult>(
    MaterialPageRoute(
      builder: (_) => CategoryFormPage(type: type, initial: initial),
    ),
  );
  if (result == null || !context.mounted) return;
  final message = switch (result) {
    CategoryFormResult.created => '已新增分類',
    CategoryFormResult.updated => '已更新分類',
    CategoryFormResult.hidden => '已隱藏分類',
    CategoryFormResult.shown => '已取消隱藏',
    CategoryFormResult.deleted => '已刪除分類',
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _CategoryList extends ConsumerStatefulWidget {
  const _CategoryList({required this.type});

  final CategoryType type;

  @override
  ConsumerState<_CategoryList> createState() => _CategoryListState();
}

class _CategoryListState extends ConsumerState<_CategoryList> {
  /// 拖拉後、資料庫送回新順序之前，先用使用者拖好的順序顯示，
  /// 否則放開手指的瞬間清單會跳回舊順序再跳過去。
  List<Category>? _pendingOrder;

  @override
  Widget build(BuildContext context) {
    final provider = categoriesProvider(widget.type);
    // 資料庫送來新資料時，暫存的順序就不需要了。
    ref.listen(provider, (_, next) {
      if (next.hasValue && _pendingOrder != null) {
        setState(() => _pendingOrder = null);
      }
    });

    return ref
        .watch(provider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => Center(child: Text('讀取失敗：$error')),
          data: (categories) {
            final items = _pendingOrder ?? categories;
            final subs = ref.watch(subcategoriesProvider).value ?? const {};
            return ReorderableListView.builder(
              // 用我們自己的拖拉把手（右側），手機和電腦操作方式一致。
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(bottom: 88),
              header: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  '拖拉右側的把手調整順序，點分類可以編輯',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              itemCount: items.length,
              // onReorderItem 的 newIndex 已經扣掉「被拿起來的那一項」，
              // 直接 removeAt 再 insert 就是正確的位置。
              onReorderItem: (oldIndex, newIndex) =>
                  _reorder(items, oldIndex, newIndex),
              itemBuilder: (context, index) => _CategoryTile(
                // 拖拉清單的每一項都要有唯一的 key，才知道誰被移到哪裡。
                key: ValueKey(items[index].id),
                category: items[index],
                index: index,
                subcategoryCount: [
                  for (final s in subs[items[index].id] ?? const [])
                    if (!s.isHidden) s,
                ].length,
              ),
            );
          },
        );
  }

  Future<void> _reorder(
    List<Category> items,
    int oldIndex,
    int newIndex,
  ) async {
    final reordered = [...items];
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    setState(() => _pendingOrder = reordered);
    try {
      await ref.read(databaseProvider).categoriesDao.reorder(widget.type, [
        for (final c in reordered) c.id,
      ]);
    } catch (_) {
      // 寫入失敗就放棄暫存的順序，回到資料庫裡的真實順序。
      if (mounted) setState(() => _pendingOrder = null);
      rethrow;
    }
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    super.key,
    required this.category,
    required this.index,
    required this.subcategoryCount,
  });

  final Category category;
  final int index;

  /// 顯示中的子分類數量。
  final int subcategoryCount;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(context, category.color);
    final tile = ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        child: Icon(iconForCategory(category.icon), color: color),
      ),
      title: Text(category.name),
      subtitle: category.isHidden
          ? const Text('已隱藏')
          : subcategoryCount > 0
          ? Text('$subcategoryCount 個子分類')
          : null,
      trailing: ReorderableDragStartListener(
        index: index,
        child: const Padding(
          padding: EdgeInsets.all(8),
          child: Icon(Icons.drag_handle),
        ),
      ),
      onTap: () =>
          openCategoryForm(context, type: category.type, initial: category),
    );
    // 隱藏的分類淡淡地顯示，一眼就看得出來。
    return category.isHidden ? Opacity(opacity: 0.5, child: tile) : tile;
  }
}
