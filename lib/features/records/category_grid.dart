import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../data/database.dart';

/// 新增紀錄的分類：圖示排成格子（階段 19）。
///
/// [quick] 不是 null 時，先只顯示這幾個常用的，最後一格是「全部」；
/// 按了展開成全部分類（依使用者排的順序），最後一格變成「收合」。
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    super.key,
    required this.categories,
    required this.quick,
    required this.selectedId,
    required this.expanded,
    required this.onSelected,
    required this.onToggleExpanded,
  });

  final List<Category> categories;
  final List<Category>? quick;
  final int? selectedId;
  final bool expanded;
  final ValueChanged<int> onSelected;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final shown = quick == null || expanded ? categories : quick!;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 一般手機一排 5 個；很窄（或字放很大）時 4 個，名稱才不會擠成一團。
        final columns = constraints.maxWidth >= 340 ? 5 : 4;
        const spacing = 4.0;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: 4,
          children: [
            for (final c in shown)
              SizedBox(
                width: width,
                child: _CategoryButton(
                  key: Key('category-${c.id}'),
                  label: c.name,
                  icon: iconForCategory(c.icon),
                  color: categoryColor(context, c.color),
                  selected: c.id == selectedId,
                  onTap: () => onSelected(c.id),
                ),
              ),
            if (quick != null)
              SizedBox(
                width: width,
                child: _CategoryButton(
                  key: const Key('category-more'),
                  label: expanded ? '收合' : '全部',
                  icon: expanded ? Icons.expand_less : Icons.apps,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  selected: false,
                  onTap: onToggleExpanded,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CategoryButton extends StatelessWidget {
  const _CategoryButton({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          decoration: BoxDecoration(
            color: selected ? scheme.secondaryContainer : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.16),
                  border: selected ? Border.all(color: color, width: 2) : null,
                ),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: selected
                      ? scheme.onSecondaryContainer
                      : scheme.onSurface,
                  fontWeight: selected ? FontWeight.w700 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
