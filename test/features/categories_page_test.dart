import 'package:centsible/data/database.dart';
import 'package:centsible/features/categories/category_form_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  Future<List<String>> namesInDb(WidgetTester tester, CategoryType type) async {
    final list = await runDb(
      tester,
      () => db.categoriesDao.watchByType(type, includeHidden: true).first,
    );
    return [for (final c in list) c.name];
  }

  /// 從明細頁右上角打開分類管理。
  Future<void> openCategoriesPage(WidgetTester tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.byTooltip('分類管理'));
    await tester.tap(find.byTooltip('分類管理'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, '飲食'));
    await pumpUntilSettled(tester);
  }

  Future<void> openEditForm(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(ListTile, name));
    await pumpUntilFound(tester, find.byKey(const Key('category-name')));
    await pumpUntilSettled(tester);
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    // 表單下方的按鈕可能還在畫面外、尚未建立（ListView 只建立看得到的部分），
    // 所以用捲動的方式找，不能直接 ensureVisible。
    await tester.scrollUntilVisible(
      find.text(label),
      200,
      scrollable: find
          .descendant(
            of: find.byType(CategoryFormPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await pumpUntilSettled(tester);
    await tester.tap(find.text(label));
  }

  Future<void> waitFormClosed(WidgetTester tester) async {
    await pumpUntilGone(tester, find.byType(CategoryFormPage));
    await pumpUntilSettled(tester);
  }

  testWidgets('支出、收入兩個分頁各自列出分類', (tester) async {
    await openCategoriesPage(tester);
    for (final name in ['飲食', '交通', '購物', '娛樂', '數位服務', '電信']) {
      expect(find.widgetWithText(ListTile, name), findsOneWidget);
    }

    await tester.tap(find.widgetWithText(Tab, '收入'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, '主動收入'));
    await pumpUntilSettled(tester);
    expect(find.widgetWithText(ListTile, '被動收入'), findsOneWidget);
  });

  testWidgets('新增分類：選圖示和顏色，出現在清單最後', (tester) async {
    await openCategoriesPage(tester);
    await tester.tap(find.byTooltip('新增分類'));
    await pumpUntilFound(tester, find.byKey(const Key('category-name')));
    await pumpUntilSettled(tester);
    expect(find.text('新增支出分類'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('category-name')), '寵物');
    await tester.tap(find.byKey(const ValueKey('icon-pets')));
    await tester.ensureVisible(
      find.byKey(const ValueKey('color-${0xFF8E24AA}')),
    );
    await tester.tap(find.byKey(const ValueKey('color-${0xFF8E24AA}'))); // 紫色
    await tester.pump();
    // 預覽跟著更新：輸入框本身一個、上方的預覽一個。
    expect(find.text('寵物'), findsNWidgets(2));
    await tapButton(tester, '儲存');

    await waitFormClosed(tester);
    expect(find.text('已新增分類'), findsOneWidget);
    expect((await namesInDb(tester, CategoryType.expense)).last, '寵物');
    final pets = (await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.expense).first,
    )).last;
    expect(pets.icon, 'pets');
    expect(pets.color, 0xFF8E24AA);
  });

  testWidgets('改名：清單顯示新名稱', (tester) async {
    await openCategoriesPage(tester);
    await openEditForm(tester, '飲食');
    expect(find.text('編輯支出分類'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('category-name')), '餐飲');
    await tapButton(tester, '儲存');

    await waitFormClosed(tester);
    expect(find.widgetWithText(ListTile, '餐飲'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '飲食'), findsNothing);
  });

  testWidgets('同類型名稱重複時顯示錯誤', (tester) async {
    await openCategoriesPage(tester);
    await openEditForm(tester, '飲食');
    await tester.enterText(find.byKey(const Key('category-name')), '交通');
    await tapButton(tester, '儲存');

    await pumpUntilFound(tester, find.text('已經有叫「交通」的分類'));
    expect(find.byType(CategoryFormPage), findsOneWidget);
  });

  testWidgets('隱藏分類：清單標示「已隱藏」，記帳表單不再出現', (tester) async {
    await openCategoriesPage(tester);
    await openEditForm(tester, '購物');
    await tapButton(tester, '隱藏分類');

    await waitFormClosed(tester);
    expect(find.text('已隱藏分類'), findsOneWidget);
    expect(find.text('已隱藏'), findsOneWidget);

    // 回到明細頁，打開新增表單，「購物」不在分類裡。
    await tester.tap(find.byType(BackButton));
    await pumpUntilSettled(tester);
    await tester.tap(find.byTooltip('新增紀錄'));
    await pumpUntilFound(tester, find.widgetWithText(ChoiceChip, '飲食'));
    expect(find.widgetWithText(ChoiceChip, '購物'), findsNothing);
  });

  testWidgets('有紀錄的分類不能刪除；沒有紀錄的可以', (tester) async {
    final food = (await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.expense).first,
    )).first.id;
    await runDb(
      tester,
      () => db.transactionsDao.addExpense(
        amount: 100,
        accountId: 1,
        categoryId: food,
        date: testToday,
      ),
    );
    await openCategoriesPage(tester);

    await openEditForm(tester, '飲食');
    await tester.tap(find.byTooltip('刪除分類'));
    await pumpUntilFound(tester, find.text('刪除「飲食」？'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(TextButton, '刪除'));
    await pumpUntilFound(tester, find.text('這個分類已有紀錄或預算，只能隱藏，不能刪除'));
    await tester.tap(find.byType(BackButton));
    await waitFormClosed(tester);

    await openEditForm(tester, '交通');
    await tester.tap(find.byTooltip('刪除分類'));
    await pumpUntilFound(tester, find.text('刪除「交通」？'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(TextButton, '刪除'));
    await waitFormClosed(tester);
    expect(find.text('已刪除分類'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '交通'), findsNothing);
  });

  testWidgets('拖拉把手把「購物」移到最上面', (tester) async {
    await openCategoriesPage(tester);
    final handle = find.descendant(
      of: find.widgetWithText(ListTile, '購物'),
      matching: find.byIcon(Icons.drag_handle),
    );
    final target = tester.getCenter(find.widgetWithText(ListTile, '飲食'));

    // 按住把手，分幾步往上移，讓清單有時間反應，最後放開。
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    final distance = target.dy - tester.getCenter(handle).dy - 20;
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await gesture.up();
    await pumpUntilSettled(tester);

    // 放開手指後，排序是非同步寫進資料庫的。條件直接給 true，
    // 只是借用 pumpUntil 的「在真實時間裡等一下」讓寫入完成，再去查資料庫。
    await pumpUntil(tester, () => true, description: '讓資料庫寫入完成');
    expect((await namesInDb(tester, CategoryType.expense)).take(3), [
      '購物',
      '飲食',
      '交通',
    ]);
  });

  testWidgets('記帳表單裡選的分類被隱藏後，自動改選第一個', (tester) async {
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.byTooltip('新增紀錄'));
    await tester.tap(find.byTooltip('新增紀錄'));
    await pumpUntilFound(tester, find.widgetWithText(ChoiceChip, '購物'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '購物'));
    await tester.pump();

    // 從表單的「管理」進入分類管理，隱藏「購物」。
    await tester.tap(find.text('管理'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, '購物'));
    await pumpUntilSettled(tester);
    await openEditForm(tester, '購物');
    await tapButton(tester, '隱藏分類');
    await waitFormClosed(tester);
    await tester.tap(find.byType(BackButton));
    await pumpUntilSettled(tester);

    expect(find.widgetWithText(ChoiceChip, '購物'), findsNothing);
    final food = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '飲食'),
    );
    expect(food.selected, isTrue);
  });
}
