import '../../data/database.dart';

/// 新增紀錄畫面的提示（階段 19），從最近的紀錄算出來：
/// - 哪些分類常用，排在前面
/// - 每個分類上次用哪個帳戶，選了分類就自動選好
/// - 以前打過的備註，打字時給建議
///
/// 只看最近的紀錄（見 TransactionsDao.watchRecent），兩萬筆資料也不會變慢，
/// 而且反映的是最近的習慣。
class FormHints {
  FormHints._(
    this._notes, {
    required this.categoryCounts,
    required this.accountByCategory,
    required this.lastAccount,
    required this.lastTransferTo,
  });

  static final empty = FormHints.fromRecent(const []);

  /// [recentFirst] 是後新增的在前的紀錄。
  factory FormHints.fromRecent(List<TransactionEntry> recentFirst) {
    final counts = <int, int>{};
    final accountByCategory = <int, int>{};
    final lastAccount = <TransactionType, int>{};
    int? lastTransferTo;
    final notes = <(int?, String), _NoteStat>{};
    for (final (i, e) in recentFirst.indexed) {
      final category = e.categoryId;
      if (category != null) {
        counts[category] = (counts[category] ?? 0) + 1;
        accountByCategory.putIfAbsent(category, () => e.accountId);
      }
      lastAccount.putIfAbsent(e.type, () => e.accountId);
      if (e.type == TransactionType.transfer) {
        lastTransferTo ??= e.toAccountId;
      }
      final note = e.note.trim();
      if (note.isNotEmpty) {
        final stat = notes.putIfAbsent((
          category,
          note,
        ), () => _NoteStat(note, category, i));
        stat.count++;
      }
    }
    return FormHints._(
      notes.values.toList(),
      categoryCounts: counts,
      accountByCategory: accountByCategory,
      lastAccount: lastAccount,
      lastTransferTo: lastTransferTo,
    );
  }

  /// 每個分類最近用了幾次。
  final Map<int, int> categoryCounts;

  /// 每個分類最近一筆用的帳戶。
  final Map<int, int> accountByCategory;

  /// 每種類型（支出、收入、轉帳）最近一筆用的帳戶（轉帳是轉出帳戶）。
  final Map<TransactionType, int> lastAccount;

  /// 最近一筆轉帳的轉入帳戶。
  final int? lastTransferTo;

  final List<_NoteStat> _notes;

  /// 新增紀錄畫面上先顯示的分類：最常用的 [slots] 個，用得多的在前。
  ///
  /// 分類不多（[slots] + 1 個以內）時全部顯示，依使用者排的順序，
  /// 這時不需要「更多」。選到的分類一定會出現（換掉最後一個）。
  /// 回傳 null 代表全部顯示、不需要「更多」。
  List<Category>? quickCategories(
    List<Category> categories, {
    int? selectedId,
    int slots = 9,
  }) {
    if (categories.length <= slots + 1) return null;
    final indexed = categories.indexed.toList()
      ..sort((a, b) {
        final byCount = (categoryCounts[b.$2.id] ?? 0).compareTo(
          categoryCounts[a.$2.id] ?? 0,
        );
        return byCount != 0 ? byCount : a.$1.compareTo(b.$1);
      });
    final top = [for (final (_, c) in indexed.take(slots)) c];
    if (selectedId != null && !top.any((c) => c.id == selectedId)) {
      final selected = categories.where((c) => c.id == selectedId).firstOrNull;
      if (selected != null) top[top.length - 1] = selected;
    }
    return top;
  }

  /// 建議的帳戶：這個分類上次用的；沒有的話，這種類型上次用的。
  /// 只會回傳 [usable] 裡的帳戶（封存的不算）。
  int? suggestedAccount({
    required TransactionType type,
    int? categoryId,
    required Set<int> usable,
  }) {
    final byCategory = categoryId == null
        ? null
        : accountByCategory[categoryId];
    if (byCategory != null && usable.contains(byCategory)) return byCategory;
    final byType = lastAccount[type];
    if (byType != null && usable.contains(byType)) return byType;
    return null;
  }

  /// 以前打過的備註：先找這個分類的，找不到再找全部的。
  /// [typed] 是目前打的字，空的時候給這個分類最常用的幾個。
  /// 用得多的在前，一樣多的話最近用過的在前。和 [typed] 完全一樣的不列出。
  List<String> noteSuggestions({
    int? categoryId,
    String typed = '',
    int max = 3,
  }) {
    final t = typed.trim();
    List<String> pick(Iterable<_NoteStat> from) {
      final list =
          from
              .where((n) => n.note != t && (t.isEmpty || n.note.contains(t)))
              .toList()
            ..sort((a, b) {
              final byCount = b.count.compareTo(a.count);
              return byCount != 0
                  ? byCount
                  : a.firstSeen.compareTo(b.firstSeen);
            });
      final seen = <String>{};
      return [
        for (final n in list)
          if (seen.add(n.note)) n.note,
      ].take(max).toList();
    }

    final own = pick(_notes.where((n) => n.categoryId == categoryId));
    if (own.isNotEmpty || t.isEmpty) return own;
    // 打的字在這個分類沒用過，但別的分類用過（例如「全聯」記在日用品，這次記在飲食）。
    final all = <String, _NoteStat>{};
    for (final n in _notes) {
      final existing = all[n.note];
      if (existing == null) {
        all[n.note] = _NoteStat(n.note, null, n.firstSeen)..count = n.count;
      } else {
        existing.count += n.count;
      }
    }
    return pick(all.values);
  }
}

class _NoteStat {
  _NoteStat(this.note, this.categoryId, this.firstSeen);

  final String note;
  final int? categoryId;

  /// 第一次出現在清單的位置：越小越近。
  final int firstSeen;
  int count = 0;
}
