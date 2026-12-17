import 'package:drift/drift.dart';

// 列舉值以名稱字串存進資料庫（例如 'expense'），比存數字好讀，
// 之後在中間插入新值也不會打亂既有資料。

enum AccountType { cash, bank, credit, other }

enum CategoryType { expense, income }

enum TransactionType { expense, income, transfer }

/// 匯入的檔案格式：舊記帳 App 匯出的 CSV、上帳了自己的 CSV、
/// 截圖經 AI 轉成的上帳了 CSV（階段 13，貼上文字匯入）。
///
/// 存成文字（enum 的名稱），新增一個值不用改資料表結構。
/// xiaojizhang 是 App 自己的 CSV 格式（App 原本叫小記帳，階段 15 改名為「上帳了」）。
/// 這些值以文字存在資料庫裡，不能改名，否則舊的匯入紀錄會讀不出來。
enum ImportSource { cwmoney, xiaojizhang, screenshot }

/// 固定收支的頻率單位：每 N 個月、每 N 週、每 N 年。
enum RepeatUnit { month, week, year }

/// 帳戶群組，例如銀行、信用卡、儲值卡。（資料庫版本 4 新增）
///
/// 預設的四個群組（現金、銀行、信用卡、其他）對應原本的帳戶類型，
/// [defaultType] 記著是哪一個；使用者自己新增的群組這個欄位是 null。
class AccountGroups extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 20).unique()();

  /// 圖示的名稱，見 core/account_types.dart 的 accountGroupIcons。
  TextColumn get icon => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get defaultType => textEnum<AccountType>().nullable()();
}

/// 帳戶。餘額不存在表裡，而是由期初餘額加上所有交易即時算出來。
///
/// 金額的單位依幣別而定（見 core/currency.dart）：
/// 台幣是「元」，和以前一樣；外幣是「分」（金額 × 100），才能有兩位小數。
class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 30)();

  /// 原本的帳戶類型。版本 4 起畫面上改成選「群組」，這個欄位跟著群組設定，
  /// 保留下來讓舊的程式和備份照常運作。
  TextColumn get type => textEnum<AccountType>()();
  IntColumn get initialBalance => integer().withDefault(const Constant(0))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// 所屬群組。（資料庫版本 4 新增）
  IntColumn get groupId =>
      integer().nullable().references(AccountGroups, #id)();

  /// 幣別代碼，例如 TWD、JPY。（資料庫版本 4 新增）
  TextColumn get currency => text().withDefault(const Constant('TWD'))();

  /// 匯率：1 單位這個幣別等於多少台幣，使用者自己填。台幣帳戶是 1。（資料庫版本 4 新增）
  RealColumn get exchangeRate => real().withDefault(const Constant(1.0))();

  /// 是否計入總資產。（資料庫版本 4 新增）
  BoolColumn get includeInTotal =>
      boolean().withDefault(const Constant(true))();
}

/// 帳戶的別名：帳號末碼、截圖上出現的帳號或戶名。（資料庫版本 6 新增）
///
/// 截圖匯入時，銀行截圖寫的是「轉出至 822-****1234」這種帳號，而不是你取的帳戶名稱。
/// - 使用者在帳戶表單填的「帳號或識別文字」（例如末 4 碼 1234）會放進給 AI 的指令，
///   AI 看到截圖上的帳號就知道是哪個帳戶
/// - 匯入預覽裡「是我的某某帳戶」「不是我的帳戶」的選擇也存在這裡，下次自動對應
///
/// [accountId] 是 null 代表「不是我的帳戶」（例如房東的帳號）：轉出記成支出、轉入記成收入。
/// 帳戶刪除時，它的別名一起刪除。
@DataClassName('AccountAlias')
class AccountAliases extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get alias => text().withLength(min: 1, max: 40).unique()();
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.cascade,
  )();
}

/// 收支分類。
class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 20)();
  TextColumn get type => textEnum<CategoryType>()();

  /// 圖示代號，畫面層再對應成 Material 圖示。
  TextColumn get icon => text()();

  /// ARGB 顏色，例如 0xFFE57373。
  IntColumn get color => integer()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  BoolColumn get isHidden => boolean().withDefault(const Constant(false))();
}

/// 子分類，例如「飲食」底下的早餐、午餐。（資料庫版本 2 新增）
///
/// 放在獨立的資料表，不和主分類混在一起：現有的分類清單、統計等查詢
/// 都只讀 categories 表，完全不必改，也不會不小心把子分類算進去。
/// 子分類沒有自己的圖示和顏色，沿用主分類的。
class Subcategories extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 屬於哪個主分類。
  IntColumn get categoryId => integer().references(Categories, #id)();
  TextColumn get name => text().withLength(min: 1, max: 20)();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isHidden => boolean().withDefault(const Constant(false))();

  /// 同一個主分類底下不能有同名的子分類（隱藏的也算）。
  @override
  List<Set<Column>> get uniqueKeys => [
    {categoryId, name},
  ];
}

/// 每一次匯入。（資料庫版本 3 新增）
///
/// 匯入的紀錄記著自己來自哪一次匯入，才能「撤銷這次匯入」整批刪掉。
/// drift 會把資料類別取名為去掉結尾 s 的 `ImportBatche`，所以自己指定名稱。
@DataClassName('ImportBatch')
class ImportBatches extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get source => textEnum<ImportSource>()();
  TextColumn get fileName => text()();
  DateTimeColumn get importedAt => dateTime()();

  /// 這次匯入寫進去的紀錄筆數（之後被刪掉的不會扣掉）。
  IntColumn get entryCount => integer()();

  /// 撤銷時要用的資訊（JSON）：這次匯入建立的帳戶、分類、子分類，
  /// 以及被改過期初餘額的既有帳戶原本的期初餘額。見 data/import/import_service.dart。
  TextColumn get undoData => text().withDefault(const Constant('{}'))();
}

/// 固定收支，例如每月的車貸、訂閱、薪資。（資料庫版本 5 新增）
///
/// 紀錄的欄位（類型、金額、帳戶、分類、備註）和 [Transactions] 一樣，
/// 規則也一樣（由 TransactionsDao 的檢查保證）。日期的部分換成「頻率」：
/// - [unit] = month：每 [interval] 個月的 [day] 號；[day] 是 0 代表月底
/// - [unit] = week：每 [interval] 週的星期 [day]（1 是星期一 … 7 是星期日）
/// - [unit] = year：每 [interval] 年的 [month] 月 [day] 號
///
/// 日期都是 `YYYY-MM-DD` 字串，和紀錄的 occurred_on 一樣。
/// 怎麼算出每一次的日期，見 data/recurring/schedule.dart。
@DataClassName('RecurringRule')
class RecurringRules extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 30)();
  TextColumn get type => textEnum<TransactionType>()();
  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
  IntColumn get accountId => integer().references(Accounts, #id)();
  IntColumn get toAccountId => integer().nullable().references(Accounts, #id)();
  IntColumn get toAmount => integer().nullable()();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  IntColumn get subcategoryId =>
      integer().nullable().references(Subcategories, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();

  TextColumn get unit => textEnum<RepeatUnit>()();
  IntColumn get interval => integer()
      // ignore: recursive_getters
      .check(interval.isBetweenValues(1, 99))
      .withDefault(const Constant(1))();
  IntColumn get day => integer()();
  IntColumn get month => integer().nullable()();

  /// 從哪一天開始（含）。
  TextColumn get startDate => text().withLength(min: 10, max: 10)();

  /// 到哪一天為止（含）；null 代表沒有結束日期。
  /// 設「共幾期」時也會存：儲存時換算成最後一期的日期。
  TextColumn get endDate => text().nullable()();

  /// 共幾期（例如車貸 60 期）；null 代表結束方式是「不結束」或「到某一天」。
  /// 1.3.0（資料庫版本 7）新增。
  IntColumn get totalCount => integer().nullable()();

  /// 「共幾期」裡，開始日期以前、在 App 以外已經繳了幾期（不會補記）。
  IntColumn get paidBefore => integer().withDefault(const Constant(0))();

  /// 下一次要記的日期；null 代表已經結束（過了結束日期）。
  TextColumn get nextDue => text().nullable()();

  /// 最後一次處理（記入或略過）的日期。修改、恢復時用來避免同一天記兩次。
  TextColumn get lastDate => text().nullable()();

  /// 到期時先讓使用者確認金額，不自動記入（例如每期金額不同的電費）。
  BoolColumn get confirmFirst => boolean().withDefault(const Constant(false))();
  BoolColumn get isPaused => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// 收支與轉帳紀錄。
///
/// drift 預設會把資料類別命名為 `Transaction`，但 drift 自己已經有同名類別
/// （資料庫交易），所以改名為 `TransactionEntry`。
@DataClassName('TransactionEntry')
@TableIndex(name: 'transactions_occurred_on', columns: {#occurredOn})
@TableIndex(name: 'transactions_account', columns: {#accountId})
@TableIndex(name: 'transactions_category', columns: {#categoryId})
@TableIndex(name: 'transactions_import_batch', columns: {#importBatchId})
// 同一筆匯入資料只能匯入一次。手動新增的紀錄 import_key 是 NULL，不受限制。
@TableIndex.sql(
  'CREATE UNIQUE INDEX transactions_import_key ON transactions (import_key) '
  'WHERE import_key IS NOT NULL',
)
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => textEnum<TransactionType>()();
  // drift 的 check() 寫法會被 lint 誤判為遞迴，實際上只是引用欄位本身。
  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();

  /// 兩個欄位都指向帳戶表，用 @ReferenceName 替反向關聯取不同的名字，
  /// 否則 drift 自動產生的名稱會撞名。
  @ReferenceName('outgoingTransactions')
  IntColumn get accountId => integer().references(Accounts, #id)();

  /// 只有轉帳會用到：轉入的帳戶。
  @ReferenceName('incomingTransfers')
  IntColumn get toAccountId => integer().nullable().references(Accounts, #id)();

  /// 轉帳沒有分類，所以可以是 null。
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();

  /// 子分類，可以不指定。（資料庫版本 2 新增）
  ///
  /// 主分類仍然記在 [categoryId]，子分類是「額外」的資訊：
  /// 統計、圓餅圖這些依主分類計算的功能，完全不必改。
  /// 子分類必須屬於 [categoryId] 那個主分類，由 triggers.drift 的觸發器保證。
  IntColumn get subcategoryId =>
      integer().nullable().references(Subcategories, #id)();

  /// 不同幣別的帳戶之間轉帳時，轉入帳戶收到的金額（轉入帳戶的幣別與單位）。
  /// 同幣別的轉帳是 null，轉入金額就等於 [amount]。（資料庫版本 4 新增）
  IntColumn get toAmount => integer().nullable()();

  /// 本地日期，格式 `YYYY-MM-DD`，見 core/local_date.dart。
  TextColumn get occurredOn => text().withLength(min: 10, max: 10)();
  TextColumn get note => text().withDefault(const Constant(''))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  /// 來自哪一次匯入；手動新增的紀錄是 null。（資料庫版本 3 新增）
  IntColumn get importBatchId =>
      integer().nullable().references(ImportBatches, #id)();

  /// 匯入資料的指紋，用來避免同一筆資料匯入兩次；手動新增的紀錄是 null。
  /// （資料庫版本 3 新增）見 data/import/import_parser.dart 的說明。
  TextColumn get importKey => text().nullable()();

  /// 由哪一項固定收支自動產生；手動新增的紀錄是 null。（資料庫版本 5 新增）
  /// 刪除固定收支時，已經記入的紀錄保留，這個欄位變成 null。
  IntColumn get recurringId => integer().nullable().references(
    RecurringRules,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// 由資料庫保證欄位組合合理，就算程式有 bug 也寫不進錯誤的資料：
  /// - 轉帳：必須有轉入帳戶、不能和轉出帳戶相同、沒有分類
  /// - 收入與支出：必須有分類、沒有轉入帳戶
  @override
  List<String> get customConstraints => [
    "CHECK ((type = 'transfer' AND to_account_id IS NOT NULL "
        "AND to_account_id <> account_id AND category_id IS NULL) "
        "OR (type <> 'transfer' AND to_account_id IS NULL "
        "AND category_id IS NOT NULL))",
  ];

  // 註：to_amount 必須大於 0 的規則寫在 triggers.drift，
  // 因為 SQLite 不能用 ALTER TABLE 替既有的表加 CHECK。
}

/// 每月預算。category_id 為 null 代表「每月總預算」。
///
/// SQLite 的 UNIQUE 會把每個 NULL 當成不同的值，所以用兩個部分索引
/// 分別保證「每個分類最多一筆」和「總預算最多一筆」。
@TableIndex.sql(
  'CREATE UNIQUE INDEX budgets_category_unique ON budgets (category_id) '
  'WHERE category_id IS NOT NULL',
)
@TableIndex.sql(
  'CREATE UNIQUE INDEX budgets_total_unique ON budgets ((category_id IS NULL)) '
  'WHERE category_id IS NULL',
)
class Budgets extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();
  // drift 的 check() 寫法會被 lint 誤判為遞迴，實際上只是引用欄位本身。
  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
}

/// 常用範本（階段 19，資料庫版本 8）：例如「早餐 $60・現金」，
/// 在新增紀錄畫面點一下就記好一筆。欄位和紀錄一樣，只是沒有日期。
///
/// 範本只是捷徑：用到的帳戶、分類、子分類被刪除時，範本跟著刪除
/// （紀錄或固定收支用到的帳戶、分類本來就不能刪，所以實際上很少發生）。
@DataClassName('QuickTemplate')
class QuickTemplates extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 20)();
  TextColumn get type => textEnum<TransactionType>()();
  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();
  IntColumn get toAccountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get toAmount => integer().nullable()();
  IntColumn get categoryId => integer().nullable().references(
    Categories,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get subcategoryId => integer().nullable().references(
    Subcategories,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  /// 和紀錄一樣，由資料庫保證類型和欄位的組合合理。
  @override
  List<String> get customConstraints => [
    "CHECK ((type = 'transfer' AND to_account_id IS NOT NULL "
        "AND to_account_id <> account_id AND category_id IS NULL) "
        "OR (type <> 'transfer' AND to_account_id IS NULL "
        "AND category_id IS NOT NULL))",
  ];
}
