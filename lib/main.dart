import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'features/more/appearance_settings.dart';

Future<void> main() async {
  // 在 runApp 之前執行非同步工作，要先初始化 Flutter 的綁定。
  WidgetsFlutterBinding.ensureInitialized();
  Intl.defaultLocale = 'zh_TW';
  await initializeDateFormatting('zh_TW');
  // 先讀好外觀設定，第一個畫面就是正確的淺色或深色。
  final themeMode = await PrefsAppearanceStore().read();

  // ProviderScope 是 Riverpod 的根節點，所有 provider 的狀態都存在這裡。
  runApp(
    ProviderScope(
      overrides: [initialThemeModeProvider.overrideWithValue(themeMode)],
      child: const XiaoJiZhangApp(),
    ),
  );
}
