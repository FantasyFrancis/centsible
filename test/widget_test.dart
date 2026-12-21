import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  testWidgets('底部導覽有五個分頁，帳戶頁顯示預設帳戶', (tester) async {
    final db = createWidgetTestDb();
    addTearDown(db.close);
    await pumpApp(tester, db);

    for (final label in ['明細', '統計', '帳戶', '搜尋', '更多']) {
      expect(find.widgetWithText(NavigationDestination, label), findsOneWidget);
    }

    await tester.tap(find.widgetWithText(NavigationDestination, '帳戶'));
    await pumpUntilFound(tester, find.text('淨資產'));

    expect(find.widgetWithText(ListTile, '現金'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '銀行'), findsOneWidget);
  });
}
