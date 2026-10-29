import 'package:csv/csv.dart';
import 'package:drift/drift.dart';

import '../../data/balance_calculator.dart';
import '../../data/database.dart';

/// 导入/导出期望的 CSV 列头（与 ExportService.exportCsv 一致）。
const List<String> kCsvColumns = [
  '账本', '账户', '类型', '分类', '标签', '金额(元)', '日期', '备注', '附件',
];

/// 缺失也不阻断导入的可选列（仅提示性说明，不致命）。
const List<String> _kCsvOptionalColumns = ['附件', '标签'];

const Map<String, String> _kTypeToCode = {
  '支出': 'expense',
  '收入': 'income',
  '转账': 'transfer',
  '调账': 'adjust',
  'expense': 'expense',
  'income': 'income',
  'transfer': 'transfer',
  'adjust': 'adjust',
};

/// 导入 CSV 单行：line 为 CSV 文件行号（首行 header 从 1 开始，数据从 2 开始）。
class CsvImportRow {
  CsvImportRow({required this.line, required this.raw, this.parseError});

  final int line;

  /// 解析后的行字段（键为列头）。
  final Map<String, String> raw;

  /// 校验/导入失败原因；null 表示该行成功。
  String? parseError;

  bool get hasError => parseError != null;
}

/// 解析/导入结果。
class CsvImportResult {
  CsvImportResult({required this.rows, required this.header});

  final List<CsvImportRow> rows;
  final List<String> header;

  /// 列头不匹配提示（仅缺可选列时非致命）。
  String? headerError;

  /// 统计计数。
  int total = 0;
  int ok = 0;
  int skipped = 0;
  int autoAccounts = 0;
  int autoCategories = 0;

  /// 任一导入行带附件值时置 true（附件列暂不支持）。
  bool attachmentNote = false;
}

/// 解析导入 CSV：剥除 BOM、兼容 CRLF、处理引号转义/引号内逗号、首行做列头。
/// - 首行 BOM（\uFEFF）剥除（Excel 导出带 BOM）；
/// - 首行 = header；不匹配期望列时记录 headerError「列头不匹配」，
///   但允许缺失可选列（附件/标签），提示性 error 不致命。
CsvImportResult parseCsv(String content) {
  var text = content;
  if (text.startsWith('\uFEFF')) {
    text = text.substring(1);
  }
  // 引号转义/引号内逗号/CRLF 由 csv 包 autoDetect 行分隔自动处理。
  final converted = Csv(
    autoDetect: true,
    dynamicTyping: false,
    skipEmptyLines: true,
  ).decode(text);
  final rows = [
    for (final row in converted)
      if (!_isEmptyRow(row)) [for (final cell in row) '$cell'],
  ];

  if (rows.isEmpty) {
    return CsvImportResult(rows: const [], header: const []);
  }

  final header = [for (final cell in rows.first) cell.trim()];
  final result = CsvImportResult(rows: [], header: header);

  if (!_sameHeaders(header, kCsvColumns)) {
    final missing = kCsvColumns.where((c) => !header.contains(c)).toList();
    final requiredMissing =
        missing.where((c) => !_kCsvOptionalColumns.contains(c)).toList();
    if (requiredMissing.isEmpty) {
      result.headerError =
          '列头不匹配（仅缺失可选列 ${missing.join('/')}，可继续导入）';
    } else {
      result.headerError = '列头不匹配（缺失 ${requiredMissing.join('/')}）';
    }
  }

  for (var i = 1; i < rows.length; i++) {
    final cells = rows[i];
    final raw = <String, String>{};
    for (var c = 0; c < header.length; c++) {
      raw[header[c]] = c < cells.length ? cells[c] : '';
    }
    result.rows.add(CsvImportRow(line: i + 1, raw: raw));
  }
  return result;
}

bool _sameHeaders(List<String> actual, List<String> expected) {
  if (actual.length != expected.length) return false;
  for (var i = 0; i < actual.length; i++) {
    if (actual[i] != expected[i]) return false;
  }
  return true;
}

bool _isEmptyRow(List<dynamic> row) {
  if (row.isEmpty) return true;
  for (final cell in row) {
    if ('$cell'.trim().isNotEmpty) return false;
  }
  return true;
}

/// 静态行校验（可在导入前预览逐行标错）。
class CsvRowValidator {
  const CsvRowValidator._();

  static final RegExp _datePattern = RegExp(
    r'^\d{4}-\d{2}-\d{2}( \d{2}:\d{2}(:\d{2})?)?$',
  );

  /// 校验单行：返回 null 表示通过，否则返回错误原因。
  static String? validateRow(Map<String, String> raw) {
    final amountText = (raw['金额(元)'] ?? '').trim();
    if (amountText.isEmpty) return '金额缺失';
    final amount = parseAmount(amountText);
    if (amount == null) return '金额格式错误（无法解析数字）';
    if (amount <= 0) return '金额必须大于 0';

    final dateText = (raw['日期'] ?? '').trim();
    if (dateText.isEmpty) return '日期缺失';
    if (!_isValidDatetime(dateText)) {
      return '日期格式错误（应为 yyyy-MM-dd 或 yyyy-MM-dd HH:mm）';
    }

    final typeText = (raw['类型'] ?? '').trim();
    if (typeText.isEmpty) return '类型缺失';
    if (!_kTypeToCode.containsKey(typeText)) {
      return '类型未知（应为 支出/收入/转账/调账）';
    }

    final accountText = (raw['账户'] ?? '').trim();
    if (accountText.isEmpty) return '账户缺失';

    return null;
  }

  /// 金额解析：去除千分位逗号后转 double，失败返回 null。
  static double? parseAmount(String text) {
    return double.tryParse(text.replaceAll(',', '').trim());
  }

  static DateTime? parseDatetime(String text) {
    return DateTime.tryParse(text.trim().replaceFirst(' ', 'T'));
  }

  /// 严格校验：格式命中 + 解析后年月日时分秒与输入回读一致（防止溢出日被归一化）。
  static bool _isValidDatetime(String text) {
    final trimmed = text.trim();
    if (!_datePattern.hasMatch(trimmed)) return false;
    final date = DateTime.tryParse(trimmed.replaceFirst(' ', 'T'));
    if (date == null) return false;

    final datePart = trimmed.substring(0, 10);
    final parts = datePart.split('-');
    final year = int.parse(parts[0]);
    final month = int.parse(parts[1]);
    final day = int.parse(parts[2]);
    if (date.year != year || date.month != month || date.day != day) {
      return false;
    }

    if (trimmed.length > 10) {
      final timeParts = trimmed.substring(11).split(':');
      final hour = int.parse(timeParts[0]);
      final minute = int.parse(timeParts[1]);
      final second = timeParts.length > 2 ? int.parse(timeParts[2]) : 0;
      if (date.hour != hour || date.minute != minute) return false;
      if (timeParts.length > 2 && date.second != second) return false;
    }
    return true;
  }
}

/// 执行导入：账户/分类按名查找，找不着自动创建；失败行跳过不中断。
class CsvImporter {
  CsvImporter(this.db);

  final AppDatabase db;

  /// 每批写入条数（三十九期 F3：批量事务，避免逐行 await 写库）。
  static const int writeBatchSize = 200;

  /// 逐行处理 rows 并返回统计（total/ok/skipped/autoAccounts/autoCategories）。
  ///
  /// 三十九期 F3：
  /// - [onProgress]：每 [writeBatchSize] 行回调一次（processed, total）；
  /// - [isCancelled]：返回 true 时**在行首**停止（已写入的批已提交，保留）；
  /// - 写入改为每 200 行一个事务批量插入，口径/统计不变。
  Future<CsvImportResult> importRows(
    AppDatabase db,
    List<Map<String, String>> rows, {
    required int journalId,
    void Function(int processed, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final result = CsvImportResult(rows: [], header: const []);
    result.total = rows.length;

    final buffer = <TransactionsCompanion>[];
    Future<void> flushBuffer() async {
      if (buffer.isEmpty) return;
      final batch = List<TransactionsCompanion>.of(buffer);
      buffer.clear();
      await db.transaction(() async {
        await db.batch((b) => b.insertAll(db.transactions, batch));
      });
    }

    var lastReported = 0;
    void report(int processed) {
      if (processed == lastReported) return; // 去重（末尾行恰好是批次边界时）
      if (onProgress != null &&
          (processed % writeBatchSize == 0 || processed == rows.length)) {
        lastReported = processed;
        onProgress(processed, rows.length);
      }
    }

    final accounts = await _loadAccounts(journalId);
    final categories = await _loadCategories(journalId);
    final affectedAccountIds = <int>{};

    for (var i = 0; i < rows.length; i++) {
      if (isCancelled?.call() ?? false) {
        break;
      }
      final line = i + 2;
      final raw = rows[i];
      final row = CsvImportRow(line: line, raw: raw);
      result.rows.add(row);

      final validationError = CsvRowValidator.validateRow(raw);
      if (validationError != null) {
        row.parseError = validationError;
        result.skipped++;
        continue;
      }

      try {
        final accountName = (raw['账户'] ?? '').trim();
        var account = accounts[accountName];
        if (account == null) {
          final id = await db.into(db.accounts).insert(
                AccountsCompanion.insert(
                  journalId: journalId,
                  name: accountName,
                  type: 'cash',
                  initialBalance: const Value(0),
                  balance: const Value(0),
                ),
              );
          account = await (db.select(db.accounts)
                ..where((t) => t.id.equals(id)))
              .getSingle();
          accounts[accountName] = account;
          result.autoAccounts++;
        }

        int? categoryId;
        final categoryText = (raw['分类'] ?? '').trim();
        if (categoryText.isNotEmpty) {
          var category = categories[categoryText];
          if (category == null) {
            final typeCode = _kTypeToCode[(raw['类型'] ?? '').trim()]!;
            final id = await db.into(db.categories).insert(
                  CategoriesCompanion.insert(
                    journalId: journalId,
                    name: categoryText,
                    type: typeCode == 'income' ? 'income' : 'expense',
                  ),
                );
            category = await (db.select(db.categories)
                  ..where((t) => t.id.equals(id)))
                .getSingle();
            categories[categoryText] = category;
            result.autoCategories++;
          }
          categoryId = category.id;
        }

        if ((raw['附件'] ?? '').trim().isNotEmpty) {
          result.attachmentNote = true;
        }

        final amount = CsvRowValidator.parseAmount(raw['金额(元)']!)!;
        final typeCode = _kTypeToCode[(raw['类型'] ?? '').trim()]!;
        final datetime = CsvRowValidator.parseDatetime(raw['日期']!);
        if (datetime == null) {
          throw StateError('日期解析失败');
        }
        final now = DateTime.now();
        buffer.add(
          TransactionsCompanion.insert(
            journalId: journalId,
            accountId: account.id,
            type: typeCode,
            amount: (amount * 100).round(),
            categoryId: Value(categoryId),
            datetime: datetime,
            note: Value(raw['备注'] ?? ''),
            createdAt: now,
            updatedAt: now,
            version: const Value(1),
          ),
        );
        if (buffer.length >= writeBatchSize) {
          await flushBuffer();
        }
        affectedAccountIds.add(account.id);
        result.ok++;
      } catch (e) {
        row.parseError = '导入失败：$e';
        result.skipped++;
      }
      report(i + 1);
    }
    await flushBuffer();
    report(rows.length);

    for (final accountId in affectedAccountIds) {
      await recalcAccountBalances(db, accountId);
    }
    return result;
  }

  Future<Map<String, Account>> _loadAccounts(int journalId) async {
    final rows = await (db.select(db.accounts)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    return {for (final row in rows) row.name: row};
  }

  Future<Map<String, Category>> _loadCategories(int journalId) async {
    final rows = await (db.select(db.categories)
          ..where((t) => t.journalId.equals(journalId)))
        .get();
    return {for (final row in rows) row.name: row};
  }
}