import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:suiyin_ledger/src/data/database.dart';
import 'package:suiyin_ledger/src/data/database_provider.dart';
import 'package:suiyin_ledger/src/features/settings/settings_screen.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

class FakePathProvider extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      Directory.systemTemp.path;
}

/// 设置页「数据」分组里的可跳转菜单项（应统一具备 图标 + 箭头）。
const List<String> kNavigableTitles = [
  // 三十六期 F3：预算管理并入设置
  '预算管理',
  '分类管理',
  '标签管理',
  '图标管理',
  '周期规则',
  '余额体检',
  '备份与恢复',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PathProviderPlatform.instance = FakePathProvider();

  late AppDatabase db;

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
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  /// 取指定标题的 SoftListTile widget（直接读取构造参数，锁死语义）。
  SoftListTile tileNamed(WidgetTester tester, String title) {
    return tester
        .widgetList<SoftListTile>(find.byType(SoftListTile))
        .firstWhere((t) => t.title == title);
  }

  /// 指定标题所在行的 finder。
  Finder tileFinder(String title) => find.ancestor(
        of: find.text(title),
        matching: find.byType(SoftListTile),
      );

  testWidgets('设置页可完整渲染，且「数据」分组的可跳转菜单项齐全', (tester) async {
    await pumpSettings(tester);

    for (final title in kNavigableTitles) {
      expect(tileFinder(title), findsOneWidget, reason: '缺少菜单项：$title');
    }
  });

  testWidgets('可跳转菜单项均带图标（icon 非空）', (tester) async {
    await pumpSettings(tester);

    for (final title in kNavigableTitles) {
      expect(
        tileNamed(tester, title).icon,
        isNotNull,
        reason: '$title 缺少图标',
      );
    }
  });

  testWidgets('可跳转菜单项均显示尾部箭头（showChevron 为 true）', (tester) async {
    await pumpSettings(tester);

    for (final title in kNavigableTitles) {
      expect(
        tileNamed(tester, title).showChevron,
        isTrue,
        reason: '$title 应显示尾部箭头',
      );
    }
  });

  testWidgets('可跳转菜单项实际渲染出 chevron_right 图标', (tester) async {
    await pumpSettings(tester);

    for (final title in kNavigableTitles) {
      expect(
        find.descendant(
          of: tileFinder(title),
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsOneWidget,
        reason: '$title 应渲染右侧箭头',
      );
    }
  });

  testWidgets('余额体检项具备图标与箭头（用户反馈回归锁）', (tester) async {
    await pumpSettings(tester);

    final tile = tileNamed(tester, '余额体检');
    expect(tile.icon, Icons.fact_check_outlined, reason: '余额体检应保留图标');
    expect(tile.showChevron, isTrue, reason: '余额体检应显示箭头');
    expect(
      find.descendant(
        of: tileFinder('余额体检'),
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsOneWidget,
    );
  });
}
