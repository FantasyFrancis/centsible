import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../data/database.dart';
import '../../data/import/ai_prompt.dart';
import '../../data/import/import_parser.dart';
import '../../data/import/import_service.dart';
import '../../providers.dart';
import '../common/adaptive.dart';
import 'import_page.dart';
import 'import_preview_page.dart';

/// 剪貼簿。包一層，測試時換成記憶體裡的版本。
abstract class ClipboardPort {
  Future<void> copy(String text);
  Future<String?> paste();
}

class SystemClipboard implements ClipboardPort {
  const SystemClipboard();

  @override
  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  @override
  Future<String?> paste() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;
}

final clipboardProvider = Provider<ClipboardPort>(
  (ref) => const SystemClipboard(),
);

/// 「更多 → 截圖匯入」（階段 13）：複製指令 → 到 AI 聊天 App 貼上指令和截圖 →
/// 把 AI 回覆的 CSV 貼回來 → 原本的匯入預覽。
class ScreenshotImportPage extends ConsumerStatefulWidget {
  const ScreenshotImportPage({super.key});

  @override
  ConsumerState<ScreenshotImportPage> createState() =>
      _ScreenshotImportPageState();
}

class _ScreenshotImportPageState extends ConsumerState<ScreenshotImportPage> {
  final _reply = TextEditingController();
  int? _accountId;
  bool _busy = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  List<Account> get _accounts => [
    for (final a in ref.watch(allAccountsProvider).value ?? const <Account>[])
      if (!a.isArchived) a,
  ];

  Account? get _account =>
      _accounts.where((a) => a.id == _accountId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = _accounts;
    // 指令要用到分類清單：先 watch，複製時 read 才有資料。
    ref.watch(categoriesProvider(CategoryType.expense));
    ref.watch(categoriesProvider(CategoryType.income));
    ref.watch(subcategoriesProvider);
    ref.watch(accountAliasesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('截圖匯入')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Card(
              key: const Key('shot-privacy'),
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.privacy_tip_outlined,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '截圖和指令會傳給你使用的 AI 公司。指令裡有你的帳戶名稱和'
                        '帳號末碼（如果有填）。傳之前，建議先裁掉或塗掉卡號、餘額和姓名；'
                        '帳號留末幾碼就夠了，認得出是哪個帳戶。',
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const _Step(
              number: 1,
              title: '選帳戶，複製指令',
              text: '指令裡有你的分類清單，AI 只會用這些分類。',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: DropdownButtonFormField<int>(
                key: const Key('shot-account'),
                initialValue: _accountId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '這批截圖是哪個帳戶的'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                      value: a.id,
                      child: Text(a.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (id) => setState(() => _accountId = id),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    key: const Key('shot-copy'),
                    onPressed: _account == null ? null : _copyPrompt,
                    icon: const Icon(Icons.copy),
                    label: const Text('複製指令'),
                  ),
                  OutlinedButton(
                    key: const Key('shot-show-prompt'),
                    onPressed: _account == null ? null : _showPrompt,
                    child: const Text('看指令內容'),
                  ),
                ],
              ),
            ),
            const _Step(
              number: 2,
              title: '到 AI 聊天 App',
              text:
                  '例如 ChatGPT、Gemini 或 Claude：貼上指令，附上截圖（可以一次好幾張）後送出。'
                  'AI 會回覆一段 CSV，把它複製下來。',
            ),
            const _Step(
              number: 3,
              title: '貼上 AI 的回覆',
              text: 'CSV 前後的說明文字不用刪，會自動略過。',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                key: const Key('shot-reply'),
                controller: _reply,
                minLines: 4,
                maxLines: 10,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: InputDecoration(
                  hintText: '日期,類型,分類,子分類,帳戶,轉入帳戶,金額,備註\n…',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    key: const Key('shot-paste'),
                    tooltip: '貼上',
                    icon: const Icon(Icons.content_paste),
                    onPressed: _paste,
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton(
                key: const Key('shot-preview'),
                onPressed: _busy || _reply.text.trim().isEmpty
                    ? null
                    : _preview,
                child: const Text('下一步：預覽'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _prompt() {
    final account = _account!;
    final expense = ref.read(categoriesProvider(CategoryType.expense)).value;
    final income = ref.read(categoriesProvider(CategoryType.income)).value;
    final subs = ref.read(subcategoriesProvider).value ?? const {};
    List<Category> visible(List<Category>? list) => [
      for (final c in list ?? const <Category>[])
        if (!c.isHidden) c,
    ];
    return buildAiPrompt(
      AiPromptInput(
        account: account.name,
        otherAccounts: [for (final a in _accounts) a.name],
        accountIdentifiers: () {
          final names = {for (final a in _accounts) a.id: a.name};
          final map = <String, List<String>>{};
          for (final alias
              in ref.read(accountAliasesProvider).value ?? const []) {
            if (names[alias.accountId] case final name?) {
              map.putIfAbsent(name, () => []).add(alias.alias);
            }
          }
          return map;
        }(),
        expenseCategories: visible(expense),
        incomeCategories: visible(income),
        subcategories: {
          for (final MapEntry(:key, :value) in subs.entries)
            key: [
              for (final s in value)
                if (!s.isHidden) s,
            ],
        },
        today: ref.read(todayProvider),
      ),
    );
  }

  Future<void> _copyPrompt() async {
    await ref.read(clipboardProvider).copy(_prompt());
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已複製指令，貼到 AI 聊天 App，再附上截圖')));
  }

  Future<void> _showPrompt() {
    final prompt = _prompt();
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('指令內容'),
        scrollable: true,
        content: SelectableText(prompt, key: const Key('shot-prompt-text')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('關閉'),
          ),
        ],
      ),
    );
  }

  Future<void> _paste() async {
    final text = await ref.read(clipboardProvider).paste();
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('剪貼簿裡沒有文字')));
      return;
    }
    setState(() => _reply.text = text);
  }

  Future<void> _preview() async {
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final ImportPreview preview;
    try {
      final parsed = parsePastedImport(
        _reply.text,
        today: ref.read(todayProvider),
      );
      preview = await ref.read(importServiceProvider).preview(parsed);
    } on ImportFormatException catch (e) {
      if (mounted) setState(() => _busy = false);
      return _message('無法匯入', e.message);
    }
    if (!mounted) return;
    setState(() => _busy = false);

    if (preview.entries.isEmpty) {
      final problems = preview.parsed.problems.length;
      return _message(
        '沒有新的紀錄',
        preview.alreadyImported > 0
            ? '這些紀錄（${formatMoney(preview.alreadyImported)} 筆）之前都匯入過了。'
            : '沒有可以匯入的紀錄${problems == 0 ? '' : '（$problems 列無法辨識）'}。',
      );
    }
    final account = _account;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ImportPreviewPage(
          preview: preview,
          fileName: account == null ? '截圖匯入' : '截圖：${account.name}',
        ),
      ),
    );
  }

  Future<void> _message(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.text});

  final int number;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 12,
            child: Text('$number', style: theme.textTheme.labelMedium),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleSmall),
                ),
                Text(text, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
