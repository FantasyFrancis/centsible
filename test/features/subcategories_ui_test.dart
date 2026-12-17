import 'package:centsible/data/daos/transactions_dao.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/categories/subcategories_page.dart';
import 'package:centsible/features/records/transaction_form_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  Future<Category> category(WidgetTester tester, String name) =>
      runDb(tester, () async {
        for (final type in CategoryType.values) {
          final list = await db.categoriesDao
              .watchByType(type, includeHidden: true)
              .first;
          for (final c in list) {
            if (c.name == name) return c;
          }
        }
        throw StateError(name);
      });

  Future<List<Subcategory>> subsOf(WidgetTester tester, String name) async {
    final id = (await category(tester, name)).id;
    return runDb(
      tester,
      () async => (await db.subcategoriesDao.watchAllGrouped().first)[id] ?? [],
    );
  }

  Future<List<TransactionDetails>> allEntries(WidgetTester tester) =>
      runDb(tester, () => db.transactionsDao.allDetails());

  Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
  bool isSelected(WidgetTester tester, String label) =>
      tester.widget<ChoiceChip>(chip(label)).selected;

  Future<void> openNewForm(WidgetTester tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.byTooltip('新增紀錄'));
    await tester.tap(find.byTooltip('新增紀錄'));
    await pumpUntilFound(tester, chip('午餐'));
    await pumpUntilSettled(tester);
  }

  Future<void> save(WidgetTester tester) async {
    await scrollToAndTap(
      tester,
      find.text('儲存'),
      page: find.byType(TransactionFormPage),
    );
    await pumpUntilGone(tester, find.byType(TransactionFormPage));
    await pumpUntilSettled(tester);
  }

  group('記帳表單', () {
    testWidgets('選子分類存檔，列表顯示「飲食・午餐」', (tester) async {
      await openNewForm(tester);
      // 預設選第一個分類（飲食），子分類預設不指定。
      expect(isCategorySelected(tester, '飲食'), isTrue);
      expect(isSelected(tester, '午餐'), isFalse);

      await tester.enterText(find.byKey(const Key('amount')), '150');
      await tapVisible(tester, chip('午餐'));
      await tester.pump();
      expect(isSelected(tester, '午餐'), isTrue);
      await save(tester);

      expect(find.text('飲食・午餐'), findsOneWidget);
      expect((await allEntries(tester)).single.subcategory?.name, '午餐');
    });

    testWidgets('不選子分類也可以存；再點一次已選的子分類會取消', (tester) async {
      await openNewForm(tester);
      await tester.enterText(find.byKey(const Key('amount')), '80');
      await tapVisible(tester, chip('飲料'));
      await tester.pump();
      await tapVisible(tester, chip('飲料'));
      await tester.pump();
      expect(isSelected(tester, '飲料'), isFalse);
      await save(tester);

      expect((await allEntries(tester)).single.subcategory, isNull);
      expect(find.widgetWithText(ListTile, '飲食'), findsOneWidget);
    });

    testWidgets('換主分類時，子分類跟著換，選過的子分類清掉', (tester) async {
      await openNewForm(tester);
      await tapVisible(tester, chip('午餐'));
      await tester.pump();
      await tapVisible(tester, categoryButton('交通'));
      await pumpUntilFound(tester, chip('加油費'));
      expect(chip('午餐'), findsNothing);

      await tapVisible(tester, categoryButton('飲食'));
      await pumpUntilFound(tester, chip('午餐'));
      expect(isSelected(tester, '午餐'), isFalse);
    });

    testWidgets('記帳時新增子分類，新增後自動選取；重複的名稱顯示錯誤', (tester) async {
      await openNewForm(tester);
      await tester.ensureVisible(find.byTooltip('新增子分類'));
      await tester.tap(find.byTooltip('新增子分類'));
      await pumpUntilFound(tester, find.byKey(const Key('subcategory-name')));
      await pumpUntilSettled(tester);

      await tester.enterText(find.byKey(const Key('subcategory-name')), '午餐');
      await tester.tap(find.widgetWithText(TextButton, '儲存'));
      await pumpUntilFound(tester, find.text('這個分類底下已經有「午餐」'));

      await tester.enterText(find.byKey(const Key('subcategory-name')), '下午茶');
      await tester.tap(find.widgetWithText(TextButton, '儲存'));
      await pumpUntilFound(tester, chip('下午茶'));
      await pumpUntilSettled(tester);
      expect(isSelected(tester, '下午茶'), isTrue);
      expect((await subsOf(tester, '飲食')).last.name, '下午茶');
    });

    testWidgets('編輯有子分類的紀錄：子分類維持選取，可以改成別的', (tester) async {
      final food = await category(tester, '飲食');
      final subs = await subsOf(tester, '飲食');
      await runDb(
        tester,
        () => db.transactionsDao.addExpense(
          amount: 200,
          accountId: 1,
          categoryId: food.id,
          subcategoryId: subs.firstWhere((s) => s.name == '晚餐').id,
          date: testToday,
        ),
      );
      await pumpApp(tester, db);
      await pumpUntilFound(tester, find.text('飲食・晚餐'));
      await tester.tap(find.text('飲食・晚餐'));
      await pumpUntilFound(tester, chip('晚餐'));
      await pumpUntilSettled(tester);
      expect(isSelected(tester, '晚餐'), isTrue);

      await tapVisible(tester, chip('宵夜'));
      await tester.pump();
      await save(tester);
      expect(find.text('飲食・宵夜'), findsOneWidget);
    });

    testWidgets('隱藏的子分類不會出現在記帳表單', (tester) async {
      final lunch = (await subsOf(
        tester,
        '飲食',
      )).firstWhere((s) => s.name == '午餐');
      await runDb(tester, () => db.subcategoriesDao.setHidden(lunch.id, true));
      await pumpApp(tester, db);
      await pumpUntilFound(tester, find.byTooltip('新增紀錄'));
      await tester.tap(find.byTooltip('新增紀錄'));
      await pumpUntilFound(tester, chip('晚餐'));
      expect(chip('午餐'), findsNothing);
    });
  });

  group('子分類管理', () {
    Future<void> openSubcategories(WidgetTester tester, String name) async {
      await pumpApp(tester, db);
      await pumpUntilFound(tester, find.byTooltip('分類管理'));
      await tester.tap(find.byTooltip('分類管理'));
      await pumpUntilFound(tester, find.widgetWithText(ListTile, name));
      await pumpUntilSettled(tester);
      await tester.tap(find.widgetWithText(ListTile, name));
      await pumpUntilFound(
        tester,
        find.byKey(const Key('subcategories-entry')),
      );
      await pumpUntilSettled(tester);
      await tester.tap(find.byKey(const Key('subcategories-entry')));
      await pumpUntilFound(tester, find.byType(SubcategoriesPage));
      await pumpUntilSettled(tester);
    }

    Future<void> chooseAction(
      WidgetTester tester,
      String sub,
      String action,
    ) async {
      await tester.tap(find.widgetWithText(ListTile, sub));
      await pumpUntilFound(tester, find.widgetWithText(ListTile, action));
      await pumpUntilSettled(tester);
      await tester.tap(find.widgetWithText(ListTile, action));
      await pumpUntilSettled(tester);
    }

    testWidgets('分類清單顯示子分類數量，編輯頁有子分類入口', (tester) async {
      await pumpApp(tester, db);
      await pumpUntilFound(tester, find.byTooltip('分類管理'));
      await tester.tap(find.byTooltip('分類管理'));
      await pumpUntilFound(tester, find.text('7 個子分類'));
      await tester.tap(find.widgetWithText(ListTile, '電信'));
      await pumpUntilFound(tester, find.text('2 個'));
    });

    testWidgets('新增、改名', (tester) async {
      await openSubcategories(tester, '電信');
      expect(find.text('電信的子分類'), findsOneWidget);

      await tester.tap(find.byTooltip('新增子分類'));
      await pumpUntilFound(tester, find.byKey(const Key('subcategory-name')));
      await tester.enterText(find.byKey(const Key('subcategory-name')), '網路費');
      await tester.tap(find.widgetWithText(TextButton, '儲存'));
      await pumpUntilFound(tester, find.widgetWithText(ListTile, '網路費'));
      expect(find.text('已新增子分類'), findsOneWidget);

      await chooseAction(tester, '網路費', '改名');
      await pumpUntilFound(tester, find.text('修改子分類名稱'));
      await tester.enterText(find.byKey(const Key('subcategory-name')), '寬頻');
      await tester.tap(find.widgetWithText(TextButton, '儲存'));
      await pumpUntilFound(tester, find.widgetWithText(ListTile, '寬頻'));
      expect((await subsOf(tester, '電信')).map((s) => s.name), [
        '行動電話費',
        '訂閱費',
        '寬頻',
      ]);
    });

    testWidgets('隱藏後標示「已隱藏」，可以取消隱藏', (tester) async {
      await openSubcategories(tester, '電信');
      await chooseAction(tester, '訂閱費', '隱藏');
      await pumpUntilFound(tester, find.text('已隱藏'));
      expect((await subsOf(tester, '電信')).last.isHidden, isTrue);

      await chooseAction(tester, '訂閱費', '取消隱藏');
      await pumpUntilGone(tester, find.text('已隱藏'));
    });

    testWidgets('有紀錄的子分類不能刪除；沒有紀錄的可以', (tester) async {
      final phone = await category(tester, '電信');
      final subs = await subsOf(tester, '電信');
      await runDb(
        tester,
        () => db.transactionsDao.addExpense(
          amount: 499,
          accountId: 1,
          categoryId: phone.id,
          subcategoryId: subs.first.id,
          date: testToday,
        ),
      );
      await openSubcategories(tester, '電信');

      await chooseAction(tester, '行動電話費', '刪除');
      await pumpUntilFound(tester, find.text('刪除「行動電話費」？'));
      await tester.tap(find.widgetWithText(TextButton, '刪除'));
      await pumpUntilFound(tester, find.text('這個子分類已有紀錄，只能隱藏，不能刪除'));

      await chooseAction(tester, '訂閱費', '刪除');
      await pumpUntilFound(tester, find.text('刪除「訂閱費」？'));
      await tester.tap(find.widgetWithText(TextButton, '刪除'));
      await pumpUntilGone(tester, find.widgetWithText(ListTile, '訂閱費'));
      expect((await subsOf(tester, '電信')).map((s) => s.name), ['行動電話費']);
    });

    testWidgets('拖拉排序', (tester) async {
      await openSubcategories(tester, '電信');
      final handle = find.descendant(
        of: find.widgetWithText(ListTile, '訂閱費'),
        matching: find.byIcon(Icons.drag_handle),
      );
      final target = tester.getCenter(find.widgetWithText(ListTile, '行動電話費'));
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      final distance = target.dy - tester.getCenter(handle).dy - 20;
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, distance / 10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await pumpUntilSettled(tester);
      await pumpUntil(tester, () => true, description: '讓資料庫寫入完成');
      expect((await subsOf(tester, '電信')).map((s) => s.name), ['訂閱費', '行動電話費']);
    });
  });
}
