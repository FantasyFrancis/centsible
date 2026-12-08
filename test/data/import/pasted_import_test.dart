// 階段 13：截圖匯入。AI 回覆的寬鬆解析、產生指令、「可能已經記過」。
import 'package:centsible/data/database.dart';
import 'package:centsible/data/import/ai_prompt.dart';
import 'package:centsible/data/import/import_parser.dart';
import 'package:centsible/data/import/import_service.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 2);
  const header = '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註';

  group('貼上的 AI 回覆', () {
    test('前後的說明文字、``` 框都略過；來源是截圖匯入', () {
      const reply =
          '好的，以下是整理好的 CSV：\n\n'
          '```csv\n'
          '$header\n'
          '2026-11-28,支出,飲食,午餐,乙銀信用卡,,120,好吃便當\n'
          '2026-11-29,收入,意外收入,,乙銀信用卡,,300,退款：某某商店\n'
          '```\n\n'
          '第 3 筆看不清楚，所以略過了。';
      final parsed = parsePastedImport(reply, today: today);
      expect(parsed.source, ImportSource.screenshot);
      expect(parsed.problems, isEmpty);
      expect([for (final e in parsed.entries) e.amount], [120, 300]);
      expect(parsed.entries.first.note, '好吃便當');
      expect(parsed.entries.last.type, TransactionType.income);
    });

    test('沒有 ``` 框：從標題列開始取，沒有逗號的說明行略過', () {
      const reply =
          '整理如下\n'
          '$header\r\n'
          '2026-11-28,支出,飲食,,現金,,80,\r\n'
          '\r\n'
          '以上共一筆。\r\n';
      final parsed = parsePastedImport(reply, today: today);
      expect(parsed.problems, isEmpty);
      expect(parsed.entries.single.amount, 80);
    });

    test('寬鬆的日期：沒有年份、民國年、中文、點；比今天晚就算去年', () {
      expect(parseLenientDate('11/28', today), '2026-11-28');
      expect(parseLenientDate('12/25', today), '2025-12-25');
      expect(parseLenientDate('12月2日', today), '2026-12-02');
      expect(parseLenientDate('115/11/05', today), '2026-11-05');
      expect(parseLenientDate('2026年3月4日', today), '2026-03-04');
      expect(parseLenientDate('2026.3.4', today), '2026-03-04');
      expect(parseLenientDate('２０２６／１１／０１', today), '2026-11-01');
      // 2/29：今年、去年都沒有就看不懂；去年是閏年就用去年
      expect(parseLenientDate('2/29', today), isNull);
      expect(parseLenientDate('2/29', DateTime(2025, 1, 10)), '2024-02-29');
      expect(parseLenientDate('2026-02-30', today), isNull);
      expect(parseLenientDate('昨天', today), isNull);
    });

    test('寬鬆的金額：NT\$、元、千分位、全形數字', () {
      final parsed = parsePastedImport(
        '$header\n'
        '11/1,支出,飲食,,現金,,"NT\$1,280",\n'
        '11/2,支出,飲食,,現金,,３５０元,\n'
        '11/3,支出,飲食,,現金,,\$ 99,\n',
        today: today,
      );
      expect(parsed.problems, isEmpty);
      expect([for (final e in parsed.entries) e.amount], [1280, 350, 99]);
    });

    test('一般的 CSV 檔案匯入不受影響：沒有年份的日期仍然不接受', () {
      final parsed = parseImportFile('$header\n11/1,支出,飲食,,現金,,100,\n');
      expect(parsed.source, ImportSource.xiaojizhang);
      expect(parsed.problems.single.reason, contains('日期'));
    });

    test('負數、看不懂的列：附上原因，其他列照常', () {
      final parsed = parsePastedImport(
        '$header\n'
        '11/1,支出,飲食,,現金,,-100,\n'
        '11/2,支出,飲食,,現金,,50,\n',
        today: today,
      );
      expect(parsed.entries.single.amount, 50);
      expect(parsed.problems.single.reason, contains('大於 0'));
    });

    test('找不到標題列、只有標題列', () {
      expect(
        () => parsePastedImport('抱歉，我看不到圖片。', today: today),
        throwsA(
          isA<ImportFormatException>().having(
            (e) => e.message,
            'message',
            contains('找不到標題列'),
          ),
        ),
      );
      expect(
        () => parsePastedImport('```\n$header\n```', today: today),
        throwsA(isA<ImportFormatException>()),
      );
    });
  });

  group('指令', () {
    Category cat(int id, String name, CategoryType type) => Category(
      id: id,
      name: name,
      type: type,
      icon: 'more_horiz',
      color: 0,
      sortOrder: id,
      isDefault: false,
      isHidden: false,
    );
    Subcategory sub(int id, int categoryId, String name) => Subcategory(
      id: id,
      categoryId: categoryId,
      name: name,
      sortOrder: id,
      isHidden: false,
    );

    final food = cat(1, '飲食', CategoryType.expense);
    final other = cat(2, '其他雜項', CategoryType.expense);
    final salary = cat(3, '主動收入', CategoryType.income);
    final extra = cat(4, '意外收入', CategoryType.income);

    test('附上帳戶、分類與子分類、今天的日期、退款和認不出的規則', () {
      final prompt = buildAiPrompt(
        AiPromptInput(
          account: '乙銀信用卡',
          otherAccounts: ['現金', '乙銀信用卡', '銀行'],
          expenseCategories: [food, other],
          incomeCategories: [salary, extra],
          subcategories: {
            1: [sub(1, 1, '午餐'), sub(2, 1, '飲料')],
          },
          today: today,
        ),
      );
      expect(prompt, contains(header));
      expect(prompt, contains('帳戶一律寫「乙銀信用卡」'));
      expect(prompt, contains('- 飲食：午餐、飲料'));
      expect(prompt, contains('- 其他雜項\n'));
      expect(prompt, contains('- 主動收入'));
      expect(prompt, contains('分類寫「其他雜項」'));
      expect(prompt, contains('分類寫「意外收入」'));
      expect(prompt, contains('今天（2026-12-02）'));
      expect(prompt, contains('用 2025 年'));
      // 其他帳戶不含這次選的帳戶
      expect(prompt, contains('【我的其他帳戶】\n- 現金\n- 銀行'));
    });

    test('沒有「其他雜項」「意外收入」時，用排在最後的分類', () {
      expect(fallbackExpenseCategory([food]), '飲食');
      expect(refundIncomeCategory([salary]), '主動收入');
      expect(fallbackExpenseCategory([]), '其他雜項');
      final prompt = buildAiPrompt(
        AiPromptInput(
          account: '現金',
          otherAccounts: ['現金'],
          expenseCategories: [food],
          incomeCategories: [salary],
          subcategories: const {},
          today: today,
        ),
      );
      expect(prompt, contains('對方照截圖寫帳號或戶名'));
      expect(prompt, isNot(contains('【我的其他帳戶】')));
    });
  });

  group('可能已經記過', () {
    late AppDatabase db;
    late ImportService service;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      service = ImportService(db);
    });
    tearDown(() => db.close());

    Future<int> categoryId(String name) async => (await (db.select(
      db.categories,
    )..where((c) => c.name.equals(name))).getSingle()).id;

    Future<ImportPreview> previewOf(String csv) =>
        service.preview(parsePastedImport(csv, today: today));

    test('同一天、同帳戶、同金額的現有紀錄；一筆只配對一筆；預設略過', () async {
      // 手動記過：11/28 現金午餐 120（一杯）
      await db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: await categoryId('飲食'),
        date: DateTime(2026, 11, 28),
        note: '便當',
      );
      final preview = await previewOf(
        '$header\n'
        '11/28,支出,飲食,午餐,現金,,120,好吃便當\n'
        '11/28,支出,飲食,午餐,現金,,120,好吃便當\n' // 同樣的第二筆：沒有可以配對的了
        '11/28,支出,飲食,,現金,,121,\n' // 金額不同
        '11/27,支出,飲食,,現金,,120,\n' // 日期不同
        '11/28,支出,飲食,,銀行,,120,\n' // 帳戶不同
        '11/28,支出,飲食,,新帳戶,,120,\n', // 還沒有這個帳戶
      );
      expect(preview.possibleMatches, hasLength(1));
      final match = preview.possibleMatches.values.single;
      expect(match.existing.note, '便當');
      expect(match.categoryName, '飲食');

      final skip = preview.possibleMatches.keys.toSet();
      final selected = ImportChoices(skipKeys: skip).selectedEntries(preview);
      expect(selected, hasLength(5));
      expect(selected.any((e) => skip.contains(e.key)), isFalse);
      // 勾回來：全部匯入
      expect(const ImportChoices().selectedEntries(preview), hasLength(6));
    });

    test('略過的紀錄不算進「完全相同的紀錄匯入幾筆」', () async {
      await db.transactionsDao.addExpense(
        amount: 50,
        accountId: 1,
        categoryId: await categoryId('飲食'),
        date: DateTime(2026, 11, 28),
      );
      final preview = await previewOf(
        '$header\n'
        '11/28,支出,飲食,,現金,,50,\n'
        '11/28,支出,飲食,,現金,,50,\n',
      );
      final key = preview.entries.first.contentKey;
      final choices = ImportChoices(
        skipKeys: preview.possibleMatches.keys.toSet(),
        duplicateKeep: {key: 1},
      );
      // 第一筆略過（已經記過）；第二筆是「要匯入 1 筆」裡的那一筆
      final selected = choices.selectedEntries(preview);
      expect(selected.single.key, preview.entries.last.key);
    });

    test('轉帳要同一個轉入帳戶；外幣帳戶用外幣金額比', () async {
      await db.transactionsDao.addTransfer(
        amount: 3000,
        fromAccountId: 2,
        toAccountId: 1,
        date: DateTime(2026, 11, 20),
      );
      final yen = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: '日圓',
              type: AccountType.cash,
              currency: const Value('JPY'),
              exchangeRate: const Value(0.2),
            ),
          );
      await db.transactionsDao.addExpense(
        amount: 150000, // ¥1,500（單位是「分」）
        accountId: yen,
        categoryId: await categoryId('飲食'),
        date: DateTime(2026, 11, 21),
      );
      final preview = await previewOf(
        '$header\n'
        '11/20,轉帳,,,銀行,現金,3000,提款\n'
        '11/20,轉帳,,,銀行,日圓,3000,\n'
        '11/21,支出,飲食,,日圓,,1500,拉麵\n',
      );
      expect(
        [
          for (final e in preview.entries)
            preview.possibleMatches.containsKey(e.key),
        ],
        [true, false, true],
      );
      expect(
        preview.possibleMatches[preview.entries.first.key]!.categoryName,
        isNull,
      );
    });

    test('只有截圖匯入會比對；一般的 CSV 檔案照舊', () async {
      await db.transactionsDao.addExpense(
        amount: 120,
        accountId: 1,
        categoryId: await categoryId('飲食'),
        date: DateTime(2026, 11, 28),
      );
      final preview = await service.preview(
        parseImportFile('$header\n2026-11-28,支出,飲食,,現金,,120,\n'),
      );
      expect(preview.possibleMatches, isEmpty);
    });

    test('匯入後，匯入紀錄標示為截圖匯入', () async {
      final preview = await previewOf('$header\n11/28,支出,飲食,,現金,,120,\n');
      await service.run(
        preview,
        fileName: '截圖：現金',
        now: DateTime(2026, 12, 2, 15),
      );
      final batch = (await service.watchBatches().first).single;
      expect(batch.source, ImportSource.screenshot);
      expect(batch.fileName, '截圖：現金');
      // 同一段回覆再貼一次：之前匯入過了
      final again = await previewOf('$header\n11/28,支出,飲食,,現金,,120,\n');
      expect(again.entries, isEmpty);
      expect(again.alreadyImported, 1);
    });
  });
}
