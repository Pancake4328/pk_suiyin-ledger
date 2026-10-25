import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/data/changelog.dart';
import 'package:suiyin_ledger/src/features/settings/about_screen.dart';
import 'package:suiyin_ledger/src/features/settings/version_info_screen.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

/// 二十四期 F6-3 建立；**三十四期 F2 重构**：
/// 不再用「撑到 12000 的超高视口」逼懒加载 ListView 全量构建，
/// 改为**按数据驱动滚动断言**（scrollUntilVisible）—— 新增日志无需改视口。
void main() {
  Widget wrap(Widget child) => MaterialApp(home: child);

  String channelLabel(String channel) => switch (channel) {
        'alpha' => '内测版',
        'beta' => '公测版',
        _ => '正式版',
      };

  /// 常规手机视口（不再依赖"日志总高度"）。
  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// 只向下滚动直到目标出现（滚动方向固定 → 同时隐含"自上而下顺序"语义）。
  Future<void> scrollTo(WidgetTester tester, Finder finder, {String? reason}) async {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 400,
    );
    expect(finder, findsWidgets, reason: reason);
  }

  testWidgets('版本信息页：全部版本卡片按倒序可达（滚动断言，不依赖全屏渲染）',
      (tester) async {
    usePhoneViewport(tester);
    await tester.pumpWidget(
      wrap(const VersionInfoScreen(versionOverride: '9.9.9')),
    );
    await tester.pumpAndSettle();

    expect(find.text('版本信息'), findsOneWidget);
    expect(find.text('更新日志'), findsOneWidget);

    // kChangelog 是倒序数据；逐条向下滚动即可断言"每张卡片都存在且顺序不倒"。
    // 若某张卡片在更早位置（顺序错乱），向下滚动永远找不到 → 断言失败。
    for (final e in kChangelog) {
      await scrollTo(
        tester,
        find.textContaining('v${e.version} · ${channelLabel(e.channel)}'),
        reason: '缺少版本卡片 v${e.version}（${e.channel}）',
      );
    }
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
    usePhoneViewport(tester);
    await tester.pumpWidget(
      wrap(const VersionInfoScreen(versionOverride: '9.9.9')),
    );
    await tester.pumpAndSettle();

    // 顶部区块标题「当前版本」= 1 处；没有任何卡片的 action 徽标。
    expect(find.text('当前版本'), findsOneWidget);
    expect(find.text('9.9.9'), findsNothing);
    expect(find.text('v9.9.9'), findsOneWidget, reason: '顶部当前版本号');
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
