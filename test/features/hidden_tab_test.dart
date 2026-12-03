// 階段 14 效能：看不到的分頁暫停監聽資料，切回來時讀最新的。
import 'package:centsible/data/database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';

/// 數「讀出全部紀錄」的查詢跑了幾次（有 join 轉入帳戶、沒有 WHERE 的那個）。
class _AllDetailsCounter extends QueryInterceptor {
  int count = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.contains('to_account') && !statement.contains('WHERE')) {
      count++;
    }
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  testWidgets('離開統計後記帳，不會在背景重讀全部紀錄；切回統計時看到新的', (tester) async {
    final counter = _AllDetailsCounter();
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory().interceptWith(counter),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    await pumpApp(tester, db);
    await pumpUntilFound(tester, find.text('明細'));

    await tester.tap(find.widgetWithText(NavigationDestination, '統計'));
    await pumpUntilSettled(tester);
    await tester.tap(find.widgetWithText(Tab, '報表'));
    await pumpUntilSettled(tester);
    expect(counter.count, 1);

    await tester.tap(find.widgetWithText(NavigationDestination, '明細'));
    await pumpUntilSettled(tester);
    final expense = await runDb(
      tester,
      () => db.categoriesDao.watchByType(CategoryType.expense).first,
    );
    await runDb(
      tester,
      () => db.transactionsDao.addExpense(
        amount: 4321,
        accountId: 1,
        categoryId: expense.first.id,
        date: testToday,
      ),
    );
    await pumpUntilFound(tester, find.text('-\$4,321'));
    expect(counter.count, 1, reason: '看不到的統計分頁不該重讀');

    await tester.tap(find.widgetWithText(NavigationDestination, '統計'));
    await pumpUntilFound(tester, find.text('-\$4,321'));
    expect(counter.count, 2);
  });
}
