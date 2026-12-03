// 階段 15：「關於」裡的隱私權政策、意見回饋連結。
import 'package:centsible/core/app_links.dart';
import 'package:centsible/data/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting('zh_TW'));

  late AppDatabase db;
  setUp(() => db = createWidgetTestDb());
  tearDown(() => db.close());

  Future<void> openMore(WidgetTester tester) async {
    await pumpUntilFound(
      tester,
      find.widgetWithText(NavigationDestination, '更多'),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '更多'));
    await pumpUntilSettled(tester);
    await tester.scrollUntilVisible(find.text('關於上帳了'), 200);
    await pumpUntilSettled(tester);
  }

  test('網址', () {
    const links = AppLinks(user: 'someone', repo: 'xiaojizhang');
    expect(
      links.privacyPolicy,
      'https://someone.github.io/xiaojizhang/privacy.html',
    );
    expect(links.feedback, 'https://github.com/someone/xiaojizhang/issues');
  });

  testWidgets('還沒設定 GitHub 帳號：不顯示連結', (tester) async {
    await pumpApp(tester, db);
    await openMore(tester);
    expect(find.byKey(const Key('privacy-policy')), findsNothing);
    expect(find.byKey(const Key('feedback')), findsNothing);
  });

  testWidgets('點隱私權政策、意見回饋：用瀏覽器打開；打不開時顯示網址', (tester) async {
    const links = AppLinks(user: 'someone', repo: 'xiaojizhang');
    final opener = FakeUrlOpener();
    await pumpApp(tester, db, links: links, urlOpener: opener);
    await openMore(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('feedback')), 200);
    await pumpUntilSettled(tester);

    await tester.tap(find.byKey(const Key('privacy-policy')));
    await pumpUntilSettled(tester);
    await tester.tap(find.byKey(const Key('feedback')));
    await pumpUntilSettled(tester);
    expect(opener.opened, [links.privacyPolicy, links.feedback]);

    opener.succeeds = false;
    await tester.tap(find.byKey(const Key('feedback')));
    await pumpUntilFound(tester, find.textContaining(links.feedback));
  });
}
