// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'account_groups_dao.dart';

// ignore_for_file: type=lint
mixin _$AccountGroupsDaoMixin on DatabaseAccessor<AppDatabase> {
  $AccountGroupsTable get accountGroups => attachedDatabase.accountGroups;
  $AccountsTable get accounts => attachedDatabase.accounts;
  AccountGroupsDaoManager get managers => AccountGroupsDaoManager(this);
}

class AccountGroupsDaoManager {
  final _$AccountGroupsDaoMixin _db;
  AccountGroupsDaoManager(this._db);
  $$AccountGroupsTableTableManager get accountGroups =>
      $$AccountGroupsTableTableManager(_db.attachedDatabase, _db.accountGroups);
  $$AccountsTableTableManager get accounts =>
      $$AccountsTableTableManager(_db.attachedDatabase, _db.accounts);
}
