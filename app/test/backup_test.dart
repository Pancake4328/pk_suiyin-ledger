import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/import_export/backup_service.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';
import 'package:suiyin_ledger/src/features/transactions/attachment_store.dart';
import 'package:suiyin_ledger/src/features/transactions/transactions_providers.dart';

class FakePathProviderPlatform extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProviderPlatform();

  late AppDatabase db;
  late Directory attDir;
  late AttachmentStore store;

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
    attDir = await Directory.systemTemp.createTemp('backup_att_');
    store = AttachmentStore(db, dirProvider: () async => attDir.path);
  });

  tearDown(() async {
    await db.close();
    try {
      await attDir.delete(recursive: true);
    } catch (_) {}
  });

  Future<Map<String, dynamic>> seed() async {
    final container = makeContainer();
    final auth = container.read(authControllerProvider.notifier);
    await auth.register('backup-user', 'pw123');
    final journals = container.read(journalsControllerProvider.notifier);
    await journals.load();
    final journalId = journals.currentJournalId!;
    final accounts = container.read(accountsControllerProvider.notifier);
    final cash = await accounts.create(
      journalId: journalId,
      name: '现金',
      type: 'cash',
      initialBalance: 100000000,
    );
    await accounts.create(journalId: journalId, name: '银行', type: 'bank');
    final categories = container.read(categoriesControllerProvider.notifier);
    final food = await categories.create(
      journalId: journalId,
      name: '餐饮',
      icon: '🍜',
      type: 'expense',
    );
    final tx = container.read(transactionsControllerProvider.notifier);
    final t1 = await tx.add(
      journalId: journalId,
      accountId: cash.id,
      type: 'expense',
      amount: 15000,
      categoryId: food.id,
      datetime: DateTime(2026, 8, 15, 12, 30),
      note: '中午吃饭',
    );
    await tx.add(
      journalId: journalId,
      accountId: cash.id,
      type: 'income',
      amount: 80000,
      datetime: DateTime(2026, 8, 16, 10),
      note: '工资',
    );
    await tx.add(
      journalId: journalId,
      accountId: cash.id,
      type: 'expense',
      amount: 2000,
      categoryId: food.id,
      datetime: DateTime(2026, 8, 17, 8),
      note: '早餐',
    );
    container.dispose();

    final att1 = await store.saveBytes(
      'demo1.png',
      Uint8List.fromList(utf8.encode('attach-one-bytes')),
    );
    final att2 = await store.saveBytes(
      'demo2.jpg',
      Uint8List.fromList(utf8.encode('attach-two-bytes')),
    );
    await store.attachToTx(att1.id, t1.id);
    await store.attachToTx(att2.id, t1.id);
    return {'journalId': journalId, 'tx1': t1, 'accountCash': cash, 'food': food};
  }

  group('ZIP 备份/恢复（M3.10）', () {
    test('导出：zip 内含 data.json 与 attachments/ 两个附件文件', () async {
      await seed();
      final backup = BackupService(db);
      final bytes = await backup.exportBackup();

      expect(bytes, isNotEmpty);
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = [for (final f in archive.files) f.name];
      expect(names, contains('data.json'));
      final attEntries = names
          .where((n) => n.startsWith('attachments/'))
          .toList();
      expect(attEntries, hasLength(2));
      expect(attEntries.any((n) => n.endsWith('demo1.png')), true);
      expect(attEntries.any((n) => n.endsWith('demo2.jpg')), true);
    });

    test('恢复：新库清库重灌 → 流水数/附件数/字段/附件文件一致', () async {
      final seedInfo = await seed();

      final backup = BackupService(db);
      final bytes = await backup.exportBackup();

      final db2 = AppDatabase.forTesting();
      final restoreDir =
          await Directory.systemTemp.createTemp('backup_restore_');
      try {
        final restore = BackupService(db2,
            dirProvider: () async => restoreDir.path);
        final result = await restore.restoreBackup(bytes);

        expect(result.transactions, 3);
        expect(result.attachments, 2);
        expect(result.warnings, isEmpty);

        final txRows = await db2.select(db2.transactions).get();
        expect(txRows, hasLength(3));
        final expense = txRows.singleWhere(
            (t) => t.note == '中午吃饭' && t.type == 'expense');
        expect(expense.amount, 15000);
        expect(expense.categoryId, seedInfo['food'].id);
        expect(expense.note, '中午吃饭');
        expect(expense.datetime, DateTime(2026, 8, 15, 12, 30));
        final income = txRows.singleWhere((t) => t.type == 'income');
        expect(income.amount, 80000);
        expect(income.note, '工资');

        expect(await db2.select(db2.users).get(), hasLength(1));
        expect(await db2.select(db2.journals).get(), hasLength(1));
        expect(await db2.select(db2.accounts).get(), hasLength(2));
        expect(await db2.select(db2.categories).get(), hasLength(1));

        final attRows = await db2.select(db2.attachments).get();
        expect(attRows, hasLength(2));
        for (final a in attRows) {
          expect(a.localPath, isNotNull);
          expect(a.localPath, startsWith(restoreDir.path));
          final file = File(a.localPath!);
          expect(await file.exists(), true);
          final onDisk = await file.readAsBytes();
          final expected = a.filename == 'demo1.png'
              ? utf8.encode('attach-one-bytes')
              : utf8.encode('attach-two-bytes');
          expect(onDisk, expected);
        }

        final tx1 = await (db2.select(db2.transactions)
              ..where((t) => t.id.equals(seedInfo['tx1'].id)))
            .getSingle();
        final tx1Atts = (db2.select(db2.attachments)
              ..where((t) => t.txId.equals(tx1.id)))
            .get();
        expect((await tx1Atts), hasLength(2));
      } finally {
        await db2.close();
        try {
          await restoreDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('卡面：导出/恢复后 cardFace 字节与遮罩不透明度均保留（随备份走）', () async {
      final container = makeContainer();
      final auth = container.read(authControllerProvider.notifier);
      await auth.register('face-backup', 'pw123');
      final journals = container.read(journalsControllerProvider.notifier);
      await journals.load();
      final journalId = journals.currentJournalId!;
      final face = Uint8List.fromList([1, 3, 5, 7, 9, 11, 13]);
      final strip = Uint8List.fromList([2, 4, 6, 8, 10]);
      await container.read(accountsControllerProvider.notifier).create(
            journalId: journalId,
            name: '卡面账户',
            type: 'savings',
            cardFace: face,
            cardFaceOpacity: 42,
            cardFaceStrip: strip,
          );
      container.dispose();

      final bytes = await BackupService(db).exportBackup();

      final db2 = AppDatabase.forTesting();
      final restoreDir =
          await Directory.systemTemp.createTemp('backup_face_');
      try {
        await BackupService(db2, dirProvider: () async => restoreDir.path)
            .restoreBackup(bytes);
        final account = await db2.select(db2.accounts).getSingle();
        expect(account.name, '卡面账户');
        expect(account.cardFace, face);
        expect(account.cardFaceOpacity, 42, reason: '遮罩不透明度随备份走');
        expect(account.cardFaceStrip, strip, reason: '列表行背景横条随备份走');
      } finally {
        await db2.close();
        try {
          await restoreDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('防穿越：恶意条目只取 basename，不写出目录外', () async {
      final db2 = AppDatabase.forTesting();
      final restoreDir =
          await Directory.systemTemp.createTemp('backup_escape_');
      try {
        final evilBytes = Uint8List.fromList(utf8.encode('evil'));
        final json = jsonEncode({
          'version': 1,
          'exportedAt': DateTime(2026, 8, 20).toIso8601String(),
          'data': {
            'users': [
              {'id': 1, 'username': 'u', 'passwordEnc': 'x',
                'cloudId': null, 'createdAt': '2026-08-20T00:00:00'},
            ],
            'journals': [
              {'id': 1, 'ownerUserId': 1, 'name': 'j', 'icon': '📒',
                'color': null, 'note': null, 'isDefault': true,
                'budgetEnabled': true, 'createdAt': '2026-08-20T00:00:00'},
            ],
            'accounts': [],
            'categories': [],
            'tags': [],
            'transactions': [],
            'txTags': [],
            'attachments': [
              {'id': 1, 'txId': null, 'filename': 'evil',
                'mime': 'application/octet-stream', 'localPath': '../../evil',
                'webBlobKey': null, 'size': 4},
            ],
            'budgets': [],
            'goals': [],
          },
        });
        final jsonBytes = Uint8List.fromList(utf8.encode(json));
        final archive = Archive()
          ..addFile(ArchiveFile('data.json', jsonBytes.length, jsonBytes))
          ..addFile(ArchiveFile('attachments/evil', evilBytes.length, evilBytes))
          ..addFile(ArchiveFile('../evil.txt', evilBytes.length, evilBytes))
          ..addFile(ArchiveFile('attachments/../../evil', evilBytes.length, evilBytes));
        final encoded = Uint8List.fromList(ZipEncoder().encode(archive) ?? []);

        final restore = BackupService(db2,
            dirProvider: () async => restoreDir.path);
        final result = await restore.restoreBackup(encoded);

        expect(result.transactions, 0);
        expect(result.attachments, 1);
        // 安全写入目录内（仅 basename）
        expect(await File('${restoreDir.path}/evil').exists(), true);
        // 防穿越：目录外不得出现文件
        expect(await File('${restoreDir.parent.path}/evil').exists(), false);
        expect(await File('${restoreDir.parent.path}/evil.txt').exists(), false);
      } finally {
        await db2.close();
        try {
          await restoreDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('版本校验：version=99 → warning 且不中断', () async {
      await seed();
      final backup = BackupService(db);
      final bytes = await backup.exportBackup();

      final archive = ZipDecoder().decodeBytes(bytes);
      final dataFile = archive.files.firstWhere((f) => f.name == 'data.json');
      final map = jsonDecode(utf8.decode(_content(dataFile)))
          as Map<String, dynamic>;
      map['version'] = 99;
      final newJson = Uint8List.fromList(utf8.encode(jsonEncode(map)));
      final rebuilt = Archive();
      for (final f in archive.files) {
        rebuilt.addFile(f.name == 'data.json'
            ? ArchiveFile('data.json', newJson.length, newJson)
            : ArchiveFile(f.name, _content(f).length, _content(f)));
      }
      final evilEncoded =
          Uint8List.fromList(ZipEncoder().encode(rebuilt) ?? []);

      final db2 = AppDatabase.forTesting();
      final restoreDir =
          await Directory.systemTemp.createTemp('backup_version_');
      try {
        final restore = BackupService(db2,
            dirProvider: () async => restoreDir.path);
        final result = await restore.restoreBackup(evilEncoded);
        expect(result.transactions, 3);
        expect(result.attachments, 2);
        expect(result.warnings, hasLength(1));
        final versionWarning =
            result.warnings.singleWhere((w) => w.contains('版本 99'));
        expect(versionWarning, contains('版本 99'));
      } finally {
        await db2.close();
        try {
          await restoreDir.delete(recursive: true);
        } catch (_) {}
      }
    });

    test('缺少 data.json → 抛 StateError', () async {
      final archive = Archive()
        ..addFile(ArchiveFile('only.txt', 3, Uint8List.fromList([1, 2, 3])));
      final encoded = Uint8List.fromList(ZipEncoder().encode(archive) ?? []);
      final backup = BackupService(db);
      expect(() => backup.restoreBackup(encoded), throwsStateError);
    });
  });
}

Uint8List _content(ArchiveFile f) {
  final c = f.content;
  if (c is Uint8List) return c;
  return Uint8List.fromList(c as List<int>);
}