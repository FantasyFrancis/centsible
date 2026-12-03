import 'package:drift/drift.dart';

import 'database.dart';

/// 一個預設的主分類，以及它底下的子分類。
class DefaultCategory {
  const DefaultCategory(
    this.name,
    this.type,
    this.icon,
    this.color,
    this.subcategories,
  );

  final String name;
  final CategoryType type;
  final String icon;
  final int color;
  final List<String> subcategories;
}

/// 預設分類：照使用者在 CWMoney 用過的分類（階段 8 依使用者要求改成這一套）。
/// 子分類依使用次數排列，最常用的在前面。
const defaultCategories = [
  DefaultCategory('飲食', CategoryType.expense, 'restaurant', 0xFFEF6C00, [
    '午餐', '晚餐', '飲料', '早餐', '宵夜', '零食&點心', '酒', //
  ]),
  DefaultCategory('交通', CategoryType.expense, 'directions_car', 0xFF1E88E5, [
    '停車費', '加油費', '計程車', '公車', '捷運', '租車', '過路費', '洗車', //
    '維修保養', '飛機',
  ]),
  DefaultCategory('購物', CategoryType.expense, 'shopping_bag', 0xFFD81B60, [
    '網路購物', '量販', '3c產品', '服飾', '美妝保養', '車車', '鞋子', //
  ]),
  DefaultCategory('娛樂', CategoryType.expense, 'sports_esports', 0xFF8E24AA, [
    '遊戲', '數位服務', '旅遊', '電影', '周邊', '唱歌', '音樂', //
  ]),
  DefaultCategory('數位服務', CategoryType.expense, 'subscriptions', 0xFF00ACC1, [
    'AI工具',
  ]),
  DefaultCategory('電信', CategoryType.expense, 'phone_android', 0xFF3949AB, [
    '行動電話費', '訂閱費', //
  ]),
  DefaultCategory('醫療&健康', CategoryType.expense, 'local_hospital', 0xFFE53935, [
    '健身運動', '看診', '眼科', '健康檢查', '牙醫', //
  ]),
  DefaultCategory('學習', CategoryType.expense, 'school', 0xFF43A047, [
    '報名費', '影印', '文具', '書籍', //
  ]),
  DefaultCategory('送禮&捐贈', CategoryType.expense, 'card_giftcard', 0xFFF9A825, [
    '紅包', '送禮', //
  ]),
  DefaultCategory(
    '金融&保險',
    CategoryType.expense,
    'account_balance',
    0xFF6D4C41,
    [
      '手續費', '手機保險', '車貸', '汽車保險', '定期定額', '勞健保', //
    ],
  ),
  DefaultCategory('稅金', CategoryType.expense, 'receipt_long', 0xFF7CB342, [
    '規費',
  ]),
  DefaultCategory('其他雜項', CategoryType.expense, 'more_horiz', 0xFF757575, [
    '借出&代墊', '垃圾袋', '運費', '訂金', '遺失', '歸0', '罰單', '匯差', //
  ]),
  DefaultCategory('主動收入', CategoryType.income, 'work', 0xFF00897B, [
    '老媽信用卡', '代付', '薪資', '獎金', '退稅', '營業收入', //
  ]),
  DefaultCategory('被動收入', CategoryType.income, 'savings', 0xFF1E88E5, [
    '回饋', '利息收入', '禮金&紅包', '投資獲利', '零用錢', //
  ]),
  DefaultCategory('意外收入', CategoryType.income, 'redeem', 0xFFF9A825, [
    'usport', '中獎', //
  ]),
];

/// 0.7.0 以前的預設分類。升級時：沒有紀錄的移除，有紀錄的隱藏。
const legacyDefaultCategories = {
  CategoryType.expense: ['食', '衣', '住', '行', '育', '樂', '其他'],
  CategoryType.income: ['薪資', '獎金', '其他'],
};

/// 第一次建立資料庫時寫入的預設分類與帳戶。
Future<void> insertDefaultData(AppDatabase db) async {
  await applyDefaultCategories(db);
  await db.customStatement(
    "INSERT INTO accounts (name, type, sort_order) "
    "VALUES ('現金', 'cash', 0), ('銀行', 'bank', 1)",
  );
}

/// 預設的帳戶群組：對應原本的四種帳戶類型。（名稱、圖示、類型）
const defaultAccountGroups = [
  ('現金', 'cash', 'cash'),
  ('銀行', 'bank', 'bank'),
  ('信用卡', 'credit', 'credit'),
  ('其他', 'other', 'other'),
];

/// 寫入預設的帳戶群組，並把還沒有群組的帳戶，依類型放進對應的群組。
/// 新安裝和升級（版本 3 → 4）都用這個函式；和 [applyDefaultCategories]
/// 一樣只用 SQL，將來的版本執行時結果仍然相同。
Future<void> insertDefaultAccountGroups(AppDatabase db) async {
  for (final (order, (name, icon, type)) in defaultAccountGroups.indexed) {
    await db.customStatement(
      'INSERT OR IGNORE INTO account_groups (name, icon, sort_order, default_type) '
      'VALUES (?, ?, ?, ?)',
      [name, icon, order, type],
    );
  }
  await db.customStatement(
    'UPDATE accounts SET group_id = '
    '(SELECT id FROM account_groups WHERE default_type = accounts.type) '
    'WHERE group_id IS NULL',
  );
}

/// 寫入預設的主分類和子分類。新安裝和升級（版本 1 → 2）都用這個函式。
///
/// 全部用 SQL 寫，不用 drift 產生的資料類別：升級步驟寫好之後就不能再變，
/// 但資料類別會隨著之後的版本加欄位而改變。只用 SQL 並且明確列出欄位，
/// 這段程式在將來的版本裡執行，結果仍然一樣。
///
/// 已經有同名、同類型的主分類（例如使用者自己建過「飲食」）時，沿用它，不重複建立；
/// 子分類同名的也略過。使用者原本自己建立的分類排在預設分類後面。
Future<void> applyDefaultCategories(
  AppDatabase db, {
  bool replaceLegacy = false,
}) async {
  for (final type in CategoryType.values) {
    final defaults = [
      for (final c in defaultCategories)
        if (c.type == type) c,
    ];
    final defaultIds = <int>[];
    for (final (order, c) in defaults.indexed) {
      final id = await _findOrCreateCategory(db, c, order);
      defaultIds.add(id);
      for (final (subOrder, name) in c.subcategories.indexed) {
        await db.customStatement(
          'INSERT OR IGNORE INTO subcategories (category_id, name, sort_order) '
          'VALUES (?, ?, ?)',
          [id, name, subOrder],
        );
      }
    }

    // 其他分類（使用者自己建的、舊的預設分類）排到預設分類後面，彼此的順序不變。
    final ids = defaultIds.join(', ');
    await db.customStatement(
      'UPDATE categories SET sort_order = sort_order + ? '
      'WHERE type = ? AND id NOT IN ($ids)',
      [defaults.length, type.name],
    );

    if (replaceLegacy) {
      await _retireLegacyDefaults(db, type, defaultIds);
    }
  }
}

Future<int> _findOrCreateCategory(
  AppDatabase db,
  DefaultCategory c,
  int order,
) async {
  final existing = await db
      .customSelect(
        'SELECT id FROM categories WHERE type = ? AND name = ?',
        variables: [Variable(c.type.name), Variable(c.name)],
      )
      .getSingleOrNull();
  if (existing != null) {
    final id = existing.read<int>('id');
    await db.customStatement(
      'UPDATE categories SET sort_order = ?, is_hidden = 0 WHERE id = ?',
      [order, id],
    );
    return id;
  }
  return db.customInsert(
    'INSERT INTO categories (name, type, icon, color, sort_order, is_default) '
    'VALUES (?, ?, ?, ?, ?, 1)',
    variables: [
      Variable(c.name),
      Variable(c.type.name),
      Variable(c.icon),
      Variable(c.color),
      Variable(order),
    ],
  );
}

/// 舊的預設分類：沒有紀錄也沒有預算的刪除，有的改成隱藏（紀錄不受影響）。
/// 只處理「預設」的分類（is_default = 1），使用者自己建的同名分類不動。
Future<void> _retireLegacyDefaults(
  AppDatabase db,
  CategoryType type,
  List<int> keepIds,
) async {
  final names = legacyDefaultCategories[type]!;
  final rows = await db
      .customSelect(
        'SELECT id FROM categories WHERE type = ? AND is_default = 1 '
        'AND name IN (${List.filled(names.length, '?').join(', ')}) '
        'AND id NOT IN (${keepIds.join(', ')})',
        variables: [Variable(type.name), for (final n in names) Variable(n)],
      )
      .get();
  for (final row in rows) {
    final id = row.read<int>('id');
    final used = await db
        .customSelect(
          'SELECT EXISTS (SELECT 1 FROM transactions WHERE category_id = ?1) '
          'OR EXISTS (SELECT 1 FROM budgets WHERE category_id = ?1) AS used',
          variables: [Variable(id)],
        )
        .getSingle();
    if (used.read<bool>('used')) {
      await db.customStatement(
        'UPDATE categories SET is_hidden = 1 WHERE id = ?',
        [id],
      );
    } else {
      await db.customStatement(
        'DELETE FROM subcategories WHERE category_id = ?',
        [id],
      );
      await db.customStatement('DELETE FROM categories WHERE id = ?', [id]);
    }
  }
}
