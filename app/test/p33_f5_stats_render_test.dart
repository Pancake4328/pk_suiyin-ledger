import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/settings/stats_screen.dart';
import 'package:suiyin_ledger/src/features/transactions/recurrence.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';

import 'support/render_helper.dart';

/// 三十三期 F5 渲染核验输出（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p33_render';

ThemeData _cjkTheme(ThemeData base) => base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: cjkFontFamily,
        fontFamilyFallback: const [latinFontFamily],
      ),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
          fontFamily: cjkFontFamily,
          fontFamilyFallback: const [latinFontFamily],
        ),
      ),
    );

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  String appRoot() {
    if (File('pubspec.yaml').existsSync()) return '.';
    if (File('app/pubspec.yaml').existsSync()) return 'app';
    return '.';
  }

  group('三十三期 F5 源码锁：只聚合不读明细', () {
    test('聚合层只用 count/sum/min/max/group by，不整表读取流水', () {
      final src = File(
        '${appRoot()}/lib/src/features/settings/stats_service.dart',
      ).readAsStringSync();
      expect(src.contains('groupBy('), isTrue);
      expect(src.contains('.count()'), isTrue);
      expect(src.contains('db.select(db.transactions).get()'), isFalse,
          reason: '不得整表读取流水明细');
      expect(src.contains('transactionsControllerProvider'), isFalse);
    });

    test('页面不加载全量流水，只用 StatsService', () {
      final src = File(
        '${appRoot()}/lib/src/features/settings/stats_screen.dart',
      ).readAsStringSync();
      expect(src.contains('StatsService('), isTrue);
      expect(src.contains('transactionsControllerProvider'), isFalse,
          reason: '页面不得触发全量流水加载');
    });

    test('设置页含「统计信息」入口', () {
      final src = File(
        '${appRoot()}/lib/src/features/settings/settings_screen.dart',
      ).readAsStringSync();
      expect(src.contains("title: '统计信息'"), isTrue);
      expect(src.contains('StatsScreen('), isTrue);
    });
  });

  group('三十三期 F5 渲染核验', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int journalId;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting();
      await db.delete(db.txTags).go();
      await db.delete(db.transactions).go();
      await db.delete(db.categories).go();
      await db.delete(db.accounts).go();
      await db.delete(db.journals).go();
      await db.delete(db.users).go();
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      await container
          .read(authControllerProvider.notifier)
          .register('p33-f5r', 'pw');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      journalId = journals.currentJournalId!;

      final accA = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId, name: '现金', type: 'cash'));
      final accB = await db.into(db.accounts).insert(AccountsCompanion.insert(
          journalId: journalId, name: '招商银行储蓄卡', type: 'savings'));
      final catFood = await db.into(db.categories).insert(
          CategoriesCompanion.insert(
              journalId: journalId,
              name: '餐饮',
              type: 'expense',
              icon: const Value('material:restaurant')));
      final catMilkTea = await db.into(db.categories).insert(
          CategoriesCompanion.insert(
              journalId: journalId,
              name: '奶茶',
              type: 'expense',
              parentId: Value(catFood)));
      final catTransport = await db.into(db.categories).insert(
          CategoriesCompanion.insert(
              journalId: journalId,
              name: '交通',
              type: 'expense',
              icon: const Value('material:directions_bus')));
      final catSalary = await db.into(db.categories).insert(
          CategoriesCompanion.insert(
              journalId: journalId,
              name: '工资',
              type: 'income',
              icon: const Value('material:payments')));

      Future<void> tx(DateTime dt, String type, int amount, int? cat, int acc,
          {Recurrence? rec}) async {
        final now = DateTime.now();
        await db.into(db.transactions).insert(TransactionsCompanion.insert(
              journalId: journalId,
              accountId: acc,
              type: type,
              amount: amount,
              categoryId: Value(cat),
              datetime: dt,
              recurrence: Value(rec == null ? null : jsonEncode(rec.toJson())),
              createdAt: now,
              updatedAt: now,
              version: const Value(1),
            ));
      }

      // 跨 3 个月的数据（2026-07 ~ 2026-09，当前 2026-09）。
      await tx(DateTime(2026, 7, 3, 9), 'expense', 12000, catFood, accA);
      await tx(DateTime(2026, 7, 18, 9), 'expense', 8000, catMilkTea, accA);
      await tx(DateTime(2026, 8, 6, 9), 'income', 1500000, catSalary, accB);
      await tx(DateTime(2026, 8, 20, 9), 'expense', 35000, catTransport, accB);
      await tx(DateTime(2026, 9, 2, 9), 'expense', 4200, catFood, accA);
      await tx(DateTime(2026, 9, 8, 9), 'expense', 2500, catMilkTea, accA);
      await tx(DateTime(2026, 9, 12, 9), 'income', 1500000, catSalary, accB);
      await tx(DateTime(2026, 9, 15, 9), 'adjust', 50000, null, accA);
      // 一条周期源规则
      await tx(DateTime(2026, 6, 1, 8), 'expense', 300000, catFood, accA,
          rec: const Recurrence(freq: 'monthly', day: 1, auto: true));
    });

    tearDown(() async {
      container.dispose();
      await db.close();
    });

    testWidgets('统计信息页出图（中文可读）', (tester) async {
      final file = await renderToPng(
        tester,
        UncontrolledProviderScope(
          container: container,
          child: Theme(
            data: _cjkTheme(AppTheme.light(Colors.teal)),
            child: const StatsScreen(),
          ),
        ),
        '$_outDir/p33_f5_stats.png',
        size: const Size(420, 2600),
      );
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(1000));
      expect(tester.takeException(), isNull);
    });
  });
}
