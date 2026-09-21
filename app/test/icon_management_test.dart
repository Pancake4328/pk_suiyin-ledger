import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_controller.dart';
import 'package:suiyin_ledger/src/features/accounts/accounts_providers.dart';
import 'package:suiyin_ledger/src/features/auth/auth_controller.dart';
import 'package:suiyin_ledger/src/features/auth/auth_providers.dart';
import 'package:suiyin_ledger/src/features/categories/categories_controller.dart';
import 'package:suiyin_ledger/src/features/categories/categories_providers.dart';
import 'package:suiyin_ledger/src/features/journals/journals_controller.dart';
import 'package:suiyin_ledger/src/features/journals/journals_providers.dart';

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

  late AppDatabase db;
  late ProviderContainer container;
  late AuthController auth;
  late JournalsController journals;
  late int journalId;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    await db.delete(db.txTags).go();
    await db.delete(db.tags).go();
    await db.delete(db.categories).go();
    await db.delete(db.transactions).go();
    await db.delete(db.accounts).go();
    await db.delete(db.journals).go();
    await db.delete(db.users).go();
    container = makeContainer();
    auth = container.read(authControllerProvider.notifier);
    journals = container.read(journalsControllerProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> register() async {
    await auth.register('icon-user', 'pw123');
    await journals.load();
    journalId = journals.currentJournalId!;
  }

  List<CategoryNode> categories() =>
      container.read(categoriesControllerProvider);

  List<AccountBrief> accounts() =>
      container.read(accountsControllerProvider);

  CategoryNode nodeOf(int id) {
    CategoryNode? found;
    void visit(List<CategoryNode> nodes) {
      for (final n in nodes) {
        if (found != null) return;
        if (n.category.id == id) {
          found = n;
          return;
        }
        visit(n.children);
      }
    }

    visit(categories());
    return found!;
  }

  AccountBrief accountOf(int id) =>
      accounts().firstWhere((a) => a.id == id);

  group('图标管理写回（二十二期 F6-3）', () {
    test('【1】分类改图标后，读回已是新值', () async {
      await register();
      final controller =
          container.read(categoriesControllerProvider.notifier);
      final c = await controller.create(
          journalId: journalId, name: '餐饮', type: 'expense');

      final updated = await controller.update(c.id, icon: 'ic_food');

      expect(updated.icon, 'ic_food');
      expect(nodeOf(c.id).category.icon, 'ic_food',
          reason: 'provider 中该分类 icon 应为新值');
    });

    test('【2】分类图标写回不影响名称/类型/排序/父级', () async {
      await register();
      final controller =
          container.read(categoriesControllerProvider.notifier);
      final p = await controller.create(
          journalId: journalId, name: '父级', type: 'expense', sort: 0);
      final c = await controller.create(
          journalId: journalId,
          parentId: p.id,
          name: '子级',
          type: 'expense',
          sort: 5);

      await controller.update(c.id, icon: 'ic_meal');

      final node = nodeOf(c.id).category;
      expect(node.icon, 'ic_meal');
      expect(node.name, '子级', reason: '名称保持原值');
      expect(node.type, 'expense', reason: '类型保持原值');
      expect(node.sort, 5, reason: '排序保持原值');
      expect(node.parentId, p.id, reason: '父级保持原值');
    });

    test('【3】账户改图标后，读回已是新值', () async {
      await register();
      final controller = container.read(accountsControllerProvider.notifier);
      final a = await controller.create(
          journalId: journalId, name: '现金', type: 'cash');

      final updated = await controller.update(a.id, icon: 'ic_wallet');

      expect(updated.icon, 'ic_wallet');
      expect(accountOf(a.id).icon, 'ic_wallet',
          reason: 'provider 中该账户 icon 应为新值');
    });

    test('【4】账户图标写回不影响名称/类型/余额', () async {
      await register();
      final controller = container.read(accountsControllerProvider.notifier);
      final a = await controller.create(
          journalId: journalId,
          name: '储蓄卡',
          type: 'bank',
          initialBalance: 12345,
          icon: '💳');

      await controller.update(a.id, icon: 'ic_bank');

      final brief = accountOf(a.id);
      expect(brief.icon, 'ic_bank');
      expect(brief.name, '储蓄卡', reason: '名称保持原值');
      expect(brief.type, 'bank', reason: '类型保持原值');
      expect(brief.initialBalance, 12345, reason: '初始余额保持原值');
      expect(brief.balance, 12345, reason: '余额保持原值');
    });

    test('【5】历史 emoji 图标仍可读回（不迁移、不破坏旧数据）', () async {
      await register();
      final catController =
          container.read(categoriesControllerProvider.notifier);
      final accController =
          container.read(accountsControllerProvider.notifier);
      final c = await catController.create(
          journalId: journalId, name: '旧分类', type: 'income');
      final a = await accController.create(
          journalId: journalId, name: '旧账户', type: 'cash');

      await catController.update(c.id, icon: '📒');
      await accController.update(a.id, icon: '📒');

      expect(nodeOf(c.id).category.icon, '📒');
      expect(accountOf(a.id).icon, '📒');
    });

    test('【6】重载后仍为持久化值（说明写进了库，而非仅内存）', () async {
      await register();
      final catController =
          container.read(categoriesControllerProvider.notifier);
      final accController =
          container.read(accountsControllerProvider.notifier);
      final c = await catController.create(
          journalId: journalId, name: '持久分类', type: 'expense');
      final a = await accController.create(
          journalId: journalId, name: '持久账户', type: 'cash');

      await catController.update(c.id, icon: 'ic_persist');
      await accController.update(a.id, icon: 'ic_persist');

      await catController.load();
      await accController.load();

      expect(nodeOf(c.id).category.icon, 'ic_persist',
          reason: '分类图标已写库');
      expect(accountOf(a.id).icon, 'ic_persist', reason: '账户图标已写库');
    });
  });
}
