import '../../data/tables.dart';

/// 新增固定收支時預先帶入的欄位：來自「設成固定收支」（一筆現有的紀錄）
/// 或「從紀錄找出建議」。
class RecurringSeed {
  const RecurringSeed({
    this.name = '',
    required this.type,
    this.amount,
    this.accountId,
    this.toAccountId,
    this.toAmount,
    this.categoryId,
    this.subcategoryId,
    this.note = '',
    this.day,
    this.confirmFirst = false,
  });

  final String name;
  final TransactionType type;

  /// 帳戶的單位（見 core/currency.dart）。
  final int? amount;
  final int? accountId;
  final int? toAccountId;
  final int? toAmount;
  final int? categoryId;
  final int? subcategoryId;
  final String note;

  /// 每月幾號；0 是月底。null 用開始日期那天。
  final int? day;
  final bool confirmFirst;
}
