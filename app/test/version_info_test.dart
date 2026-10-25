import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/changelog.dart';
import 'package:suiyin_ledger/src/features/settings/about_screen.dart';
import 'package:suiyin_ledger/src/features/settings/version_info_screen.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

/// 二十四期 F6-3：版本信息页渲染、当前版本高亮、关于页入口可达。
void main() {
  Widget wrap(Widget child) => MaterialApp(home: child);

  testWidgets('版本信息页：按版本倒序渲染全部更新条目（新增/修复）',
      (tester) async {
    // 视口需高于全部渠道日志的总高度，保证懒加载 ListView 会构建到最后一张卡
    // （三十三期 1.5.8 公测版日志完整列举后总高进一步增加，故由 9200 抬高到 12000）。
    tester.view.physicalSize = const Size(400, 12000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      wrap(const VersionInfoScreen(versionOverride: '1.3.0', buildOverride: '119')),
    );
    await tester.pumpAndSettle();

    expect(find.text('版本信息'), findsOneWidget);
    // 每个版本卡片都出现（同版本多渠道会渲染多张，故用 findsWidgets）。
    for (final e in kChangelog) {
      expect(find.textContaining('v${e.version} ·'), findsWidgets,
          reason: '缺少版本卡片 ${e.version}');
    }
    expect(find.text('新增'), findsWidgets);
    expect(find.text('修复'), findsWidgets);

    // 倒序：1.3.0 卡片应排在最早的 1.0.1 卡片之前
    // （2026-10-25 渠道日志口径修正：生效文件 = alpha 源，只含 alpha 记录，
    //  最早一条为 1.0.1 内测版；原断言取 1.0.0 正式版，已随口径调整）。
    final y130 = tester.getTopLeft(find.textContaining('v1.3.0 · 内测版')).dy;
    final y101 = tester.getTopLeft(find.textContaining('v1.0.1 · 内测版')).dy;
    expect(y130, lessThan(y101));

    expect(tester.takeException(), isNull);
  });

  testWidgets('更新日志条目无空文本且全部渲染出来', (tester) async {
    // 视口需覆盖全部渠道日志总高，否则懒加载不会构建末尾条目。
    tester.view.physicalSize = const Size(400, 12000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      wrap(const VersionInfoScreen(versionOverride: '9.9.9')),
    );
    await tester.pumpAndSettle();

    for (final release in kChangelog) {
      for (final item in [...release.added, ...release.fixed]) {
        expect(item.trim(), isNotEmpty, reason: '${release.version} 存在空要点');
        // 同版本多渠道可能存在相同要点，故用 findsWidgets（至少渲染一次）。
        expect(find.text('· $item'), findsWidgets,
            reason: '${release.version} 未渲染要点：$item');
      }
    }
  });

  testWidgets('当前版本存在时高亮「当前版本」', (tester) async {
    // 1.3.0 卡片位于 1.5.5 完整日志之后，视口需足够大才会被构建。
    tester.view.physicalSize = const Size(400, 12000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      wrap(const VersionInfoScreen(versionOverride: '1.3.0', buildOverride: '119')),
    );
    await tester.pumpAndSettle();

    // 顶部区块标题 + 1.3.0 卡片高亮徽标 = 2 处。
    expect(find.text('当前版本'), findsNWidgets(2));
    expect(find.text('v1.3.0'), findsOneWidget, reason: '顶部当前版本号');
  });

  testWidgets('当前版本不在日志中时不显示高亮徽标', (tester) async {
    tester.view.physicalSize = const Size(400, 4000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      wrap(const VersionInfoScreen(versionOverride: '9.9.9')),
    );
    await tester.pumpAndSettle();

    expect(find.text('当前版本'), findsOneWidget, reason: '仅顶部区块标题，无徽标');
  });

  testWidgets('关于页「版本号」可点进入版本信息页', (tester) async {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrap(const AboutScreen()));
    await tester.pumpAndSettle();

    final versionTile = find.ancestor(
      of: find.text('版本号'),
      matching: find.byType(SoftListTile),
    );
    expect(versionTile, findsOneWidget);
    await tester.tap(versionTile);
    await tester.pumpAndSettle();

    expect(find.byType(VersionInfoScreen), findsOneWidget);
    expect(find.text('更新日志'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
