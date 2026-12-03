import 'package:material_ui/material_ui.dart';

import '../data/tables.dart';

/// 帳戶類型的中文名稱與圖示。用 extension 加在 enum 上，
/// 用法是 `AccountType.cash.label`，不用到處寫 switch。
extension AccountTypeDisplay on AccountType {
  String get label => switch (this) {
    AccountType.cash => '現金',
    AccountType.bank => '銀行',
    AccountType.credit => '信用卡',
    AccountType.other => '其他',
  };

  IconData get icon => switch (this) {
    AccountType.cash => Icons.payments_outlined,
    AccountType.bank => Icons.account_balance_outlined,
    AccountType.credit => Icons.credit_card,
    AccountType.other => Icons.wallet_outlined,
  };
}

/// 帳戶群組可以選的圖示（名稱 → 圖示）。名稱存在資料庫的 account_groups.icon。
const accountGroupIcons = <String, IconData>{
  'cash': Icons.payments_outlined,
  'bank': Icons.account_balance_outlined,
  'credit': Icons.credit_card,
  'other': Icons.wallet_outlined,
  'stored': Icons.contactless_outlined,
  'epay': Icons.phone_iphone,
  'savings': Icons.savings_outlined,
  'invest': Icons.trending_up,
  'foreign': Icons.currency_exchange,
  'person': Icons.person_outline,
  'loan': Icons.handshake_outlined,
  'gift': Icons.card_giftcard,
};

IconData iconForAccountGroup(String? name) =>
    accountGroupIcons[name] ?? Icons.wallet_outlined;
