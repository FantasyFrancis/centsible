import 'package:drift/drift.dart';

import '../database.dart';

part 'account_groups_dao.g.dart';

/// 帳戶群組的新增、修改、排序、刪除。
/// - 名稱去掉前後空白，最多 20 個字，不能重複
/// - 群組裡還有帳戶（包含已封存的）時不能刪除
/// - 至少要留一個群組，新增帳戶時才有地方放
@DriftAccessor(tables: [AccountGroups, Accounts])
class AccountGroupsDao extends DatabaseAccessor<AppDatabase>
    with _$AccountGroupsDaoMixin {
  AccountGroupsDao(super.attachedDatabase);

  Stream<List<AccountGroup>> watchAll() {
    return (select(accountGroups)..orderBy([
          (g) => OrderingTerm(expression: g.sortOrder),
          (g) => OrderingTerm(expression: g.id),
        ]))
        .watch();
  }

  Future<List<AccountGroup>> all() => watchAll().first;

  Future<int> createGroup({required String name, required String icon}) async {
    final trimmed = await _validatedName(name);
    final maxOrder = accountGroups.sortOrder.max();
    final row = await (selectOnly(
      accountGroups,
    )..addColumns([maxOrder])).getSingle();
    return into(accountGroups).insert(
      AccountGroupsCompanion.insert(
        name: trimmed,
        icon: icon,
        sortOrder: Value((row.read(maxOrder) ?? -1) + 1),
      ),
    );
  }

  Future<void> updateGroup(int id, {String? name, String? icon}) async {
    final trimmed = name == null
        ? null
        : await _validatedName(name, excludeId: id);
    await (update(accountGroups)..where((g) => g.id.equals(id))).write(
      AccountGroupsCompanion(
        name: Value.absentIfNull(trimmed),
        icon: Value.absentIfNull(icon),
      ),
    );
  }

  /// 依 [ids] 的順序重新排列群組。
  Future<void> reorder(List<int> ids) {
    return transaction(() async {
      for (final (i, id) in ids.indexed) {
        await (update(accountGroups)..where((g) => g.id.equals(id))).write(
          AccountGroupsCompanion(sortOrder: Value(i)),
        );
      }
    });
  }

  Future<int> accountCount(int id) async {
    final count = accounts.id.count();
    final row =
        await (selectOnly(accounts)
              ..addColumns([count])
              ..where(accounts.groupId.equals(id)))
            .getSingle();
    return row.read(count) ?? 0;
  }

  Future<void> deleteGroup(int id) {
    return transaction(() async {
      if (await accountCount(id) > 0) {
        throw StateError('這個群組裡還有帳戶，請先把帳戶移到別的群組');
      }
      final others =
          await (select(accountGroups)
                ..where((g) => g.id.equals(id).not())
                ..limit(1))
              .get();
      if (others.isEmpty) throw StateError('至少要保留一個群組');
      await (delete(accountGroups)..where((g) => g.id.equals(id))).go();
    });
  }

  Future<String> _validatedName(String name, {int? excludeId}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('請輸入群組名稱');
    if (trimmed.length > 20) throw ArgumentError('群組名稱最多 20 個字');
    final query = select(accountGroups)..where((g) => g.name.equals(trimmed));
    if (excludeId != null) query.where((g) => g.id.equals(excludeId).not());
    if ((await query.get()).isNotEmpty) {
      throw ArgumentError('已經有叫「$trimmed」的群組');
    }
    return trimmed;
  }
}
