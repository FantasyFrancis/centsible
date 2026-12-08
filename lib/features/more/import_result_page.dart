import 'package:material_ui/material_ui.dart';

import '../../core/currency.dart';
import '../../core/money.dart';
import '../../data/import/import_service.dart';
import '../common/adaptive.dart';

/// 匯入完成：每個月的收支、每個帳戶的餘額，讓使用者和原本的 App 對照。
class ImportResultPage extends StatelessWidget {
  const ImportResultPage({super.key, required this.result});

  final ImportResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('匯入完成'),
        automaticallyImplyLeading: false,
      ),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Text(
                '已匯入 ${formatMoney(result.entryCount)} 筆紀錄。\n'
                '請和原本的 App 對照下面的數字；對不起來的話，可以在「匯入紀錄」頁撤銷這次匯入。',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (result.months.isNotEmpty) ...[
              title('每個月的收支（這次匯入的紀錄，不含轉帳）'),
              for (final m in result.months)
                ListTile(
                  dense: true,
                  title: Text(m.month),
                  subtitle: Text(
                    '支出 \$${formatMoney(m.expense)}　收入 \$${formatMoney(m.income)}',
                  ),
                ),
            ],
            title('帳戶餘額（匯入後）'),
            for (final (name, balance, currency) in result.balances)
              ListTile(
                dense: true,
                title: Text(name),
                subtitle: Text(formatAmount(balance, currency)),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('完成'),
          ),
        ),
      ),
    );
  }
}
