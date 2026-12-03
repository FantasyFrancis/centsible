import 'package:material_ui/material_ui.dart';

import '../../core/category_icons.dart';
import '../../data/database.dart';
import '../records/amount_text.dart';
import 'stats_data.dart';

// 統計的「本月」和「報表」分頁共用的小元件。

String typeLabel(TransactionType type) =>
    type == TransactionType.expense ? '支出' : '收入';

/// 0.4523 → `45.2%`
String percentText(double ratio, {int digits = 1}) =>
    '${(ratio * 100).toStringAsFixed(digits)}%';

/// 圓餅圖下方的分類列表（圖例）。點擊和點扇形的效果一樣。
class CategoryLegendTile extends StatelessWidget {
  const CategoryLegendTile({
    super.key,
    required this.slice,
    required this.type,
    required this.isSelected,
    required this.onTap,
  });

  final CategorySlice slice;
  final TransactionType type;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = categoryColor(context, slice.category.color);
    final theme = Theme.of(context);
    return ListTile(
      selected: isSelected,
      selectedTileColor: color.withValues(alpha: 0.12),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        child: Icon(iconForCategory(slice.category.icon), color: color),
      ),
      title: Text(slice.category.name),
      // 佔比條：比單看百分比數字更直覺。
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: slice.ratio,
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.12),
                  minHeight: 4,
                ),
              ),
            ),
            const SizedBox(width: 8),
            // 窄螢幕上右側的金額會佔掉大部分寬度，百分比放不下時縮小。
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  percentText(slice.ratio),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: AmountText(
            type: type,
            amount: slice.amount,
            style: theme.textTheme.titleMedium,
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}

/// 選到某個分類時，在它的圖例下方列出子分類的金額與佔比。
class SubcategoryBreakdown extends StatelessWidget {
  const SubcategoryBreakdown({
    super.key,
    required this.slices,
    required this.category,
    required this.type,
  });

  final List<SubcategorySlice> slices;
  final Category category;
  final TransactionType type;

  @override
  Widget build(BuildContext context) {
    if (slices.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final color = categoryColor(context, category.color);
    return Container(
      key: const Key('subcategory-breakdown'),
      color: color.withValues(alpha: 0.06),
      // 左邊對齊圖例的文字（跳過圖示的寬度），看得出是上面那個分類的細項。
      padding: const EdgeInsets.fromLTRB(72, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${category.name}的子分類',
            style: theme.textTheme.labelMedium?.copyWith(color: color),
          ),
          for (final s in slices)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      s.subcategory?.name ?? '未指定',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.subcategory == null
                          ? TextStyle(color: theme.colorScheme.outline)
                          : null,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        percentText(s.ratio),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: AmountText(type: type, amount: s.amount),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
