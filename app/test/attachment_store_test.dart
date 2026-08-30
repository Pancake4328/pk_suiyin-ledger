import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bookkeeping_app/src/data/database.dart';
import 'package:bookkeeping_app/src/features/transactions/attachment_store.dart';

void main() {
  group('附件存储（M3.7）', () {
    late AppDatabase db;
    late Directory tmpDir;
    late AttachmentStore store;

    setUp(() async {
      db = AppDatabase.forTesting();
      tmpDir = await Directory.systemTemp.createTemp('att_test_');
      store = AttachmentStore(db, dirProvider: () async => tmpDir.path);
    });

    tearDown(() async {
      await db.close();
      try {
        await tmpDir.delete(recursive: true);
      } catch (_) {}
    });

    test('saveBytes：正常保存 → 库行 + 文件存在', () async {
      final bytes = Uint8List.fromList(utf8.encode('demo-image-bytes'));
      final att = await store.saveBytes('demo.png', bytes);
      expect(att.isRejected, false);
      final file = File(att.path);
      expect(await file.exists(), true);
      expect(await file.length(), bytes.length);
    });

    test('超限（>10MB）→ rejectedReason', () async {
      final big = Uint8List(10 * 1024 * 1024 + 1);
      final att = await store.saveBytes('big.png', big);
      expect(att.isRejected, true);
      expect(att.rejectedReason, contains('10MB'));
    });

    test('attachToTx + listForTx：关联与读取', () async {
      final a1 = await store.saveBytes('a1.png', Uint8List.fromList([1, 2, 3]));
      final a2 = await store.saveBytes('a2.png', Uint8List.fromList([4, 5]));
      expect(a1.isRejected, false);
      expect(a2.isRejected, false);
      await store.attachToTx(a1.id, 1);
      await store.attachToTx(a2.id, 1);
      final list = await store.listForTx(1);
      expect(list.map((a) => a.id), containsAll([a1.id, a2.id]));
      expect(await store.listForTx(2), isEmpty);
    });

    test('delete：库行 + 文件同时消失', () async {
      final att = await store.saveBytes('del.png', Uint8List.fromList([9]));
      await store.delete(att.id);
      expect(await File(att.path).exists(), false);
      final rows = await (db.select(db.attachments)
            ..where((t) => t.id.equals(int.parse(att.id))))
          .get();
      expect(rows, isEmpty);
    });

    test('blob 往返（Web 路径的数据列可写读）', () async {
      final id = await db.into(db.attachments).insert(
            AttachmentsCompanion.insert(
              filename: 'blob.png',
              mime: 'image/png',
              localPath: const Value.absent(),
              webBlobKey: const Value('web://blob'),
              size: const Value(3),
              data: Value(Uint8List.fromList([1, 2, 3])),
            ),
          );
      final row = await (db.select(db.attachments)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      expect(row.data, Uint8List.fromList([1, 2, 3]));
    });
  });
}