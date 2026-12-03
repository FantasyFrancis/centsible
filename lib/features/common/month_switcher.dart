import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';

/// 切換月份：‹ 2026年12月 ›。點標題回到本月。
/// 明細頁和統計頁共用，兩頁看的是同一個月份（selectedMonthProvider）。
/// 帳戶明細頁（階段 16）有自己的月份，傳 [onPrevious]、[onNext]、[onReset] 進來。
class MonthSwitcher extends ConsumerWidget {
  const MonthSwitcher({
    super.key,
    required this.month,
    this.onPrevious,
    this.onNext,
    this.onReset,
  });

  final DateTime month;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(selectedMonthProvider.notifier);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '上個月',
          icon: const Icon(Icons.chevron_left),
          onPressed: onPrevious ?? notifier.previous,
        ),
        // 點月份標題回到本月。
        // Flexible + FittedBox：字體放大時標題縮小，不會把左右箭頭擠出畫面。
        Flexible(
          child: TextButton(
            onPressed: onReset ?? notifier.reset,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                DateFormat('yyyy年M月', 'zh_TW').format(month),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '下個月',
          icon: const Icon(Icons.chevron_right),
          onPressed: onNext ?? notifier.next,
        ),
      ],
    );
  }
}
