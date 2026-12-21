import 'dart:math';

import 'package:centsible/data/database.dart';
import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/features/records/records_summary.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late int food, transport, salary;
  const cash = 1, bank = 2;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    Future<int> category(String name, CategoryType type) async {
      final list = await db.categoriesDao.watchByType(type).first;
      return list.firstWhere((c) => c.name == name).id;
    }

    food = await category('飲食', CategoryType.expense);
    transport = await category('交通', CategoryType.expense);
    salary = await category('主動收入', CategoryType.income);
  });
  tearDown(() => db.close());

  Future<SearchResult> search(RecordSearch s, {int limit = 1000}) =>
      db.transactionsDao.search(s, limit: limit);

  Future<List<String>> notes(RecordSearch s) async =>
      (await search(s)).items.map((d) => d.entry.note).toList();

  Future<int> expense(
    int amount,
    String date, {
    String note = '',
    int? category,
    int? subcategory,
    int account = cash,
  }) => db.transactionsDao.addExpense(
    amount: amount,
    accountId: account,
    categoryId: category ?? food,
    subcategoryId: subcategory,
    date: DateTime.parse(date),
    note: note,
  );

  group('備註關鍵字', () {
    setUp(() async {
      await expense(150, '2026-12-01', note: '星巴克 拿鐵');
      await expense(60, '2026-12-02', note: '全聯 牛奶');
      await expense(90, '2026-12-03', note: 'Starbucks 美式');
      await expense(30, '2026-12-04', note: '打折 100%');
      await expense(40, '2026-12-05', note: 'a_b');
      await expense(50, '2026-12-06', note: 'axb');
    });

    test('只比對備註，不比對分類、帳戶名稱', () async {
      expect(await notes(const RecordSearch(keyword: '星巴克')), ['星巴克 拿鐵']);
      // 分類是「飲食」、帳戶是「現金」，但備註裡沒有。
      expect(await notes(const RecordSearch(keyword: '飲食')), isEmpty);
      expect(await notes(const RecordSearch(keyword: '現金')), isEmpty);
    });

    test('空白隔開的詞都要出現，順序不拘', () async {
      expect(await notes(const RecordSearch(keyword: '拿鐵  星巴克')), ['星巴克 拿鐵']);
      expect(await notes(const RecordSearch(keyword: '星巴克 牛奶')), isEmpty);
    });

    test('英文不分大小寫', () async {
      expect(await notes(const RecordSearch(keyword: 'starBUCKS')), [
        'Starbucks 美式',
      ]);
    });

    test('% 和 _ 照字面比對，不當萬用字元', () async {
      expect(await notes(const RecordSearch(keyword: '%')), ['打折 100%']);
      expect(await notes(const RecordSearch(keyword: 'a_b')), ['a_b']);
    });
  });

  group('篩選', () {
    late int usd;
    late int lunch;

    setUp(() async {
      usd = await db.accountsDao.createAccount(
        name: '美金帳戶',
        currency: 'USD',
        exchangeRate: 31.5,
      );
      final subs = await db.subcategoriesDao.watchAllGrouped().first;
      lunch = subs[food]!.first.id;
      await expense(100, '2026-11-30', note: '十一月');
      await expense(200, '2026-12-01', note: '午餐', subcategory: lunch);
      await expense(1000, '2026-12-15', note: '車票', category: transport);
      // US$12.50 = 1250 分，換成台幣 393.75 → 394。
      await expense(1250, '2026-12-20', note: '外幣', account: usd);
      await db.transactionsDao.addIncome(
        amount: 50000,
        accountId: bank,
        categoryId: salary,
        date: DateTime(2026, 12, 5),
        note: '薪水',
      );
      await db.transactionsDao.addTransfer(
        amount: 3000,
        fromAccountId: bank,
        toAccountId: cash,
        date: DateTime(2026, 12, 6),
        note: '領錢',
      );
    });

    test('日期範圍兩端都包含', () async {
      expect(
        await notes(const RecordSearch(from: '2026-12-01', to: '2026-12-15')),
        ['車票', '領錢', '薪水', '午餐'],
      );
    });

    test('類型可以複選', () async {
      expect(
        await notes(
          const RecordSearch(
            types: {TransactionType.income, TransactionType.transfer},
          ),
        ),
        ['領錢', '薪水'],
      );
    });

    test('帳戶：轉帳的轉入帳戶符合也算', () async {
      expect(await notes(const RecordSearch(accountIds: {cash})), [
        '車票',
        '領錢',
        '午餐',
        '十一月',
      ]);
      expect(await notes(RecordSearch(accountIds: {usd})), ['外幣']);
    });

    test('分類包含子分類；選了分類就沒有轉帳', () async {
      expect(await notes(RecordSearch(categoryIds: {food})), [
        '外幣',
        '午餐',
        '十一月',
      ]);
      expect(await notes(RecordSearch(categoryIds: {food, transport})), [
        '外幣',
        '車票',
        '午餐',
        '十一月',
      ]);
    });

    test('子分類：只找那個子分類；和主分類是「或」', () async {
      expect(await notes(RecordSearch(subcategoryIds: {lunch})), ['午餐']);
      expect(
        await notes(
          RecordSearch(categoryIds: {transport}, subcategoryIds: {lunch}),
        ),
        ['車票', '午餐'],
      );
    });

    test('沒有子分類：只找那個主分類裡沒填子分類的', () async {
      expect(await notes(RecordSearch(bareCategoryIds: {food})), ['外幣', '十一月']);
      expect(
        await notes(
          RecordSearch(bareCategoryIds: {transport}, subcategoryIds: {lunch}),
        ),
        ['車票', '午餐'],
      );
    });

    test('金額範圍用台幣比較，外幣照匯率換算', () async {
      expect(await notes(const RecordSearch(minAmount: 300, maxAmount: 1000)), [
        '外幣',
        '車票',
      ]);
      expect(await notes(const RecordSearch(minAmount: 395)), [
        '車票',
        '領錢',
        '薪水',
      ]);
      expect(await notes(const RecordSearch(maxAmount: 394)), [
        '外幣',
        '午餐',
        '十一月',
      ]);
    });

    test('條件全部都要符合', () async {
      expect(
        await notes(
          RecordSearch(
            keyword: '午',
            categoryIds: {food},
            from: '2026-12-01',
            maxAmount: 200,
          ),
        ),
        ['午餐'],
      );
    });

    test('筆數含轉帳；收入、支出合計（台幣）不算轉帳', () async {
      final result = await search(const RecordSearch());
      expect(result.count, 6);
      expect(result.income, 50000);
      expect(result.expense, 100 + 200 + 1000 + 394);
      expect(result.hasMore, isFalse);
    });
  });

  test('外幣合計和一筆一筆換算再加總（Totals.of）完全相同', () async {
    final usd = await db.accountsDao.createAccount(
      name: '美金帳戶',
      currency: 'USD',
      exchangeRate: 31.37,
    );
    final random = Random(7);
    for (var i = 0; i < 300; i++) {
      await expense(
        1 + random.nextInt(5000),
        '2026-12-${(1 + i % 28).toString().padLeft(2, '0')}',
        account: i.isEven ? usd : cash,
      );
    }
    final result = await search(const RecordSearch());
    final all = await db.transactionsDao.allDetails();
    expect(result.expense, Totals.of(all).expense);
  });

  group('分批載入', () {
    setUp(() async {
      // 12/1～12/10，每天 3 筆，共 30 筆。
      for (var day = 1; day <= 10; day++) {
        for (var i = 0; i < 3; i++) {
          await expense(10, '2026-12-${day.toString().padLeft(2, '0')}');
        }
      }
    });

    test('載到第 limit 筆的那一天為止，最後一天是完整的', () async {
      // 第 4 筆是 12/9 的第一筆 → 12/10、12/9 兩天全部載入。
      final result = await search(const RecordSearch(), limit: 4);
      expect(result.items, hasLength(6));
      expect(result.items.last.entry.occurredOn, '2026-12-09');
      expect(result.count, 30);
      expect(result.expense, 300);
      expect(result.hasMore, isTrue);
    });

    test('剛好在一天的最後一筆時不多載', () async {
      final result = await search(const RecordSearch(), limit: 3);
      expect(result.items, hasLength(3));
    });

    test('limit 比筆數多就全部載入', () async {
      final result = await search(const RecordSearch(), limit: 200);
      expect(result.items, hasLength(30));
      expect(result.hasMore, isFalse);
    });
  });

  test('watchSearch：改了紀錄就重新搜尋', () async {
    final id = await expense(100, '2026-12-01', note: '早餐');
    final stream = db.transactionsDao.watchSearch(
      const RecordSearch(keyword: '早餐'),
      limit: 200,
    );
    final results = <SearchResult>[];
    final sub = stream.listen(results.add);
    await pumpEventQueue();
    expect(results.last.count, 1);

    await db.transactionsDao.updateEntry(
      id,
      const TransactionsCompanion(note: Value('午餐')),
    );
    await pumpEventQueue();
    expect(results.last.count, 0);
    await sub.cancel();
  });

  test('五萬筆紀錄的搜尋速度', () async {
    final categories = await db.categoriesDao
        .watchByType(CategoryType.expense)
        .first;
    const words = ['星巴克', '午餐便當', '全聯', '捷運', '房租', '7-11 咖啡', '', '加油'];
    final subs = await db.subcategoriesDao.watchAllGrouped().first;
    final random = Random(1);
    await db.batch((b) {
      for (var i = 0; i < 50000; i++) {
        final day = DateTime(2020).add(Duration(days: random.nextInt(2500)));
        final category = categories[random.nextInt(categories.length)];
        b.insert(
          db.transactions,
          TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: 1 + random.nextInt(3000),
            accountId: 1 + random.nextInt(2),
            categoryId: Value(category.id),
            subcategoryId: Value(
              (subs[category.id]?.isEmpty ?? true) || random.nextBool()
                  ? null
                  : subs[category.id]![random.nextInt(
                          subs[category.id]!.length,
                        )]
                        .id,
            ),
            occurredOn:
                '${day.year}-${day.month.toString().padLeft(2, '0')}-'
                '${day.day.toString().padLeft(2, '0')}',
            note: Value(words[random.nextInt(words.length)]),
          ),
        );
      }
    });

    Future<int> time(RecordSearch s) async {
      await search(s, limit: TransactionsDao.searchPageSize); // 暖身
      final watch = Stopwatch()..start();
      const runs = 5;
      for (var i = 0; i < runs; i++) {
        await search(s, limit: TransactionsDao.searchPageSize);
      }
      return watch.elapsedMilliseconds ~/ runs;
    }

    final cases = {
      '備註「咖啡」': const RecordSearch(keyword: '咖啡'),
      '只篩支出（五萬筆全部符合）': const RecordSearch(types: {TransactionType.expense}),
      '金額 1000 以上＋某段日期': const RecordSearch(
        minAmount: 1000,
        from: '2022-01-01',
        to: '2023-12-31',
      ),
      '一個子分類＋另一個主分類': RecordSearch(
        categoryIds: {categories.last.id},
        subcategoryIds: {subs[categories.first.id]!.first.id},
      ),
      '某個主分類沒有子分類的': RecordSearch(bareCategoryIds: {categories.first.id}),
    };
    for (final entry in cases.entries) {
      final ms = await time(entry.value);
      // ignore: avoid_print
      print('${entry.key}：$ms 毫秒');
      // 桌機實測都在 50 毫秒內；手機慢幾倍也還在半秒內。門檻放寬，避免測試機忙的時候誤判。
      expect(ms, lessThan(300), reason: entry.key);
    }
  });
}
