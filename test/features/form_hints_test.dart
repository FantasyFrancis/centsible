import 'package:centsible/data/database.dart';
import 'package:centsible/features/records/form_hints.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var nextId = 1000;
  TransactionEntry e({
    TransactionType type = TransactionType.expense,
    int account = 1,
    int? to,
    int? category,
    String note = '',
  }) => TransactionEntry(
    id: nextId--,
    type: type,
    amount: 100,
    accountId: account,
    toAccountId: to,
    categoryId: type == TransactionType.transfer ? null : (category ?? 1),
    occurredOn: '2026-12-01',
    note: note,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  Category c(int id) => Category(
    id: id,
    name: '分類$id',
    type: CategoryType.expense,
    icon: 'restaurant',
    color: 0,
    sortOrder: id,
    isDefault: false,
    isHidden: false,
  );

  group('常用分類', () {
    final categories = [for (var i = 1; i <= 12; i++) c(i)];

    test('分類不多時全部顯示（不需要「更多」）', () {
      expect(
        FormHints.empty.quickCategories(categories.take(10).toList()),
        isNull,
      );
    });

    test('沒有紀錄時照使用者排的順序取前 9 個', () {
      final top = FormHints.empty.quickCategories(categories)!;
      expect(top.map((c) => c.id), [1, 2, 3, 4, 5, 6, 7, 8, 9]);
    });

    test('用得多的在前，一樣多的照原本順序', () {
      final hints = FormHints.fromRecent([
        e(category: 12),
        e(category: 12),
        e(category: 11),
        e(category: 3),
      ]);
      final top = hints.quickCategories(categories)!;
      expect(top.take(4).map((c) => c.id), [12, 3, 11, 1]);
    });

    test('選到的分類一定會出現', () {
      final top = FormHints.empty.quickCategories(categories, selectedId: 10)!;
      expect(top.last.id, 10);
      expect(top, hasLength(9));
    });
  });

  group('建議帳戶', () {
    final hints = FormHints.fromRecent([
      e(category: 1, account: 2), // 最近一筆
      e(category: 1, account: 3),
      e(category: 5, account: 4),
      e(type: TransactionType.income, category: 9, account: 7),
      e(type: TransactionType.transfer, account: 3, to: 5),
    ]);

    test('分類上次用的', () {
      expect(
        hints.suggestedAccount(
          type: TransactionType.expense,
          categoryId: 5,
          usable: {1, 2, 3, 4},
        ),
        4,
      );
    });

    test('分類沒用過：這種類型上次用的', () {
      expect(
        hints.suggestedAccount(
          type: TransactionType.expense,
          categoryId: 8,
          usable: {1, 2, 3, 4},
        ),
        2,
      );
      expect(
        hints.suggestedAccount(type: TransactionType.income, usable: {7}),
        7,
      );
      expect(hints.lastTransferTo, 5);
    });

    test('封存的帳戶不建議', () {
      expect(
        hints.suggestedAccount(
          type: TransactionType.expense,
          categoryId: 5,
          usable: {1, 2},
        ),
        2,
      );
      expect(
        hints.suggestedAccount(
          type: TransactionType.expense,
          categoryId: 5,
          usable: {1},
        ),
        isNull,
      );
    });
  });

  group('備註建議', () {
    final hints = FormHints.fromRecent([
      e(category: 1, note: '便利商店'), // 最近
      e(category: 1, note: '便當'),
      e(category: 1, note: '便當'),
      e(category: 1, note: '早餐店'),
      e(category: 2, note: '全聯'),
      e(category: 3, note: '全聯'),
      e(category: 1, note: '  '),
    ]);

    test('打字時：這個分類裡有那個字的，用得多的在前', () {
      expect(hints.noteSuggestions(categoryId: 1, typed: '便'), ['便當', '便利商店']);
    });

    test('沒打字時：這個分類最常用的', () {
      expect(hints.noteSuggestions(categoryId: 1), ['便當', '便利商店', '早餐店']);
    });

    test('和打的一樣的不列出', () {
      expect(hints.noteSuggestions(categoryId: 1, typed: '便當'), isEmpty);
    });

    test('這個分類沒有，就找全部的', () {
      expect(hints.noteSuggestions(categoryId: 1, typed: '全'), ['全聯']);
      expect(hints.noteSuggestions(categoryId: 9), isEmpty);
    });
  });
}
