import '../../core/local_date.dart';
import '../../data/daos/transactions_dao.dart';
import '../../data/database.dart';

/// 帳戶明細（階段 16）：每一筆紀錄對這個帳戶的影響，以及這筆之後的餘額。
///
/// 純函式，不碰資料庫與畫面，方便測試。
///
/// 餘額照時間順序一路加：期初餘額 → 第一筆 → 第二筆……
/// 同一天的紀錄依新增的順序（id），和明細頁的排列一致。
/// 所以「這筆之後的餘額」可以直接和銀行 App 的餘額逐筆對照。
class LedgerRow {
  const LedgerRow(this.item, this.change, this.balanceAfter);

  final TransactionDetails item;

  /// 對這個帳戶的影響（帳戶幣別的單位）：收入、轉入是正的，支出、轉出是負的。
  final int change;

  /// 這筆之後的餘額。
  final int balanceAfter;

  String get dateKey => item.entry.occurredOn;
}

/// 一筆紀錄對 [account] 的影響。
///
/// 轉帳：轉出帳戶減去轉出金額；轉入帳戶加上收到的金額
/// （不同幣別時是 to_amount，見 [TransactionDetails.receivedAmount]）。
int changeFor(Account account, TransactionDetails d) {
  final e = d.entry;
  return switch (e.type) {
    TransactionType.income => e.amount,
    TransactionType.expense => -e.amount,
    TransactionType.transfer =>
      e.accountId == account.id ? -e.amount : d.receivedAmount,
  };
}

/// [entries] 要從最舊排到最新（[TransactionsDao.watchAccountDetails] 的順序）。
/// 回傳的順序也一樣，畫面要新的在前時自己反過來。
List<LedgerRow> buildLedger(Account account, List<TransactionDetails> entries) {
  var balance = account.initialBalance;
  return [
    for (final d in entries)
      () {
        final change = changeFor(account, d);
        balance += change;
        return LedgerRow(d, change, balance);
      }(),
  ];
}

/// 一段期間的流入、流出，以及期間開始前、結束時的餘額。
class LedgerSummary {
  const LedgerSummary({
    required this.inflow,
    required this.outflow,
    required this.startBalance,
    required this.endBalance,
    required this.rows,
  });

  /// 收入加上轉入（正數）。
  final int inflow;

  /// 支出加上轉出（正數）。
  final int outflow;

  /// 期間開始前的餘額；看全部紀錄時就是期初餘額。
  final int startBalance;

  /// 期間結束時的餘額（例如月底）；之後的紀錄不算。
  final int endBalance;

  /// 期間裡的紀錄，從最舊到最新。
  final List<LedgerRow> rows;
}

/// [month] 是 null 代表全部紀錄；否則只看那個月（年、月有用，日忽略）。
LedgerSummary summarize(
  Account account,
  List<LedgerRow> ledger, {
  DateTime? month,
}) {
  final range = month == null ? null : monthRange(month.year, month.month);
  var start = account.initialBalance;
  var end = account.initialBalance;
  var inflow = 0;
  var outflow = 0;
  final rows = <LedgerRow>[];
  for (final row in ledger) {
    if (range != null && row.dateKey.compareTo(range.start) < 0) {
      start = row.balanceAfter;
      end = row.balanceAfter;
      continue;
    }
    if (range != null && row.dateKey.compareTo(range.end) >= 0) break;
    rows.add(row);
    end = row.balanceAfter;
    if (row.change >= 0) {
      inflow += row.change;
    } else {
      outflow -= row.change;
    }
  }
  return LedgerSummary(
    inflow: inflow,
    outflow: outflow,
    startBalance: start,
    endBalance: end,
    rows: rows,
  );
}
