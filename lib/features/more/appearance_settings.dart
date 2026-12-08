import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 外觀設定：跟著系統、淺色、深色（階段 14）。
///
/// 和帳戶頁的顯示設定一樣存在手機的偏好設定，不放資料庫：
/// 這是「這支手機怎麼顯示」，還原備份時不該跟著被換掉。

extension ThemeModeLabel on ThemeMode {
  String get label => switch (this) {
    ThemeMode.system => '跟著系統',
    ThemeMode.light => '淺色',
    ThemeMode.dark => '深色',
  };
}

abstract class AppearanceStore {
  Future<ThemeMode> read();
  Future<void> write(ThemeMode mode);
}

class PrefsAppearanceStore implements AppearanceStore {
  static const _key = 'theme_mode';
  final _prefs = SharedPreferencesAsync();

  @override
  Future<ThemeMode> read() async {
    final name = await _prefs.getString(_key);
    return ThemeMode.values.where((m) => m.name == name).firstOrNull ??
        ThemeMode.system;
  }

  @override
  Future<void> write(ThemeMode mode) => _prefs.setString(_key, mode.name);
}

class MemoryAppearanceStore implements AppearanceStore {
  MemoryAppearanceStore([this.value = ThemeMode.system]);

  ThemeMode value;

  @override
  Future<ThemeMode> read() async => value;

  @override
  Future<void> write(ThemeMode mode) async => value = mode;
}

final appearanceStoreProvider = Provider<AppearanceStore>(
  (ref) => PrefsAppearanceStore(),
);

/// App 啟動時讀到的設定。main() 在 runApp 之前先讀好、用 override 傳進來，
/// 第一個畫面就是正確的顏色，不會先閃一下淺色再變深色。
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.system);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(initialThemeModeProvider);

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(appearanceStoreProvider).write(mode);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);
