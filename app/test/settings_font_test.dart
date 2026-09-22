import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';
import 'package:suiyin_ledger/src/shared/ui/soft_list_tile.dart';

/// 二十四期 F3-1：设置域字号令牌（基准 = 分类管理页）与共享组件取值锁死。
void main() {
  group('AppTokens 字号令牌（基准值）', () {
    test('分组标题 / 条目 / 副标题 / 尾部数值 与分类管理基准一致', () {
      expect(AppTokens.fontGroupTitle, 13);
      expect(AppTokens.fontGroupSubtitle, 11.5);
      expect(AppTokens.fontTileTitle, 14.5);
      expect(AppTokens.fontTileTitleDense, 13.5);
      expect(AppTokens.fontTileSubtitle, 12);
      expect(AppTokens.fontTrailingValue, 14);
    });

    test('层级大小关系：分组标题 < 条目标题；紧凑标题 < 条目标题', () {
      expect(AppTokens.fontGroupTitle, lessThan(AppTokens.fontTileTitle));
      expect(
        AppTokens.fontTileTitleDense,
        lessThan(AppTokens.fontTileTitle),
      );
      expect(AppTokens.fontTileSubtitle, lessThan(AppTokens.fontTileTitle));
    });
  });

  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('SoftListTile：标题=fontTileTitle、副标题=fontTileSubtitle',
      (tester) async {
    await tester.pumpWidget(wrap(const SoftListTile(
      title: '条目标题',
      subtitle: '条目副标题',
    )));
    expect(
      tester.widget<Text>(find.text('条目标题')).style!.fontSize,
      AppTokens.fontTileTitle,
    );
    expect(
      tester.widget<Text>(find.text('条目副标题')).style!.fontSize,
      AppTokens.fontTileSubtitle,
    );
  });

  testWidgets('SoftListTile(dense)：标题=fontTileTitleDense', (tester) async {
    await tester.pumpWidget(wrap(const SoftListTile(
      title: '紧凑标题',
      dense: true,
    )));
    expect(
      tester.widget<Text>(find.text('紧凑标题')).style!.fontSize,
      AppTokens.fontTileTitleDense,
    );
  });

  testWidgets('SoftGroupCard：分组标题=fontGroupTitle、分组副标题=fontGroupSubtitle',
      (tester) async {
    await tester.pumpWidget(wrap(const SoftGroupCard(
      title: '分组标题',
      subtitle: '分组副标题',
      children: [Text('子项')],
    )));
    expect(
      tester.widget<Text>(find.text('分组标题')).style!.fontSize,
      AppTokens.fontGroupTitle,
    );
    expect(
      tester.widget<Text>(find.text('分组副标题')).style!.fontSize,
      AppTokens.fontGroupSubtitle,
    );
  });
}
