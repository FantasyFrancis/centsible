// 階段 14：深色模式。
import 'package:centsible/core/category_icons.dart';
import 'package:centsible/data/database.dart';
import 'package:centsible/features/more/appearance_settings.dart';
import 'package:centsible/features/records/amount_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  ThemeMode appMode(WidgetTester tester) =>
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode!;

  Future<void> openMore(
    WidgetTester tester,
    MemoryAppearanceStore store, {
    ThemeMode start = ThemeMode.system,
  }) async {
    await pumpApp(tester, db, appearance: store, themeMode: start);
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '更多'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '更多'));
    await pumpUntilSettled(tester);
    // 「更多」越來越長，外觀那一項可能還沒建出來，要捲下去。
    await tester.scrollUntilVisible(
      find.byKey(const Key('appearance-tile')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await pumpUntilSettled(tester);
  }

  testWidgets('更多 → 外觀：選深色立刻套用並記住；再選跟著系統', (tester) async {
    final store = MemoryAppearanceStore();
    await openMore(tester, store);
    expect(appMode(tester), ThemeMode.system);
    expect(
      find.descendant(
        of: find.byKey(const Key('appearance-tile')),
        matching: find.text('跟著系統'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('appearance-tile')));
    await pumpUntilFound(tester, find.byKey(const ValueKey('theme-dark')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const ValueKey('theme-dark')));
    await pumpUntilSettled(tester);
    expect(appMode(tester), ThemeMode.dark);
    expect(store.value, ThemeMode.dark);
    expect(
      Theme.of(tester.element(find.byKey(const Key('appearance-tile'))))
          .brightness,
      Brightness.dark,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('appearance-tile')),
        matching: find.text('深色'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('appearance-tile')));
    await pumpUntilFound(tester, find.byKey(const ValueKey('theme-system')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const ValueKey('theme-system')));
    await pumpUntilSettled(tester);
    expect(store.value, ThemeMode.system);
  });

  testWidgets('啟動時用記住的設定：第一個畫面就是深色', (tester) async {
    await pumpApp(
      tester,
      db,
      appearance: MemoryAppearanceStore(ThemeMode.dark),
      themeMode: ThemeMode.dark,
    );
    await pumpUntilFound(tester, find.text('明細'));
    expect(appMode(tester), ThemeMode.dark);
  });

  testWidgets('深色模式：收支用比較亮的紅綠；太暗的分類顏色調亮', (tester) async {
    late BuildContext light, dark;
    // 分別在淺色、深色的 Theme 底下拿一個 context
    Widget capture(Brightness b, void Function(BuildContext) save) => Theme(
      data: ThemeData(brightness: b),
      child: Builder(
        builder: (context) {
          save(context);
          return const SizedBox();
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            capture(Brightness.light, (c) => light = c),
            capture(Brightness.dark, (c) => dark = c),
          ],
        ),
      ),
    );
    expect(AmountColors.expenseOf(light), AmountColors.expenseLight);
    expect(AmountColors.expenseOf(dark), AmountColors.expenseDark);
    expect(
      AmountColors.of(dark, TransactionType.income),
      AmountColors.incomeDark,
    );

    // 電信的深藍：淺色照原本，深色亮度提高到 65%，色相不變
    const indigo = 0xFF3949AB;
    expect(categoryColor(light, indigo), const Color(indigo));
    final lifted = HSLColor.fromColor(categoryColor(dark, indigo));
    final original = HSLColor.fromColor(const Color(indigo));
    expect(lifted.lightness, closeTo(0.65, 0.01));
    expect(lifted.hue, closeTo(original.hue, 1));
    // 本來就夠亮的顏色不變
    const amber = 0xFFFFD54F;
    expect(categoryColor(dark, amber).toARGB32(), amber);
  });
}
