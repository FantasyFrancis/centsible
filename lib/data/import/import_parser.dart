import 'dart:convert';

import '../../core/local_date.dart';
import '../tables.dart';
import 'csv_reader.dart';

/// 匯入檔案的解析：CSV 文字 → 一筆一筆的 [ImportEntry]。
///
/// 這裡全部是純函式，不碰資料庫，所以每一條規則都可以單獨測試。
/// 名稱（帳戶、分類）在這一步還只是文字，到 import_service.dart 才對應到資料庫。
///
/// ## 指紋（import key）
///
/// 每筆資料都有一個指紋，存在紀錄的 import_key 欄位，資料庫保證不重複，
/// 所以同一筆資料不會被匯入兩次。指紋是「內容＋這是第幾筆相同內容」：
///
/// - 同一天買了兩杯一樣的飲料，兩筆內容完全相同，但一筆是第 1 次、一筆是第 2 次，
///   指紋不同，兩筆都會匯入
/// - 同一個檔案再匯入一次：每筆的指紋都已經存在，全部略過
/// - 之後匯出一份期間重疊、比較新的檔案：重疊的部分略過，只匯入新增的
///
/// 不用「第幾列」當指紋：新的匯出檔多了資料，列號就全部變了。

/// 解析好的一筆紀錄。
class ImportEntry {
  const ImportEntry({
    required this.type,
    required this.date,
    required this.amount,
    required this.account,
    this.toAccount,
    this.category,
    this.subcategory,
    this.note = '',
    required this.rows,
    this.foreignAmount,
    this.toForeignAmount,
    this.contentKey = '',
    this.key = '',
  });

  final TransactionType type;

  /// `YYYY-MM-DD`
  final String date;

  /// 台幣，正整數（原始檔換算後四捨五入）。台幣帳戶用這個金額。
  final int amount;

  /// 原始檔裡帳戶幣別的金額（可能有小數）。外幣帳戶用這個金額。
  /// 舊記帳 App 是「金額」欄；上帳了 CSV 是「金額」欄本身。
  final double? foreignAmount;

  /// 轉帳時轉入帳戶的原始金額（不同幣別的轉帳用）。
  final double? toForeignAmount;

  /// 帳戶名稱；轉帳時是轉出帳戶。
  final String account;

  /// 只有轉帳有：轉入帳戶名稱。
  final String? toAccount;

  /// 主分類名稱；轉帳沒有。
  final String? category;

  /// 子分類名稱，可以沒有。
  final String? subcategory;

  final String note;

  /// 來自檔案的哪幾列（試算表的列號）。舊記帳 App 的轉帳是三列合成一筆。
  final List<int> rows;

  /// 內容（不含「第幾筆」），內容完全相同的紀錄這個值也相同。
  final String contentKey;

  /// 指紋：來源＋內容＋這是第幾筆相同內容。
  final String key;

  ImportEntry _withKeys(String contentKey, String key) => ImportEntry(
    type: type,
    date: date,
    amount: amount,
    account: account,
    toAccount: toAccount,
    category: category,
    subcategory: subcategory,
    note: note,
    rows: rows,
    foreignAmount: foreignAmount,
    toForeignAmount: toForeignAmount,
    contentKey: contentKey,
    key: key,
  );
}

/// 無法匯入的列，以及原因。
class ImportProblem {
  const ImportProblem(this.rows, this.reason);

  final List<int> rows;
  final String reason;
}

/// 整個檔案的解析結果。
class ParsedImport {
  const ParsedImport({
    required this.source,
    required this.entries,
    required this.problems,
    this.zeroFeeRows = 0,
    this.convertedRows = 0,
  });

  final ImportSource source;

  /// 依日期從舊到新；同一天的照原本記帳的順序。
  final List<ImportEntry> entries;
  final List<ImportProblem> problems;

  /// 舊記帳 App 轉帳的 0 元手續費列（不用匯入）。
  final int zeroFeeRows;

  /// 外幣換算成台幣的列數。
  final int convertedRows;
}

/// 檔案整個無法辨識（不是支援的格式、沒有資料）。
class ImportFormatException implements Exception {
  const ImportFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 名稱的長度上限，和資料表的限制相同。
const maxAccountNameLength = 30;
const maxCategoryNameLength = 20;

/// 依標題列判斷格式並解析。
ParsedImport parseImportFile(String text) {
  final rows = readCsv(text);
  if (rows.isEmpty) throw const ImportFormatException('檔案是空的');
  final header = [for (final f in rows.first.fields) f.trim()];
  final data = rows.skip(1).toList();

  if (_hasAll(header, _legacyHeader)) return _parseLegacyApp(header, data);
  if (_hasAll(header, _ownHeader)) return _parseOwn(header, data);
  throw const ImportFormatException(
    '看不懂這個檔案的格式。目前支援：\n'
    '・記帳 App 匯出的 CSV（第一列有：日期、類別、主分類、子分類、帳戶、金額、小計、轉帳、備註）\n'
    '・「上帳了」格式的 CSV（第一列是：日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註）',
  );
}

bool _hasAll(List<String> header, List<String> names) =>
    names.every(header.contains);

/// 解析從 AI 聊天 App 複製回來的文字（階段 13 截圖匯入）。
///
/// 和 [parseImportFile] 的上帳了格式相同，但比較寬鬆，因為 AI 的回覆常常：
///
/// - 在 CSV 前後加上說明文字，或用 ``` 框起來 → 只取框裡的內容，或從標題列開始取
/// - 沒有逗號的行（說明文字）→ 略過
/// - 日期沒有年份（12/2）、寫成民國年（115/12/02）或「2026年12月2日」
///   → 沒有年份時用今年，比今天晚就算去年
/// - 金額有 NT$、元、全形數字 → 拿掉、換成半形
ParsedImport parsePastedImport(String text, {required DateTime today}) {
  final csv = extractCsvText(text);
  final rows = readCsv(csv);
  final headerIndex = rows.indexWhere(
    (r) => _hasAll([for (final f in r.fields) f.trim()], _ownHeader),
  );
  if (headerIndex < 0) {
    throw const ImportFormatException(
      '找不到標題列。AI 的回覆裡應該有一行：\n'
      '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註\n\n'
      '請確認複製了 AI 回覆的 CSV，或請 AI 重新照指令回覆。',
    );
  }
  final header = [for (final f in rows[headerIndex].fields) f.trim()];
  final data = [
    for (final r in rows.skip(headerIndex + 1))
      // 說明文字（沒有逗號，整行只有一個欄位）不算資料。
      if (r.fields.length > 1) r,
  ];
  if (data.isEmpty) throw const ImportFormatException('只有標題列，沒有任何紀錄');
  return _parseOwn(header, data, pastedToday: today);
}

/// AI 回覆裡的 CSV 部分：有 ``` 框時取第一個框裡的內容（拿掉 ```csv 這種語言標記），
/// 否則從標題列（含「日期」和「類型」的那一行）開始取到最後。
String extractCsvText(String text) {
  final normalized = text.replaceAll('\r\n', '\n');
  final fence = RegExp(r'```[^\n]*\n([\s\S]*?)(\n```|$)')
      .firstMatch(normalized);
  if (fence != null) return fence[1]!;
  final lines = normalized.split('\n');
  final start = lines.indexWhere(
    (l) => l.contains('日期') && l.contains('類型') && l.contains(','),
  );
  return start < 0 ? normalized : lines.skip(start).join('\n');
}

// ─── 舊記帳 App ───────────────────────────────────────────────

const _legacyHeader = ['日期', '類別', '主分類', '子分類', '帳戶', '金額', '小計', '轉帳', '備註'];

/// 舊記帳 App 的一列，只取用得到的欄位。
class _LegacyRow {
  _LegacyRow(
    this.number,
    this.date,
    this.kind,
    this.category,
    this.subcategory,
    this.account,
    this.amount,
    this.converted,
    this.isTransfer,
    this.note, {
    this.raw,
  });

  final int number;
  final String? date;
  final String kind; // 支出、收入
  final String category;
  final String subcategory;
  final String account;
  final int? amount;

  /// 「金額」欄：帳戶幣別的原始金額。
  final double? raw;
  final bool converted;
  final bool isTransfer;
  final String note;

  bool get isTransferOut => isTransfer && category.isEmpty && kind == '支出';
  bool get isTransferIn => isTransfer && category.isEmpty && kind == '收入';
  bool get isFee => isTransfer && category.isNotEmpty;
}

ParsedImport _parseLegacyApp(List<String> header, List<CsvRow> data) {
  final col = {for (final name in _legacyHeader) name: header.indexOf(name)};
  final problems = <ImportProblem>[];
  final entries = <ImportEntry>[];
  var zeroFees = 0;
  var converted = 0;

  final rows = <_LegacyRow>[];
  for (final row in data) {
    if (row.fields.length < header.length) {
      problems.add(ImportProblem([row.number], '欄位數量不對（可能檔案被截斷了）'));
      continue;
    }
    String f(String name) => row.fields[col[name]!].trim();
    // 「小計」是換算成台幣的金額；台幣帳戶的「小計」和「金額」相同。
    final subtotal = double.tryParse(f('小計').replaceAll(',', ''));
    final raw = double.tryParse(f('金額').replaceAll(',', ''));
    final isConverted = raw != subtotal;
    if (isConverted) converted++;
    rows.add(
      _LegacyRow(
        row.number,
        _parseDate(f('日期')),
        f('類別'),
        f('主分類'),
        f('子分類'),
        f('帳戶'),
        subtotal?.round(),
        isConverted,
        f('轉帳') == '是',
        row.fields[col['備註']!].trim(),
        raw: raw,
      ),
    );
  }

  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    if (r.date == null) {
      problems.add(ImportProblem([r.number], '看不懂日期'));
      continue;
    }
    if (r.amount == null) {
      problems.add(ImportProblem([r.number], '看不懂金額'));
      continue;
    }

    if (r.isTransfer) {
      // 舊記帳 App 把一筆轉帳寫成連續三列：轉出、轉入、手續費（順序不拘）。
      final group = i + 2 < rows.length
          ? rows.sublist(i, i + 3)
          : <_LegacyRow>[];
      final out = group.where((g) => g.isTransferOut).firstOrNull;
      final inn = group.where((g) => g.isTransferIn).firstOrNull;
      final fee = group.where((g) => g.isFee).firstOrNull;
      final ok =
          out != null &&
          inn != null &&
          fee != null &&
          group.every((g) => g.date == r.date && g.amount != null) &&
          out.amount == inn.amount &&
          out.account != inn.account;
      if (!ok) {
        problems.add(
          ImportProblem([r.number], '轉帳資料不完整（這種格式的轉帳應該是連續三列：轉出、轉入、手續費）'),
        );
        continue;
      }
      final numbers = [for (final g in group) g.number];
      if (out.amount! > 0) {
        entries.add(
          ImportEntry(
            type: TransactionType.transfer,
            date: r.date!,
            amount: out.amount!,
            account: out.account,
            toAccount: inn.account,
            note: out.note,
            rows: numbers,
            foreignAmount: out.raw,
            toForeignAmount: inn.raw,
          ),
        );
      } else {
        problems.add(ImportProblem(numbers, '轉帳金額是 0'));
      }
      if (fee.amount! > 0) {
        entries.add(
          ImportEntry(
            type: TransactionType.expense,
            date: r.date!,
            amount: fee.amount!,
            account: fee.account,
            category: fee.category,
            subcategory: _nullIfEmpty(fee.subcategory),
            note: fee.note,
            rows: [fee.number],
            foreignAmount: fee.raw,
          ),
        );
      } else {
        zeroFees++;
      }
      i += 2;
      continue;
    }

    final type = switch (r.kind) {
      '支出' => TransactionType.expense,
      '收入' => TransactionType.income,
      _ => null,
    };
    if (type == null) {
      problems.add(ImportProblem([r.number], '類別應該是「支出」或「收入」'));
      continue;
    }
    if (r.category.isEmpty) {
      problems.add(ImportProblem([r.number], '沒有分類'));
      continue;
    }
    if (r.amount! <= 0) {
      problems.add(ImportProblem([r.number], '金額是 0'));
      continue;
    }
    entries.add(
      ImportEntry(
        type: type,
        date: r.date!,
        amount: r.amount!,
        account: r.account,
        category: r.category,
        subcategory: _nullIfEmpty(r.subcategory),
        note: r.note,
        rows: [r.number],
        foreignAmount: r.raw,
      ),
    );
  }

  return _finish(ImportSource.cwmoney, entries, problems, zeroFees, converted);
}

// ─── 上帳了 CSV ───────────────────────────────────────────

const _ownHeader = ['日期', '類型', '分類', '子分類', '帳戶', '轉入帳戶', '金額', '備註'];

/// [pastedToday] 不是 null 時是貼上的 AI 回覆：日期、金額用寬鬆的讀法，
/// 來源記為 [ImportSource.screenshot]。
ParsedImport _parseOwn(
  List<String> header,
  List<CsvRow> data, {
  DateTime? pastedToday,
}) {
  final col = {
    for (final name in [..._ownHeader, '轉入金額']) name: header.indexOf(name),
  };
  final problems = <ImportProblem>[];
  final entries = <ImportEntry>[];

  for (final row in data) {
    String f(String name) {
      final i = col[name]!;
      return i >= 0 && i < row.fields.length ? _unescape(row.fields[i]) : '';
    }

    void problem(String reason) =>
        problems.add(ImportProblem([row.number], reason));

    final date = pastedToday == null
        ? _parseDate(f('日期').trim())
        : parseLenientDate(f('日期'), pastedToday);
    if (date == null) {
      problem('看不懂日期（請用 2026-12-02 這種格式）');
      continue;
    }
    final type = switch (f('類型').trim()) {
      '支出' => TransactionType.expense,
      '收入' => TransactionType.income,
      '轉帳' => TransactionType.transfer,
      _ => null,
    };
    if (type == null) {
      problem('類型應該是「支出」、「收入」或「轉帳」');
      continue;
    }
    final amountText = pastedToday == null
        ? f('金額').trim().replaceAll(',', '').replaceAll(r'$', '')
        : normalizeAmountText(f('金額'));
    final value = double.tryParse(amountText);
    final amount = value?.round();
    if (amount == null) {
      problem('看不懂金額');
      continue;
    }
    if (amount <= 0) {
      problem('金額要大於 0（支出也寫正數，由「類型」分辨）');
      continue;
    }
    final account = f('帳戶').trim();
    if (account.isEmpty) {
      problem('沒有帳戶');
      continue;
    }
    final category = f('分類').trim();
    final toAccount = f('轉入帳戶').trim();
    if (type == TransactionType.transfer) {
      if (toAccount.isEmpty) {
        problem('轉帳要有轉入帳戶');
        continue;
      }
      if (toAccount == account) {
        problem('轉出與轉入帳戶相同');
        continue;
      }
    } else if (category.isEmpty) {
      problem('沒有分類');
      continue;
    }
    final transfer = type == TransactionType.transfer;
    // 選填的「轉入金額」欄：不同幣別的帳戶之間轉帳時，轉入帳戶收到的金額。
    final toValue = col.containsKey('轉入金額') && col['轉入金額']! >= 0
        ? double.tryParse(
            pastedToday == null
                ? f('轉入金額').trim().replaceAll(',', '')
                : normalizeAmountText(f('轉入金額')),
          )
        : null;
    entries.add(
      ImportEntry(
        type: type,
        date: date,
        amount: amount,
        account: account,
        toAccount: transfer ? toAccount : null,
        category: transfer ? null : category,
        subcategory: transfer ? null : _nullIfEmpty(f('子分類').trim()),
        note: f('備註').trim(),
        rows: [row.number],
        foreignAmount: value,
        toForeignAmount: transfer ? toValue : null,
      ),
    );
  }
  return _finish(
    pastedToday == null ? ImportSource.xiaojizhang : ImportSource.screenshot,
    entries,
    problems,
    0,
    0,
  );
}

/// 匯出時，以 = + - @ 開頭的文字前面加了單引號（防止 Excel 當成公式），匯入時拿掉。
String _unescape(String value) =>
    value.length >= 2 && value[0] == "'" && '=+-@'.contains(value[1])
    ? value.substring(1)
    : value;

// ─── 共用 ─────────────────────────────────────────────────

/// 接受 `2026/11/08`、`2026-11-08`、`2026/1/5`。
String? _parseDate(String text) {
  final m = RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})$').firstMatch(text);
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final date = DateTime(y, mo, d);
  // DateTime 會自動進位（2 月 30 日變成 3 月 2 日），進位了就是不存在的日期。
  if (date.year != y || date.month != mo || date.day != d) return null;
  return toDateKey(date);
}

String? _nullIfEmpty(String text) => text.isEmpty ? null : text;

/// 全形的數字和符號換成半形（０→0、／→/、．→.、，→,、－→-）。
String toHalfWidth(String text) => String.fromCharCodes([
  for (final c in text.runes)
    c >= 0xFF01 && c <= 0xFF5E
        ? c - 0xFEE0
        : c == 0x3000
        ? 0x20
        : c,
]);

/// 寬鬆的金額：拿掉 NT$、NTD、TWD、\$、元、千分位、空白，全形換半形。
String normalizeAmountText(String text) =>
    toHalfWidth(text)
        .replaceAll(RegExp(r'NT\$|NTD|TWD|[$元,\s]', caseSensitive: false), '');

/// 寬鬆的日期，回傳 `YYYY-MM-DD`：
///
/// - `2026-12-02`、`2026/12/2`、`2026.12.2`、`2026年12月2日`
/// - 民國年 `115/12/02`（三位數的年份加 1911）
/// - 沒有年份的 `12/2`、`12月2日`：用今年；比 [today] 晚就是去年的
///   （例如 1 月初貼上去年 12 月底的帳單）
String? parseLenientDate(String text, DateTime today) {
  final t = toHalfWidth(text).trim().replaceAll(' ', '');
  final full = RegExp(r'^(\d{3,4})[/.\-年](\d{1,2})[/.\-月](\d{1,2})日?$')
      .firstMatch(t);
  if (full != null) {
    var y = int.parse(full[1]!);
    if (y < 1000) y += 1911;
    return _validDate(y, int.parse(full[2]!), int.parse(full[3]!));
  }
  final short = RegExp(r'^(\d{1,2})[/.\-月](\d{1,2})日?$').firstMatch(t);
  if (short == null) return null;
  final mo = int.parse(short[1]!), d = int.parse(short[2]!);
  final thisYear = _validDate(today.year, mo, d);
  if (thisYear == null) {
    // 2/29：今年沒有，可能是去年（閏年）的
    return _validDate(today.year - 1, mo, d);
  }
  return thisYear.compareTo(toDateKey(today)) > 0
      ? _validDate(today.year - 1, mo, d)
      : thisYear;
}

String? _validDate(int y, int mo, int d) {
  final date = DateTime(y, mo, d);
  if (date.year != y || date.month != mo || date.day != d) return null;
  return toDateKey(date);
}

/// 最後的共同步驟：檢查名稱長度、排成從舊到新、算指紋。
ParsedImport _finish(
  ImportSource source,
  List<ImportEntry> parsed,
  List<ImportProblem> problems,
  int zeroFees,
  int converted,
) {
  final valid = <ImportEntry>[];
  for (final e in parsed) {
    final tooLong =
        e.account.length > maxAccountNameLength ||
        (e.toAccount?.length ?? 0) > maxAccountNameLength ||
        (e.category?.length ?? 0) > maxCategoryNameLength ||
        (e.subcategory?.length ?? 0) > maxCategoryNameLength;
    if (tooLong) {
      problems.add(
        ImportProblem(
          e.rows,
          '名稱太長（帳戶最多 $maxAccountNameLength 個字，分類最多 $maxCategoryNameLength 個字）',
        ),
      );
    } else {
      valid.add(e);
    }
  }

  // 舊記帳 App 的檔案是新的在前，同一天內也是後記的在前：整個倒過來，
  // 同一天的紀錄就會照當初記帳的順序寫入。
  final ordered =
      valid.length > 1 && valid.first.date.compareTo(valid.last.date) > 0
      ? valid.reversed.toList()
      : valid;
  // 依日期排序；同一天的維持原本的先後（Dart 的 sort 不保證這一點，所以把原本的位置當第二個條件）。
  final indexed = ordered.indexed.toList()
    ..sort((a, b) {
      final byDate = a.$2.date.compareTo(b.$2.date);
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });

  final seen = <String, int>{};
  final entries = [
    for (final (_, e) in indexed)
      () {
        final content = jsonEncode([
          e.type.name,
          e.date,
          e.amount,
          e.account,
          e.toAccount,
          e.category,
          e.subcategory,
          e.note,
        ]);
        final n = seen.update(content, (v) => v + 1, ifAbsent: () => 1);
        return e._withKeys(content, '${source.name}:$content#$n');
      }(),
  ];
  problems.sort((a, b) => a.rows.first.compareTo(b.rows.first));
  return ParsedImport(
    source: source,
    entries: entries,
    problems: problems,
    zeroFeeRows: zeroFees,
    convertedRows: converted,
  );
}
