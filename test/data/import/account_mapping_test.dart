// 階段 16：匯入時把截圖上的帳號對應到自己的帳戶。
import 'package:centsible/data/database.dart';
import 'package:centsible/data/import/ai_prompt.dart';
import 'package:centsible/data/import/import_parser.dart';
import 'package:centsible/data/import/import_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 2);
  const header = '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註';
  late AppDatabase db;
  late ImportService service;
  late int salary;
  late int spare;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    service = ImportService(db);
    salary = await db.accountsDao.createAccount(
      name: '薪轉戶',
      type: AccountType.bank,
    );
    spare = await db.accountsDao.createAccount(
      name: '備用戶',
      type: AccountType.bank,
    );
  });
  tearDown(() => db.close());

  ParsedImport pasted(List<String> lines) =>
      parsePastedImport([header, ...lines].join('\n'), today: today);

  AccountAlias alias(int id, String text, int? accountId) =>
      AccountAlias(id: id, alias: text, accountId: accountId);

  group('matchAlias', () {
    final ids = {1, 2};

    test('完全相同（忽略空白、大小寫）', () {
      final m = matchAlias('822 - ****1234', [
        alias(1, '822-****1234', 2),
      ], ids);
      expect(m?.target, const AccountTarget.existing(2));
      expect(m?.reason, MatchReason.remembered);
    });

    test('記住的「不是我的帳戶」', () {
      final m = matchAlias('房東 700-5566', [alias(1, '房東 700-5566', null)], ids);
      expect(m?.target, AccountTarget.notMine);
    });

    test('帳號末碼：名稱裡的數字以末碼結尾', () {
      final aliases = [alias(1, '1234', 1), alias(2, '9876', 2)];
      expect(
        matchAlias('822-****1234', aliases, ids)?.target,
        const AccountTarget.existing(1),
      );
      expect(
        matchAlias('轉入 013-xxxx-9876', aliases, ids)?.reason,
        MatchReason.accountNumber,
      );
      expect(matchAlias('822-****5555', aliases, ids), isNull);
    });

    test('兩個帳戶都對得上、末碼太短、帳戶已刪除：不自動對應', () {
      expect(
        matchAlias('****1234', [alias(1, '1234', 1), alias(2, '234', 2)], ids),
        isNull,
      );
      expect(matchAlias('****12', [alias(1, '12', 1)], ids), isNull);
      expect(matchAlias('****1234', [alias(1, '1234', 9)], ids), isNull);
    });

    test('「不是我的帳戶」不用末碼比對', () {
      expect(matchAlias('****1234', [alias(1, '1234', null)], ids), isNull);
    });
  });

  group('預覽', () {
    test('不認識的帳戶名稱列出來；預設新建，可以改成併入現有的帳戶', () async {
      final parsed = pasted([
        '2026-11-20,轉帳,,,薪轉戶,822-****1234,3000,',
        '2026-11-21,支出,飲食,,薪轉戶,,120,午餐',
      ]);
      var preview = await service.preview(parsed);
      expect(
        [for (final u in preview.unknownAccounts) u.name],
        ['822-****1234'],
      );
      expect(preview.mapping['822-****1234'], AccountTarget.newAccount);
      expect(preview.accounts.map((a) => a.name), contains('822-****1234'));

      preview = await service.preview(
        parsed,
        mapping: {'822-****1234': AccountTarget.existing(spare)},
      );
      final transfer = preview.entries.first;
      expect((transfer.account, transfer.toAccount), ('薪轉戶', '備用戶'));
      expect(transfer.key, parsed.entries.first.key, reason: '指紋不變');
      expect(
        preview.accounts.map((a) => a.name),
        isNot(contains('822-****1234')),
      );
      expect(preview.unknownAccounts, hasLength(1), reason: '對應過的照樣列出來，可以改');
    });

    test('不是我的帳戶：轉出記成支出、轉入記成收入，備註寫上對方', () async {
      final parsed = pasted([
        '2026-11-20,轉帳,,,薪轉戶,房東 700-5566,15000,房租',
        '2026-11-25,轉帳,,,朋友 012-3344,薪轉戶,500,',
      ]);
      final preview = await service.preview(
        parsed,
        mapping: {
          '房東 700-5566': AccountTarget.notMine,
          '朋友 012-3344': AccountTarget.notMine,
        },
      );
      final [rent, back] = preview.entries;
      expect(rent.type, TransactionType.expense);
      expect(rent.account, '薪轉戶');
      expect(rent.toAccount, isNull);
      expect(rent.category, '其他雜項');
      expect(rent.note, '房租（對方：房東 700-5566）');
      expect(back.type, TransactionType.income);
      expect(back.account, '薪轉戶');
      expect(back.category, '意外收入');
      expect(back.note, '對方：朋友 012-3344');
      expect(preview.accounts.map((a) => a.name), ['薪轉戶']);
    });

    test('支出、收入用到的名稱不能選「不是我的帳戶」（會改回新建）', () async {
      final parsed = pasted(['2026-11-21,支出,飲食,,某張卡,,120,']);
      final preview = await service.preview(
        parsed,
        mapping: {'某張卡': AccountTarget.notMine},
      );
      expect(preview.unknownAccounts.single.canBeNotMine, isFalse);
      expect(preview.mapping['某張卡'], AccountTarget.newAccount);
      expect(preview.entries.single.account, '某張卡');
    });

    test('兩邊對應到同一個帳戶、兩邊都不是我的：不匯入', () async {
      final parsed = pasted([
        '2026-11-20,轉帳,,,薪轉戶,822-****1234,3000,',
        '2026-11-21,轉帳,,,甲 111,乙 222,100,',
      ]);
      final preview = await service.preview(
        parsed,
        mapping: {
          '822-****1234': AccountTarget.existing(salary),
          '甲 111': AccountTarget.notMine,
          '乙 222': AccountTarget.notMine,
        },
      );
      expect(preview.entries, isEmpty);
      expect(preview.skippedByMapping, 2);
    });

    test('帳戶填的末碼自動對應', () async {
      await db.accountAliasesDao.setForAccount(spare, ['1234']);
      final preview = await service.preview(
        pasted(['2026-11-20,轉帳,,,薪轉戶,822-****1234,3000,']),
      );
      expect(preview.mapping['822-****1234'], AccountTarget.existing(spare));
      expect(
        preview.unknownAccounts.single.match?.reason,
        MatchReason.accountNumber,
      );
      expect(preview.entries.single.toAccount, '備用戶');
    });
  });

  group('匯入', () {
    test('記住選擇，下次自動對應；撤銷匯入也不會忘記', () async {
      final parsed = pasted([
        '2026-11-20,轉帳,,,薪轉戶,822-****1234,3000,',
        '2026-11-20,轉帳,,,薪轉戶,房東 700-5566,15000,房租',
      ]);
      final preview = await service.preview(
        parsed,
        mapping: {
          '822-****1234': AccountTarget.existing(spare),
          '房東 700-5566': AccountTarget.notMine,
        },
      );
      final result = await service.run(
        preview,
        fileName: '截圖',
        now: DateTime(2026, 12, 2),
      );
      final balances = {
        for (final b in await db.accountsDao.watchBalances().first)
          b.account.name: b.balance,
      };
      expect(balances['薪轉戶'], -18000);
      expect(balances['備用戶'], 3000);
      expect(await db.accountAliasesDao.forAccount(spare), ['822-****1234']);

      await service.undo(result.batchId);
      final again = await service.preview(
        pasted(['2026-11-28,轉帳,,,薪轉戶,822-****1234,500,']),
      );
      expect(again.mapping['822-****1234'], AccountTarget.existing(spare));
      expect(
        again.unknownAccounts.single.match?.reason,
        MatchReason.remembered,
      );
      final rent = await service.preview(
        pasted(['2026-12-20,轉帳,,,薪轉戶,房東 700-5566,15000,房租']),
      );
      expect(rent.entries.single.type, TransactionType.expense);
    });

    test('兩家銀行的截圖都有同一筆轉帳：後匯入的那筆標成可能已經記過', () async {
      // A 銀行的截圖：轉出到備用戶。
      final first = await service.preview(
        pasted(['2026-11-20,轉帳,,,薪轉戶,備用戶,3000,']),
      );
      await service.run(first, fileName: 'A', now: DateTime(2026, 12, 2));
      // B 銀行（備用戶）的截圖：從 822-****1234（薪轉戶）轉進來。
      await db.accountAliasesDao.setForAccount(salary, ['1234']);
      final second = await service.preview(
        pasted(['2026-11-20,轉帳,,,822-****1234,備用戶,3000,']),
      );
      expect(second.entries.single.account, '薪轉戶');
      expect(second.possibleMatches.keys, [second.entries.single.key]);
    });
  });

  group('AI 指令', () {
    AiPromptInput input({Map<String, List<String>> ids = const {}}) =>
        AiPromptInput(
          account: '薪轉戶',
          otherAccounts: const ['現金', '薪轉戶', '備用戶'],
          accountIdentifiers: ids,
          expenseCategories: const [],
          incomeCategories: const [],
          subcategories: const {},
          today: today,
        );

    test('帳戶附上帳號末碼；轉進來的也寫成轉帳', () {
      final prompt = buildAiPrompt(
        input(
          ids: {
            '備用戶': ['1234'],
            '薪轉戶': ['5678', '主帳戶'],
          },
        ),
      );
      expect(prompt, contains('這批截圖是「薪轉戶」（帳號末碼或識別文字：5678、主帳戶）的明細'));
      expect(prompt, contains('- 備用戶（帳號末碼或識別文字：1234）'));
      expect(prompt, contains('- 現金\n'));
      expect(prompt, contains('從我自己的其他帳戶轉進來'));
      expect(prompt, contains('照截圖寫帳號或戶名'));
    });

    test('沒有其他帳戶時也可以寫轉帳（帳號照抄，匯入時再對應）', () {
      final prompt = buildAiPrompt(
        AiPromptInput(
          account: '薪轉戶',
          otherAccounts: const ['薪轉戶'],
          expenseCategories: const [],
          incomeCategories: const [],
          subcategories: const {},
          today: today,
        ),
      );
      expect(prompt, isNot(contains('不要寫轉帳')));
      expect(prompt, isNot(contains('【我的其他帳戶】')));
      expect(prompt, contains('照截圖寫帳號或戶名'));
    });
  });
}
