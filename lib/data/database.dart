import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'daos/account_aliases_dao.dart';
import 'daos/account_groups_dao.dart';
import 'daos/accounts_dao.dart';
import 'daos/budgets_dao.dart';
import 'daos/categories_dao.dart';
import 'daos/recurring_dao.dart';
import 'daos/subcategories_dao.dart';
import 'daos/templates_dao.dart';
import 'daos/transactions_dao.dart';
import 'database.steps.dart';
import 'seed.dart';
import 'tables.dart';

export 'tables.dart';

part 'database.g.dart';

@DriftDatabase(
  tables: [
    AccountGroups,
    Accounts,
    AccountAliases,
    Categories,
    Subcategories,
    ImportBatches,
    RecurringRules,
    Transactions,
    Budgets,
    QuickTemplates,
  ],
  daos: [
    AccountAliasesDao,
    AccountGroupsDao,
    AccountsDao,
    CategoriesDao,
    SubcategoriesDao,
    TransactionsDao,
    BudgetsDao,
    RecurringDao,
    TemplatesDao,
  ],
  include: {'triggers.drift'},
)
class AppDatabase extends _$AppDatabase {
  /// 正式執行時不帶參數，開啟本機的 SQLite 檔案；
  /// 測試時傳入記憶體資料庫（NativeDatabase.memory()）。
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openDefault());

  /// 資料庫檔案放在「應用程式資料夾」：
  /// Android 是 App 私有空間，Linux 是 ~/.local/share/tw.centsible.app/。
  /// （drift_flutter 預設放在「文件」資料夾，在 Linux 上會出現在使用者的文件裡。）
  static QueryExecutor _openDefault() => driftDatabase(
    // 資料庫檔名維持 xiaojizhang（App 原本的名字）：階段 15 改名為「上帳了」，
    // 但檔名一改，App 就找不到手機上原本的資料，看起來像全部消失。
    name: 'xiaojizhang',
    native: const DriftNativeOptions(
      databaseDirectory: getApplicationSupportDirectory,
    ),
  );

  /// 上帳了資料庫的識別碼，寫在 SQLite 檔頭的 application_id（4 個位元組）。
  /// 還原備份時用它分辨「這是不是上帳了的檔案」。數值是 "XJZB" 四個字母的 ASCII 碼。
  static const applicationId = 0x584A5A42;

  /// 每次改資料表結構都要把這個數字加 1，並在 onUpgrade 寫遷移。
  static const currentSchemaVersion = 8;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await insertDefaultData(this);
      await insertDefaultAccountGroups(this);
    },
    // 逐版升級：手機上是版本 1 的資料庫，打開 0.8.0 時會執行 from1To2。
    // 之後的版本再加 from2To3……，從版本 1 直接升到版本 3 時會依序執行。
    // schema 參數是「那個版本當時的資料表結構」（database.steps.dart，由
    // `dart run drift_dev make-migrations` 產生），不是目前程式裡的資料表：
    // 升級步驟寫好之後，結果就固定了，不會因為之後的版本又改了資料表而跟著變。
    onUpgrade: stepByStep(
      from1To2: (m, schema) async {
        await m.createTable(schema.subcategories);
        await m.addColumn(
          schema.transactions,
          schema.transactions.subcategoryId,
        );
        await m.create(schema.transactionsSubcategoryInsert);
        await m.create(schema.transactionsSubcategoryUpdate);
        // 預設分類換成 舊記帳 App 的那一套；舊的預設分類沒用過的移除，用過的隱藏。
        await applyDefaultCategories(this, replaceLegacy: true);
      },
      // 0.9.0：匯入。新增匯入紀錄表，紀錄多兩個欄位（來自哪次匯入、指紋）。
      from2To3: (m, schema) async {
        await m.createTable(schema.importBatches);
        await m.addColumn(
          schema.transactions,
          schema.transactions.importBatchId,
        );
        await m.addColumn(schema.transactions, schema.transactions.importKey);
        await m.create(schema.transactionsImportBatch);
        await m.create(schema.transactionsImportKey);
      },
      // 0.10.0：帳戶群組、幣別與匯率、計入總資產；不同幣別之間轉帳的轉入金額。
      from3To4: (m, schema) async {
        await m.createTable(schema.accountGroups);
        await m.addColumn(schema.accounts, schema.accounts.groupId);
        await m.addColumn(schema.accounts, schema.accounts.currency);
        await m.addColumn(schema.accounts, schema.accounts.exchangeRate);
        await m.addColumn(schema.accounts, schema.accounts.includeInTotal);
        await m.addColumn(schema.transactions, schema.transactions.toAmount);
        await m.create(schema.transactionsToAmountInsert);
        await m.create(schema.transactionsToAmountUpdate);
        // 原本的四種帳戶類型變成四個預設群組，每個帳戶放進對應的群組。
        await insertDefaultAccountGroups(this);
      },
      // 0.11.0：固定收支。新增固定收支表，紀錄多一個「由哪一項固定收支產生」。
      from4To5: (m, schema) async {
        await m.createTable(schema.recurringRules);
        await m.addColumn(schema.transactions, schema.transactions.recurringId);
      },
      // 1.1.0：帳戶的別名（帳號末碼、匯入時記住的對應）。
      from5To6: (m, schema) async {
        await m.createTable(schema.accountAliases);
      },
      // 1.3.0：固定收支的「共幾期」與「已繳幾期」。
      from6To7: (m, schema) async {
        await m.addColumn(
          schema.recurringRules,
          schema.recurringRules.totalCount,
        );
        await m.addColumn(
          schema.recurringRules,
          schema.recurringRules.paidBefore,
        );
      },
      // 1.4.0：常用範本。
      from7To8: (m, schema) async {
        await m.createTable(schema.quickTemplates);
      },
    ),
    beforeOpen: (details) async {
      // SQLite 預設不檢查外鍵，每次開啟連線都要手動打開。
      await customStatement('PRAGMA foreign_keys = ON');
      // 0.6.0 以前建立的資料庫沒有識別碼，每次開啟都補上（只改檔頭，不動資料）。
      await customStatement('PRAGMA application_id = $applicationId');
    },
  );
}
