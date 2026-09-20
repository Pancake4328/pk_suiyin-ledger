import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/shared/ui/category_name_dialog.dart';

void main() {
  testWidgets('输入名称并点创建 → 返回去空格后的名称', (tester) async {
    String? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => ElevatedButton(
          onPressed: () async {
            result = await showCategoryNameDialog(context: ctx, isSubCategory: false);
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  交通  ');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(result, '交通');
  });

  testWidgets('取消 → 返回 null', (tester) async {
    String? result = 'x';
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => ElevatedButton(
          onPressed: () async {
            result = await showCategoryNameDialog(context: ctx, isSubCategory: true);
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('空名称点创建 → 返回 null', (tester) async {
    String? result = 'x';
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => ElevatedButton(
          onPressed: () async {
            result = await showCategoryNameDialog(context: ctx, isSubCategory: false);
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
