import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currency.dart';
import '../../data/daos/recurring_dao.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../common/adaptive.dart';

/// 到期、等使用者確認金額的固定收支（設定了「到期時先讓我確認金額」的那些）。
///
/// 同一項固定收支一次只列最早的那一次：必須照日期順序處理，
/// 記入或略過之後，下一次才會出現。
class RecurringConfirmPage extends ConsumerWidget {
  const RecurringConfirmPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingRecurringProvider);
    // 每一項只取最早的一次，並記下後面還有幾次。
    final first = <int, PendingOccurrence>{};
    final counts = <int, int>{};
    for (final p in pending) {
      first.putIfAbsent(p.rule.id, () => p);
      counts[p.rule.id] = (counts[p.rule.id] ?? 0) + 1;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('確認固定收支')),
      body: ReadableWidth(
        child: first.isEmpty
            ? const Center(child: Text('沒有等待確認的固定收支'))
            : ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      '確認這一期的金額後按「記入」；這一期不用記（例如沒有扣款）就按「略過」。',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  for (final p in first.values)
                    _PendingCard(
                      key: ValueKey('pending-${p.rule.id}-${p.date}'),
                      pending: p,
                      more: counts[p.rule.id]! - 1,
                    ),
                ],
              ),
      ),
    );
  }
}

class _PendingCard extends ConsumerStatefulWidget {
  const _PendingCard({super.key, required this.pending, required this.more});

  final PendingOccurrence pending;

  /// 這一項後面還有幾次也到期了。
  final int more;

  @override
  ConsumerState<_PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends ConsumerState<_PendingCard> {
  final _controller = TextEditingController();
  String? _error;
  bool _busy = false;
  bool _filled = false;

  RecurringRule get _rule => widget.pending.rule;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = ref.watch(allAccountsProvider).value ?? const [];
    final account = accounts.where((a) => a.id == _rule.accountId).firstOrNull;
    final currency = currencyOf(account?.currency ?? twd);
    if (!_filled && account != null) {
      _filled = true;
      _controller.text = plainAmount(_rule.amount, currency.code);
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_rule.name, style: theme.textTheme.titleMedium),
            Text(
              [
                DateFormat(
                  'yyyy年M月d日 EEEE',
                  'zh_TW',
                ).format(widget.pending.date),
                ?account?.name,
                if (widget.more > 0) '之後還有 ${widget.more} 次也到期了',
              ].join('・'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              key: ValueKey('confirm-amount-${_rule.id}'),
              controller: _controller,
              keyboardType: TextInputType.numberWithOptions(
                decimal: currency.decimals > 0,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: '這一期的金額',
                prefixText: '${currency.symbol} ',
                isDense: true,
                errorText: _error,
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: 4),
            // 按鈕用 Wrap：字體放大時放不下一行就換行，不會超出畫面。
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: _busy ? null : _skip,
                  child: const Text('略過'),
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _confirm(currency.code),
                  child: const Text('記入'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirm(String code) async {
    final amount = parseAmount(_controller.text, code);
    if (amount == null || amount <= 0) {
      setState(() => _error = '請輸入大於 0 的金額');
      return;
    }
    await _run(
      () => ref
          .read(databaseProvider)
          .recurringDao
          .confirm(_rule.id, widget.pending.date, amount: amount),
      '已記入「${_rule.name}」',
    );
  }

  Future<void> _skip() => _run(
    () => ref
        .read(databaseProvider)
        .recurringDao
        .skip(_rule.id, widget.pending.date),
    '已略過這一期「${_rule.name}」',
  );

  Future<void> _run(Future<void> Function() action, String message) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
