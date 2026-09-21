import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import '../../shared/app_theme.dart';
import '../journals/journals_providers.dart';
import 'csv_parser.dart';
import 'excel_parser.dart';

/// 导入 Excel（.xlsx）预览面板：选文件 → 解析 → 预览前 10 条 → 确认导入。
/// 复用 M3.3 通用导入（账户/分类自动建、失败行跳过）。
class ExcelImportPanel extends ConsumerStatefulWidget {
  const ExcelImportPanel({super.key});

  @override
  ConsumerState<ExcelImportPanel> createState() => _ExcelImportPanelState();
}

class _ExcelImportPanelState extends ConsumerState<ExcelImportPanel> {
  static const int _previewLimit = 10;

  ExcelParseResult? _parsed;
  bool _importing = false;

  Future<void> _pickFile() async {
    final messenger = ScaffoldMessenger.of(context);
    List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles(
        dialogTitle: '选择 Excel 文件（.xlsx）',
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('选择文件失败：$e')));
      return;
    }
    if (picked.isEmpty) return;
    final bytes = await picked.first.readAsBytes();
    if (bytes.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('文件内容为空')));
      return;
    }
    setState(() => _parsed = ExcelBillParser.parse(bytes));
  }

  Future<void> _import() async {
    final messenger = ScaffoldMessenger.of(context);
    final parsed = _parsed;
    if (parsed == null || parsed.rows.isEmpty) return;

    final journalController =
        ref.read(journalsControllerProvider.notifier);
    final journalId = journalController.currentJournalId;
    if (journalId == null) {
      messenger.showSnackBar(const SnackBar(content: Text('未选择账本，无法导入')));
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认导入'),
        content: Text(
          '共 ${parsed.rows.length} 行可导入，'
          '跳过 ${parsed.skippedCount} 行（类型/金额无法解析）。\n'
          '不存在的账户/分类将自动创建。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _importing = true);
    try {
      final db = ref.read(databaseProvider);
      final result = await CsvImporter(db).importRows(
        db,
        [for (final row in parsed.rows) _toGenericRow(row)],
        journalId: journalId,
      );
      if (!mounted) return;
      final totalSkipped = parsed.skippedCount + result.skipped;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '导入完成：成功 ${result.ok} / 跳过 $totalSkipped / '
            '自动建账户 ${result.autoAccounts} / 自动建分类 '
            '${result.autoCategories}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('导入失败：$e')));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Excel 解析行 → CSV 通用行（复用 M3.3 通用导入）。
  Map<String, String> _toGenericRow(Map<String, String> row) {
    final fen = int.tryParse(row['amount'] ?? '') ?? 0;
    return {
      '账户': row['account'] ?? '',
      '类型': row['type'] ?? '',
      '金额(元)': (fen / 100).toStringAsFixed(2),
      '日期': row['datetime'] ?? '',
      '分类': row['categoryName'] ?? '',
      '标签': row['tags'] ?? '',
      '备注': row['note'] ?? '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _parsed;
    return Scaffold(
      appBar: AppBar(
        title: const Text('导入 Excel'),
        actions: [
          IconButton(
            icon: const Icon(Icons.upload_file),
            tooltip: '选择文件',
            onPressed: _pickFile,
          ),
        ],
      ),
      body: parsed == null ? _buildEmpty() : _buildPreview(parsed),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.grid_on, size: 56),
          const SizedBox(height: 12),
          const Text('选择 Excel 文件开始导入（列头需与导出一致，仅支持 .xlsx）'),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _pickFile,
            icon: const Icon(Icons.folder_open),
            label: const Text('选择文件'),
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(ExcelParseResult parsed) {
    final shown = parsed.rows.take(_previewLimit).toList();
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.gapPage,
        vertical: 16,
      ),
      children: [
        if (parsed.headerError != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                parsed.headerError!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ),
        Text(
          '共 ${parsed.rows.length} 行可导入（跳过 ${parsed.skippedCount} 行无法解析），预览前 ${shown.length} 行：',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Divider(),
        for (final row in shown)
          ListTile(
            dense: true,
            leading: Icon(
              row['type'] == 'income'
                  ? Icons.trending_up
                  : Icons.trending_down,
              color: row['type'] == 'income' ? Colors.green : Colors.red,
            ),
            title: Text(_rowSummary(row)),
            subtitle: Text(_rowStatusText(row)),
          ),
        const Divider(),
        const Text(
          '类型/金额无法解析的行会在导入时跳过。',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _importing || parsed.rows.isEmpty ? null : _import,
          icon: _importing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.play_arrow),
          label: const Text('导入'),
        ),
      ],
    );
  }

  String _rowSummary(Map<String, String> row) {
    final account = row['account'] ?? '';
    final type = row['type'] ?? '';
    final amount = row['amount'] ?? '';
    return '$account · $type · ${(int.tryParse(amount) ?? 0) / 100} 元';
  }

  String _rowStatusText(Map<String, String> row) {
    final datetime = row['datetime'] ?? '';
    final categoryName = row['categoryName'] ?? '';
    return '$datetime · $categoryName';
  }
}