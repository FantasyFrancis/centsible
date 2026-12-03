import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 帳戶頁的排列方式。
enum AccountSort {
  /// 自己拖拉的順序
  custom,

  /// 依名稱
  name,

  /// 依餘額（台幣價值）由大到小
  balance,
}

extension AccountSortLabel on AccountSort {
  String get label => switch (this) {
    AccountSort.custom => '自訂順序',
    AccountSort.name => '依名稱',
    AccountSort.balance => '依餘額（由大到小）',
  };
}

/// 帳戶頁的顯示設定：排列方式、是否隱藏金額。
class AccountViewSettings {
  const AccountViewSettings({
    this.sort = AccountSort.custom,
    this.hideAmounts = false,
  });

  final AccountSort sort;
  final bool hideAmounts;
}

/// 存放顯示設定的地方。正式執行用手機的偏好設定；測試換成記憶體。
/// 不放在資料庫：這是「這支手機怎麼顯示」，還原備份時不該跟著被換掉。
abstract class AccountViewStore {
  Future<AccountViewSettings> read();
  Future<void> write(AccountViewSettings settings);
}

class PrefsAccountViewStore implements AccountViewStore {
  static const _sortKey = 'account_sort';
  static const _hideKey = 'hide_amounts';
  final _prefs = SharedPreferencesAsync();

  @override
  Future<AccountViewSettings> read() async {
    final sort = await _prefs.getString(_sortKey);
    return AccountViewSettings(
      sort:
          AccountSort.values.where((s) => s.name == sort).firstOrNull ??
          AccountSort.custom,
      hideAmounts: await _prefs.getBool(_hideKey) ?? false,
    );
  }

  @override
  Future<void> write(AccountViewSettings settings) async {
    await _prefs.setString(_sortKey, settings.sort.name);
    await _prefs.setBool(_hideKey, settings.hideAmounts);
  }
}

class MemoryAccountViewStore implements AccountViewStore {
  MemoryAccountViewStore([this.value = const AccountViewSettings()]);

  AccountViewSettings value;

  @override
  Future<AccountViewSettings> read() async => value;

  @override
  Future<void> write(AccountViewSettings settings) async => value = settings;
}

final accountViewStoreProvider = Provider<AccountViewStore>(
  (ref) => PrefsAccountViewStore(),
);

class AccountViewSettingsNotifier extends AsyncNotifier<AccountViewSettings> {
  @override
  Future<AccountViewSettings> build() =>
      ref.watch(accountViewStoreProvider).read();

  Future<void> setSort(AccountSort sort) =>
      _save(AccountViewSettings(sort: sort, hideAmounts: _current.hideAmounts));

  Future<void> toggleHideAmounts() => _save(
    AccountViewSettings(
      sort: _current.sort,
      hideAmounts: !_current.hideAmounts,
    ),
  );

  AccountViewSettings get _current =>
      state.value ?? const AccountViewSettings();

  Future<void> _save(AccountViewSettings settings) async {
    state = AsyncData(settings);
    await ref.read(accountViewStoreProvider).write(settings);
  }
}

final accountViewSettingsProvider =
    AsyncNotifierProvider<AccountViewSettingsNotifier, AccountViewSettings>(
      AccountViewSettingsNotifier.new,
    );

/// 隱藏金額時顯示的文字。
const hiddenAmount = '＊＊＊＊';
