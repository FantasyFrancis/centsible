import 'package:material_ui/material_ui.dart';

/// 輸入子分類名稱的對話框（新增、改名共用）。
///
/// 按「儲存」時呼叫 [onSubmit]；它丟出 [ArgumentError] 時（例如名稱重複），
/// 錯誤訊息顯示在輸入框下方，對話框不關閉，使用者可以直接修改。
/// 成功時回傳 [onSubmit] 的結果；取消時回傳 null。
Future<T?> showSubcategoryNameDialog<T>(
  BuildContext context, {
  required String title,
  String initialName = '',
  required Future<T> Function(String name) onSubmit,
}) {
  return showDialog<T>(
    context: context,
    builder: (_) => _NameDialog<T>(
      title: title,
      initialName: initialName,
      onSubmit: onSubmit,
    ),
  );
}

class _NameDialog<T> extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initialName,
    required this.onSubmit,
  });

  final String title;
  final String initialName;
  final Future<T> Function(String name) onSubmit;

  @override
  State<_NameDialog<T>> createState() => _NameDialogState<T>();
}

class _NameDialogState<T> extends State<_NameDialog<T>> {
  late final _controller = TextEditingController(text: widget.initialName);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      final result = await widget.onSubmit(_controller.text);
      if (mounted) Navigator.of(context).pop(result);
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(() {
          _error = '${e.message}';
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const Key('subcategory-name'),
        controller: _controller,
        autofocus: true,
        maxLength: 20,
        decoration: InputDecoration(labelText: '名稱', errorText: _error),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _saving ? null : _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _saving ? null : _submit,
          child: const Text('儲存'),
        ),
      ],
    );
  }
}
