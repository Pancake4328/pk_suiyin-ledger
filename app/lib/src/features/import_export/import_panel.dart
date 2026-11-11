import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database_provider.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/progress_dialog.dart';
import '../../shared/data_revision.dart';
import '../accounts/accounts_providers.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_providers.dart';
import '../goals/goals_providers.dart';
import '../journals/journals_providers.dart';
import '../transactions/transactions_providers.dart';
import 'csv_parser.dart';

/// 导入 CSV 预览面板：选文件 → 预览前 10 条 + 逐行错误明细 → 确认导入。
class ImportPanel extends ConsumerStatefulWidget {
  const ImportPanel({super.key});

  @override
  ConsumerState<ImportPanel> createState() => _ImportPanelState();
}

class _ImportPanelState extends ConsumerState<ImportPanel> {
  static const int _previewLimit = 10;

  CsvImportResult? _parsed;
  bool _importing = false;

  Future<void> _pickFile() async {
    PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile(dialogTitle: '选择 CSV 文件');
    } catch (e) {
      if (mounted) { showAppToast(context, '选择文件失败：$e'); }
      return;
    }
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      if (mounted) { showAppToast(context, '文件内容为空'); }
      return;
    }
    final content = utf8.decode(bytes, allowMalformed: true);
    setState(() => _parsed = parseCsv(content));
  }

  Future<void> _import() async {
    final parsed = _parsed;
    if (parsed == null || parsed.rows.isEmpty) return;

    final journalController =
        ref.read(journalsControllerProvider.notifier);
    final journalId = journalController.currentJournalId;
    if (journalId == null) {
      showAppToast(context, '未选择账本，无法导入');
      return;
    }

    final validCount = parsed.rows.where((r) => r.parseError == null).length;
    final invalidCount = parsed.rows.length - validCount;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认导入'),
        content: Text(
          '共 ${parsed.rows.length} 行：可导入 $validCount 行，跳过 $invalidCount 行。\n'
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

    if (!mounted) return;
    setState(() => _importing = true);
    try {
      final db = ref.read(databaseProvider);
      // 三十九期 F3：统一进度对话框（条数/百分比/速率/ETA，可取消）
      final result = await runWithProgressDialog<CsvImportResult?>(
        context,
        title: '正在导入',
        task: (report) => CsvImporter(db).importRows(
          db,
          [for (final row in parsed.rows) row.raw],
          journalId: journalId,
          onProgress: (processed, total) =>
              report.update(processed, total: total, stage: '写入流水'),
          isCancelled: () => report.isCancelled,
        ),
      );

      // 导入直接写库，联动刷新主页可见数据（取消时也已写入部分，需要刷新）
      if (mounted) {
        await ref.read(accountsControllerProvider.notifier).load();
        await ref.read(transactionsControllerProvider.notifier).loadInitial();
        await ref.read(budgetsControllerProvider.notifier).load();
        await ref.read(goalsControllerProvider.notifier).load();
        await ref.read(categoriesControllerProvider.notifier).load();
        ref.read(dataRevisionProvider.notifier).bump(); // 四十期 F2
      }
      if (!mounted) return;
      if (result == null) {
        showAppToast(context, '已取消导入（已写入的数据保留）');
        return;
      }
      final attachmentNote =
          result.attachmentNote ? '\n附件列暂不支持（已忽略附件数据）' : '';
      showAppToast(context, '导入完成：成功 ${result.ok} / 跳过 ${result.skipped} / '
            '自动建账户 ${result.autoAccounts} / 自动建分类 '
            '${result.autoCategories}$attachmentNote',);
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, '导入失败：$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = _parsed;
    return Scaffold(
      appBar: AppBar(
        title: const Text('导入 CSV'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconBubbleButton(
              icon: Icons.upload_file,
              tooltip: '选择文件',
              onTap: _pickFile,
            ),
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
          const Icon(Icons.upload_file, size: 56),
          const SizedBox(height: 12),
          const Text('选择 CSV 文件开始导入（列头需与导出一致）'),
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

  Widget _buildPreview(CsvImportResult parsed) {
    final errorRows = parsed.rows.where((r) => r.hasError).toList();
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
          '共 ${parsed.rows.length} 行，预览前 ${shown.length} 行：',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Divider(),
        for (final row in shown)
          ListTile(
            dense: true,
            leading: Text(
              '行${row.line}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            title: Text(_rowSummary(row.raw)),
            subtitle: Text(_rowStatusText(row)),
            trailing: row.hasError
                ? const Icon(Icons.error_outline, color: Colors.red)
                : const Icon(Icons.check_circle_outline,
                    color: Colors.green),
            isThreeLine: false,
          ),
        const Divider(),
        if (errorRows.isNotEmpty)
          ExpansionTile(
            leading: const Icon(Icons.error_outline),
            title: Text('错误明细（${errorRows.length} 条，导入时将跳过）'),
            children: [
              for (final row in errorRows)
                ListTile(
                  dense: true,
                  title: Text('第 ${row.line} 行'),
                  subtitle: Text(row.parseError ?? ''),
                ),
            ],
          )
        else
          const Text(
            '全部行校验通过',
            style: TextStyle(color: Colors.green),
          ),
        const SizedBox(height: 8),
        Text(
          '错误行会在导入时跳过；如需修正，可编辑 CSV 后重新选择文件。',
          style: Theme.of(context).textTheme.bodySmall,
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

  String _rowSummary(Map<String, String> raw) {
    final account = raw['账户'] ?? '';
    final type = raw['类型'] ?? '';
    final amount = raw['金额(元)'] ?? '';
    return '$account · $type · $amount 元';
  }

  String _rowStatusText(CsvImportRow row) {
    if (row.hasError) return '校验失败：${row.parseError}';
    final date = row.raw['日期'] ?? '';
    return '日期 $date';
  }
}