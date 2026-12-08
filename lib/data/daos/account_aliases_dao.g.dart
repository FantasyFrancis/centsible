// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'account_aliases_dao.dart';

// ignore_for_file: type=lint
mixin _$AccountAliasesDaoMixin on DatabaseAccessor<AppDatabase> {
  $AccountGroupsTable get accountGroups => attachedDatabase.accountGroups;
  $AccountsTable get accounts => attachedDatabase.accounts;
  $AccountAliasesTable get accountAliases => attachedDatabase.accountAliases;
  AccountAliasesDaoManager get managers => AccountAliasesDaoManager(this);
}

class AccountAliasesDaoManager {
  final _$AccountAliasesDaoMixin _db;
  AccountAliasesDaoManager(this._db);
  $$AccountGroupsTableTableManager get accountGroups =>
      $$AccountGroupsTableTableManager(_db.attachedDatabase, _db.accountGroups);
  $$AccountsTableTableManager get accounts =>
      $$AccountsTableTableManager(_db.attachedDatabase, _db.accounts);
  $$AccountAliasesTableTableManager get accountAliases =>
      $$AccountAliasesTableTableManager(
        _db.attachedDatabase,
        _db.accountAliases,
      );
}
