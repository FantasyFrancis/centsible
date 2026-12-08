import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../data/daos/subcategories_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'subcategory_name_dialog.dart';

/// 某個分類的子分類：新增、改名、隱藏、刪除、拖拉排序。
class SubcategoriesPage extends ConsumerStatefulWidget {
  const SubcategoriesPage({super.key, required this.category});

  final Category category;

  @override
  ConsumerState<SubcategoriesPage> createState() => _SubcategoriesPageState();
}

class _SubcategoriesPageState extends ConsumerState<SubcategoriesPage> {
  /// 拖拉後、資料庫送回新順序之前的暫存順序（和分類管理頁同樣的做法）。
  List<Subcategory>? _pendingOrder;

  @override
  Widget build(BuildContext context) {
    ref.listen(subcategoriesProvider, (_, next) {
      if (next.hasValue && _pendingOrder != null) {
        setState(() => _pendingOrder = null);
      }
    });
    final category = widget.category;
    final color = categoryColor(context, category.color);

    return Scaffold(
      appBar: AppBar(title: Text('${category.name}的子分類')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add-subcategory',
        tooltip: '新增子分類',
        onPressed: _add,
        child: const Icon(Icons.add),
      ),
      body: ReadableWidth(
        child: ref
            .watch(subcategoriesProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text('讀取失敗：$error')),
              data: (grouped) {
                final items =
                    _pendingOrder ??
                    grouped[category.id] ??
                    const <Subcategory>[];
                if (items.isEmpty) {
                  return const Center(child: Text('還沒有子分類，按右下角的按鈕新增'));
                }
                return ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  padding: const EdgeInsets.only(bottom: 88),
                  header: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      '記帳時，選了「${category.name}」之後可以再選子分類，也可以不選。\n'
                      '拖拉右側的把手調整順序，點子分類可以改名、隱藏或刪除。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  itemCount: items.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      _reorder(items, oldIndex, newIndex),
                  itemBuilder: (context, index) {
                    final sub = items[index];
                    final tile = ListTile(
                      key: ValueKey(sub.id),
                      leading: Icon(
                        iconForCategory(category.icon),
                        color: color,
                      ),
                      title: Text(sub.name),
                      subtitle: sub.isHidden ? const Text('已隱藏') : null,
                      trailing: ReorderableDragStartListener(
                        index: index,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                      onTap: () => _showActions(sub),
                    );
                    return KeyedSubtree(
                      key: ValueKey(sub.id),
                      child: sub.isHidden
                          ? Opacity(opacity: 0.5, child: tile)
                          : tile,
                    );
                  },
                );
              },
            ),
      ),
    );
  }

  SubcategoriesDao get _dao => ref.read(databaseProvider).subcategoriesDao;

  Future<void> _add() async {
    final id = await showSubcategoryNameDialog<int>(
      context,
      title: '新增子分類',
      onSubmit: (name) =>
          _dao.createSubcategory(categoryId: widget.category.id, name: name),
    );
    if (id != null) _snack('已新增子分類');
  }

  Future<void> _showActions(Subcategory sub) async {
    final action = await showModalBottomSheet<_Action>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                sub.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('改名'),
              onTap: () => Navigator.of(context).pop(_Action.rename),
            ),
            ListTile(
              leading: Icon(
                sub.isHidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              title: Text(sub.isHidden ? '取消隱藏' : '隱藏'),
              subtitle: Text(
                sub.isHidden ? '重新出現在記帳的選單裡' : '不再出現在記帳的選單裡，舊紀錄照常顯示',
              ),
              onTap: () => Navigator.of(context).pop(_Action.toggleHidden),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('刪除'),
              subtitle: const Text('只有沒有任何紀錄的子分類可以刪除'),
              onTap: () => Navigator.of(context).pop(_Action.delete),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;

    switch (action) {
      case _Action.rename:
        final renamed = await showSubcategoryNameDialog<bool>(
          context,
          title: '修改子分類名稱',
          initialName: sub.name,
          onSubmit: (name) async {
            await _dao.rename(sub.id, name);
            return true;
          },
        );
        if (renamed == true) _snack('已更新子分類');
      case _Action.toggleHidden:
        await _dao.setHidden(sub.id, !sub.isHidden);
        _snack(sub.isHidden ? '已取消隱藏' : '已隱藏子分類');
      case _Action.delete:
        await _confirmDelete(sub);
    }
  }

  Future<void> _confirmDelete(Subcategory sub) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('刪除「${sub.name}」？'),
        content: const Text('刪除後無法復原。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _dao.deleteSubcategory(sub.id);
      _snack('已刪除子分類');
    } on StateError catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _reorder(
    List<Subcategory> items,
    int oldIndex,
    int newIndex,
  ) async {
    final reordered = [...items];
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    setState(() => _pendingOrder = reordered);
    try {
      await _dao.reorder(widget.category.id, [for (final s in reordered) s.id]);
    } catch (_) {
      if (mounted) setState(() => _pendingOrder = null);
      rethrow;
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

enum _Action { rename, toggleHidden, delete }
