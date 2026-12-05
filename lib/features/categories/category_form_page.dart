import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'subcategories_page.dart';

/// 分類表單關閉時回傳的結果，用來顯示提示訊息。
enum CategoryFormResult { created, updated, hidden, shown, deleted }

/// 新增或編輯分類。[initial] 為 null 時是新增。
class CategoryFormPage extends ConsumerStatefulWidget {
  const CategoryFormPage({super.key, required this.type, this.initial});

  final CategoryType type;
  final Category? initial;

  @override
  ConsumerState<CategoryFormPage> createState() => _CategoryFormPageState();
}

class _CategoryFormPageState extends ConsumerState<CategoryFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  late String _icon;
  int? _color; // 新增時等分類清單載入後，再挑一個還沒用過的顏色
  bool _busy = false;

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _nameController.text = initial?.name ?? '';
    _icon = initial?.icon ?? 'shopping_bag';
    _color = initial?.color;
    // 名稱改變時重畫，讓上方的預覽跟著更新。
    _nameController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 新增時預設挑一個同類型分類還沒用過的顏色，新分類比較容易和舊的區分。
    final existing = ref.watch(categoriesProvider(widget.type)).value;
    if (_color == null && existing != null) {
      final used = {for (final c in existing) c.color};
      _color = categoryColors.firstWhere(
        (c) => !used.contains(c),
        orElse: () => categoryColors.first,
      );
    }
    final color = Color(_color ?? categoryColors.first);
    final theme = Theme.of(context);
    final typeLabel = widget.type == CategoryType.expense ? '支出' : '收入';
    final initial = widget.initial;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '編輯$typeLabel分類' : '新增$typeLabel分類'),
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: '刪除分類',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : _confirmDelete,
            ),
        ],
      ),
      body: ReadableWidth(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // 預覽：選圖示、顏色、改名稱時即時看到效果。
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 32,
                      backgroundColor: color.withValues(alpha: 0.15),
                      child: Icon(
                        iconForCategory(_icon),
                        color: color,
                        size: 32,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _nameController.text.trim().isEmpty
                          ? '分類名稱'
                          : _nameController.text.trim(),
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('category-name'),
                controller: _nameController,
                autofocus: !_isEditing,
                maxLength: 20,
                decoration: const InputDecoration(
                  labelText: '名稱',
                  border: OutlineInputBorder(),
                ),
                validator: (text) =>
                    (text ?? '').trim().isEmpty ? '請輸入分類名稱' : null,
              ),
              if (initial != null)
                _SubcategoriesTile(category: initial, enabled: !_busy),
              const SizedBox(height: 8),
              Text('圖示', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final entry in categoryIcons.entries)
                    IconButton(
                      key: ValueKey('icon-${entry.key}'),
                      isSelected: entry.key == _icon,
                      icon: Icon(entry.value),
                      // 選到的圖示用分類顏色的淡色背景標示。
                      style: IconButton.styleFrom(
                        backgroundColor: entry.key == _icon
                            ? color.withValues(alpha: 0.2)
                            : null,
                        foregroundColor: entry.key == _icon ? color : null,
                      ),
                      onPressed: () => setState(() => _icon = entry.key),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('顏色', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in categoryColors)
                    _ColorDot(
                      key: ValueKey('color-$c'),
                      color: Color(c),
                      selected: c == _color,
                      onTap: () => setState(() => _color = c),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('儲存'),
              ),
              if (initial != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _setHidden(!initial.isHidden),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: Icon(
                    initial.isHidden
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  label: Text(initial.isHidden ? '取消隱藏' : '隱藏分類'),
                ),
                const SizedBox(height: 8),
                Text(
                  initial.isHidden
                      ? '取消隱藏後，這個分類會重新出現在記帳的選單裡。'
                      : '隱藏後，這個分類不會出現在記帳的選單裡，但舊紀錄照常顯示。',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final dao = ref.read(databaseProvider).categoriesDao;
    final color = _color ?? categoryColors.first;
    await _run(() async {
      if (_isEditing) {
        await dao.updateCategory(
          widget.initial!.id,
          name: _nameController.text,
          icon: _icon,
          color: color,
        );
        return CategoryFormResult.updated;
      }
      await dao.createCategory(
        name: _nameController.text,
        type: widget.type,
        icon: _icon,
        color: color,
      );
      return CategoryFormResult.created;
    });
  }

  Future<void> _setHidden(bool hidden) async {
    await _run(() async {
      await ref
          .read(databaseProvider)
          .categoriesDao
          .setHidden(widget.initial!.id, hidden);
      return hidden ? CategoryFormResult.hidden : CategoryFormResult.shown;
    });
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('刪除「${widget.initial!.name}」？'),
        content: const Text('只有沒有任何紀錄和預算的分類可以刪除。刪除後無法復原。'),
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
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await ref
          .read(databaseProvider)
          .categoriesDao
          .deleteCategory(widget.initial!.id);
      return CategoryFormResult.deleted;
    });
  }

  /// 執行資料庫操作：成功就關閉表單並回傳結果，失敗就顯示 DAO 的中文錯誤訊息。
  Future<void> _run(Future<CategoryFormResult> Function() action) async {
    setState(() => _busy = true);
    try {
      final result = await action();
      if (mounted) Navigator.of(context).pop(result);
    } on ArgumentError catch (e) {
      _showError('${e.message}');
    } on StateError catch (e) {
      _showError(e.message);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 可以點選的圓形色塊，選到的有外框和打勾。
class _ColorDot extends StatelessWidget {
  const _ColorDot({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: selected
                ? Border.all(
                    color: Theme.of(context).colorScheme.onSurface,
                    width: 3,
                  )
                : null,
          ),
          child: selected
              ? const Icon(Icons.check, color: Colors.white, size: 20)
              : null,
        ),
      ),
    );
  }
}

/// 編輯分類時的「子分類」入口，顯示目前有幾個。
class _SubcategoriesTile extends ConsumerWidget {
  const _SubcategoriesTile({required this.category, required this.enabled});

  final Category category;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subs = ref.watch(subcategoriesProvider).value?[category.id] ?? [];
    final visible = subs.where((s) => !s.isHidden).length;
    final hidden = subs.length - visible;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: ListTile(
        key: const Key('subcategories-entry'),
        leading: const Icon(Icons.account_tree_outlined),
        title: const Text('子分類'),
        subtitle: Text(
          subs.isEmpty
              ? '還沒有子分類'
              : hidden == 0
              ? '$visible 個'
              : '$visible 個，另有 $hidden 個已隱藏',
        ),
        trailing: const Icon(Icons.chevron_right),
        enabled: enabled,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SubcategoriesPage(category: category),
          ),
        ),
      ),
    );
  }
}
