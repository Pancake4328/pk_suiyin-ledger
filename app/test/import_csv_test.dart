import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/data/database_provider.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_controller.dart';
import 'package:bookkeeping_app/src/features/accounts/accounts_providers.dart';
import 'package:bookkeeping_app/src/features/auth/auth_controller.dart';
import 'package:bookkeeping_app/src/features/auth/auth_providers.dart';
import 'package:bookkeeping_app/src/features/categories/categories_controller.dart';
import 'package:bookkeeping_app/src/features/categories/categories_providers.dart';
import 'package:bookkeeping_app/src/features/import_export/csv_parser.dart';
import 'package:bookkeeping_app/src/features/journals/journals_controller.dart';
import 'package:bookkeeping_app/src/features/journals/journals_providers.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class FakePathProviderPlatform extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => '${Directory.systemTemp.path}/';

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      '${Directory.systemTemp.path}/';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProviderPlatform();

  late AppDatabase db;
  late ProviderContainer container;
  late AuthController auth;
  late JournalsController journals;
  late AccountsController accounts;
  late CategoriesController categories;
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.attachments).go();
    await db.delete(db.transactions).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
    accounts = container.read(accountsControllerProvider.notifier);
    categories = container.read(categoriesControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('import-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  Map<String, String> baseRow() => {
        '账户': '现金',
        '类型': '支出',
        '金额(元)': '10',
        '日期': '2026-08-15',
      };

  group('CSV 导入（M3.3）', () {
    test('parseCsv：BOM 剥除 + 引号内逗号 + 列头完全匹配', () {
      final content = '\uFEFF账本,账户,类型,分类,标签,金额(元),日期,备注,附件\n'
          '默认账本,现金,支出,餐饮,出差,150.00,2026-08-15 12:30,'
          '"中午,加餐",photo.png\n';
      final result = parseCsv(content);
      expect(result.header.first, '账本');
      expect(result.header, kCsvColumns);
      expect(result.headerError, isNull);
      expect(result.rows, hasLength(1));
      expect(result.rows.first.line, 2);
      expect(result.rows.first.raw['账户'], '现金');
      expect(result.rows.first.raw['类型'], '支出');
      expect(result.rows.first.raw['金额(元)'], '150.00');
      expect(result.rows.first.raw['备注'], '中午,加餐');
      expect(result.rows.first.raw['附件'], 'photo.png');
    });

    test('parseCsv：缺少可选列（附件/标签）→ 提示性错误不致命，行仍解析', () {
      final content = '账本,账户,类型,分类,金额(元),日期,备注\n'
          '默认账本,现金,支出,餐饮,10.50,2026-08-16,午餐\n';
      final result = parseCsv(content);
      expect(result.headerError, isNotNull);
      expect(result.headerError, contains('可继续导入'));
      expect(result.rows, hasLength(1));
      expect(result.rows.first.raw['金额(元)'], '10.50');
    });

    test('parseCsv：缺少必选列（分类）→ 列头不匹配（致命提示）', () {
      final content = '账本,账户,类型,金额(元),日期\n'
          '默认账本,现金,支出,10.50,2026-08-16\n';
      final result = parseCsv(content);
      expect(result.headerError, isNotNull);
      expect(result.headerError, contains('列头不匹配'));
      expect(result.headerError, isNot(contains('可继续导入')));
    });

    test('validateRow：金额空/0/负数/非数字报错，千分位金额通过', () {
      expect(
        CsvRowValidator.validateRow({...baseRow(), '金额(元)': ''}),
        '金额缺失',
      );
      expect(
        CsvRowValidator.validateRow({...baseRow(), '金额(元)': '0'}),
        contains('金额'),
      );
      expect(
        CsvRowValidator.validateRow({...baseRow(), '金额(元)': '-5'}),
        contains('金额'),
      );
      expect(
        CsvRowValidator.validateRow({...baseRow(), '金额(元)': 'abc'}),
        contains('金额'),
      );
      expect(
        CsvRowValidator.validateRow({...baseRow(), '金额(元)': '1,234.56'}),
        isNull,
      );
    });

    test('validateRow：日期格式错误 / 账户缺失 / 类型缺失', () {
      expect(
        CsvRowValidator.validateRow({...baseRow(), '日期': '2026/08/15'}),
        contains('日期'),
      );
      expect(
        CsvRowValidator.validateRow({...baseRow(), '日期': '2026-08-32'}),
        contains('日期'),
      );
      expect(
        CsvRowValidator.validateRow({...baseRow(), '日期': ''}),
        contains('日期'),
      );
      final noAccount = Map<String, String>.from(baseRow())..remove('账户');
      expect(CsvRowValidator.validateRow(noAccount), '账户缺失');
      final noType = Map<String, String>.from(baseRow())..remove('类型');
      expect(CsvRowValidator.validateRow(noType), '类型缺失');
      final noAmount = Map<String, String>.from(baseRow())..remove('金额(元)');
      expect(CsvRowValidator.validateRow(noAmount), '金额缺失');
    });

    test('importRows：5正确+2金额错+2账户自动建+1分类自动建 → 统计与落库正确', () async {
      await register();
      await accounts.create(
        journalId: journalId,
        name: '现金',
        type: 'cash',
        initialBalance: 10000,
      );
      await categories.create(
        journalId: journalId,
        name: '餐饮',
        type: 'expense',
      );

      Map<String, String> row(
        String account,
        String category,
        String type,
        String amount,
        String date,
        String note,
      ) =>
          {
            '账户': account,
            '类型': type,
            '金额(元)': amount,
            '日期': date,
            '备注': note,
            '分类': category,
          };

      final rows = <Map<String, String>>[
        row('现金', '餐饮', '支出', '10.00', '2026-08-01', '正确1'),
        row('现金', '餐饮', '支出', '20.00', '2026-08-02', '正确2'),
        row('现金', '餐饮', '支出', '30.00', '2026-08-03 09:30', '正确3'),
        row('现金', '餐饮', '收入', '40.00', '2026-08-04', '正确4'),
        row('现金', '', '调账', '5.00', '2026-08-05', '正确5'),
        row('现金', '餐饮', '支出', '0', '2026-08-06', '金额错1'),
        row('现金', '餐饮', '支出', '-5', '2026-08-07', '金额错2'),
        row('新账户A', '餐饮', '支出', '60.00', '2026-08-08', '账户自动建1'),
        row('新账户B', '餐饮', '支出', '70.00', '2026-08-09', '账户自动建2'),
        row('现金', '新分类', '支出', '80.00', '2026-08-10', '分类自动建'),
      ];

      final result = await CsvImporter(db).importRows(
        db,
        rows,
        journalId: journalId,
      );

      expect(result.total, 10);
      expect(result.ok, 8);
      expect(result.skipped, 2);
      expect(result.autoAccounts, 2);
      expect(result.autoCategories, 1);

      final skipRows = result.rows.where((r) => r.hasError).toList();
      expect(skipRows, hasLength(2));
      expect(skipRows.every((r) => r.parseError!.contains('金额')), isTrue);

      final txCount = await (db.selectOnly(db.transactions)
            ..addColumns([db.transactions.id.count()]))
          .map((r) => r.read(db.transactions.id.count())!)
          .getSingle();
      expect(txCount, 8);

      final accountNames = (await (db.select(db.accounts)
            ..where((t) => t.journalId.equals(journalId)))
          .get())
          .map((a) => a.name)
          .toList();
      expect(accountNames, containsAll(['现金', '新账户A', '新账户B']));

      final categoryNames = (await (db.select(db.categories)
            ..where((t) => t.journalId.equals(journalId)))
          .get())
          .map((c) => c.name)
          .toList();
      expect(categoryNames, containsAll(['餐饮', '新分类']));

      final expense = await (db.select(db.transactions)
            ..where((t) => t.note.equals('正确1')))
          .getSingle();
      expect(expense.type, 'expense');
      expect(expense.amount, 1000);

      final income = await (db.select(db.transactions)
            ..where((t) => t.note.equals('正确4')))
          .getSingle();
      expect(income.type, 'income');
      expect(income.amount, 4000);

      final newCategory = await (db.select(db.categories)
            ..where((t) => t.name.equals('新分类')))
          .getSingle();
      expect(newCategory.type, 'expense');

      final autoAccount = await (db.select(db.accounts)
            ..where((t) => t.name.equals('新账户A')))
          .getSingle();
      expect(autoAccount.type, 'cash');
      expect(autoAccount.initialBalance, 0);
    });

    test('importRows：导入行含附件值 → attachmentNote 置 true', () async {
      await register();
      await accounts.create(
        journalId: journalId,
        name: '现金',
        type: 'cash',
      );
      final rows = <Map<String, String>>[
        {
          '账户': '现金',
          '类型': '支出',
          '金额(元)': '10',
          '日期': '2026-08-15',
          '附件': 'photo.png',
        },
      ];
      final result = await CsvImporter(db).importRows(
        db,
        rows,
        journalId: journalId,
      );
      expect(result.ok, 1);
      expect(result.attachmentNote, isTrue);
    });
  });
}