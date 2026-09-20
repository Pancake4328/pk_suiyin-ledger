import 'package:flutter/material.dart';

/// 「新建分类 / 子分类」名称输入对话框。
/// 返回去掉首尾空格的名称；取消或空名称返回 null。
Future<String?> showCategoryNameDialog({
  required BuildContext context,
  required bool isSubCategory,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _CategoryNameDialog(isSubCategory: isSubCategory),
  );
}

class _CategoryNameDialog extends StatefulWidget {
  const _CategoryNameDialog({required this.isSubCategory});

  final bool isSubCategory;

  @override
  State<_CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<_CategoryNameDialog> {
  final _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isSubCategory ? '新建子分类' : '新建一级分类'),
      content: TextField(
        controller: _nameCtrl,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: '名称',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('创建'),
        ),
      ],
    );
  }
}
