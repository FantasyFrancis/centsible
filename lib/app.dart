import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'features/home/home_shell.dart';
import 'features/more/appearance_settings.dart';

/// App 的主色：青綠色，和 App 圖示的底色相同。
const appSeedColor = Color(0xFF00897B);

/// 淺色、深色兩套配色都從同一個主色算出來（Material 3 的配色系統），
/// 每個畫面用 `Theme.of(context).colorScheme` 取顏色，切換時自動換成另一套。
ThemeData buildAppTheme(Brightness brightness) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: appSeedColor,
    brightness: brightness,
  ),
);

class XiaoJiZhangApp extends ConsumerWidget {
  const XiaoJiZhangApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: '上帳了',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      // 跟著系統／淺色／深色（更多 → 外觀）
      themeMode: ref.watch(themeModeProvider),
      // 只支援繁體中文（台灣）：日期選擇器、按鈕等內建文字都會是台灣用語。
      locale: const Locale('zh', 'TW'),
      supportedLocales: const [Locale('zh', 'TW')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const HomeShell(),
    );
  }
}
