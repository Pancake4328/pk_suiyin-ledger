import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

/// 二十七期 F1：统一提示条入口行为测试（替换 / 去重 / 路由清除）。
Widget _harness(Widget home) => MaterialApp(
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appScaffoldMessengerKey,
      navigatorObservers: [appToastRouteObserver],
      home: home,
    );

/// 三十二期 F2：带全局主题（沉底浮动）的测试壳。
Widget _floatingHarness(Widget home) => MaterialApp(
      theme: AppTheme.light(Colors.teal),
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appScaffoldMessengerKey,
      navigatorObservers: [appToastRouteObserver],
      home: home,
    );

void main() {
  testWidgets('新提示立即替换旧提示，不排队', (tester) async {
    await tester.pumpWidget(_harness(const Scaffold(body: SizedBox())));
    final context = tester.element(find.byType(Scaffold));

    showAppToast(context, '第一条');
    await tester.pump();
    expect(find.text('第一条'), findsOneWidget);

    showAppToast(context, '第二条');
    await tester.pump();

    expect(find.text('第二条'), findsOneWidget);
    expect(find.text('第一条'), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('相同文本去重：不重建、不叠加', (tester) async {
    await tester.pumpWidget(_harness(const Scaffold(body: SizedBox())));
    final context = tester.element(find.byType(Scaffold));

    showAppToast(context, '重复文本');
    await tester.pump();
    final first = tester.widget<SnackBar>(find.byType(SnackBar));

    showAppToast(context, '重复文本');
    await tester.pump();
    final second = tester.widget<SnackBar>(find.byType(SnackBar));

    expect(identical(first, second), isTrue, reason: '相同文本应被忽略而非重建');
    expect(find.text('重复文本'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('切换页面（push）自动清除当前提示', (tester) async {
    await tester.pumpWidget(_harness(const Scaffold(body: SizedBox())));
    final context = tester.element(find.byType(Scaffold));

    showAppToast(context, '切页前');
    await tester.pump();
    expect(find.text('切页前'), findsOneWidget);

    appNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('第二页')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('第二页'), findsOneWidget);
    expect(find.text('切页前'), findsNothing);
  });

  testWidgets('返回（pop）自动清除当前提示', (tester) async {
    await tester.pumpWidget(_harness(const Scaffold(body: SizedBox())));
    appNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('第二页')),
      ),
    );
    await tester.pumpAndSettle();

    final secondContext = tester.element(find.text('第二页'));
    showAppToast(secondContext, '返回前');
    await tester.pump();
    expect(find.text('返回前'), findsOneWidget);

    appNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    expect(find.text('返回前'), findsNothing);
  });

  testWidgets('路由清除后相同文本可再次显示（去重已重置）', (tester) async {
    await tester.pumpWidget(_harness(const Scaffold(body: SizedBox())));
    final context = tester.element(find.byType(Scaffold));

    showAppToast(context, '可重复');
    await tester.pump();
    expect(find.text('可重复'), findsOneWidget);

    appNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('第二页')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('可重复'), findsNothing);

    final secondContext = tester.element(find.text('第二页'));
    showAppToast(secondContext, '可重复');
    await tester.pump();
    expect(find.text('可重复'), findsOneWidget);
  });

  // 三十二期 F2：共享层「底部避让」能力。
  group('p32-F2 底部避让', () {
    testWidgets('默认不传 bottomInset：完全保持既有沉底行为（无自定义 margin）',
        (tester) async {
      await tester.pumpWidget(_floatingHarness(const Scaffold(body: SizedBox())));
      final context = tester.element(find.byType(Scaffold));

      showAppToast(context, '默认提示');
      await tester.pump();

      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.margin, isNull, reason: '默认不改变浮动提示的默认外边距');
      expect(bar.behavior, isNull, reason: '不改行为（仍由主题决定沉底浮动）');
    });

    testWidgets('传入 bottomInset：仅上抬（底部外边距加大，水平/外观不变）',
        (tester) async {
      await tester
          .pumpWidget(_floatingHarness(const Scaffold(body: SizedBox())));
      final context = tester.element(find.byType(Scaffold));

      showAppToast(context, '上抬提示', bottomInset: 70);
      await tester.pump();

      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      final margin = bar.margin! as EdgeInsets;
      // 默认底距 10 + 传入 70 + 安全区（测试环境为 0）。
      expect(margin.bottom, closeTo(10 + 70, 0.01));
      // 水平边距保持默认 15，外观不变。
      expect(margin.left, 15);
      expect(margin.right, 15);
      expect(margin.top, 5);
      expect(find.text('上抬提示'), findsOneWidget);
    });

    testWidgets('上抬后提示黑条确实位于底部固定按钮之上（不相交）', (tester) async {
      await tester.pumpWidget(
        _floatingHarness(
          Scaffold(
            body: Column(
              children: [
                const Spacer(),
                Container(
                  key: const Key('bottomBar'),
                  height: 70,
                  color: AppTokens.surface,
                ),
              ],
            ),
          ),
        ),
      );
      final context = tester.element(find.byType(Scaffold));

      showAppToast(context, '已选择卡面，保存后生效', bottomInset: 70);
      await tester.pumpAndSettle();

      final materialRects = find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .evaluate()
          .map((e) => (e.renderObject! as RenderBox))
          .toList();
      // 提示条最靠下的那个 Material 即黑条本体。
      final barBottom = materialRects
          .map((r) => r.localToGlobal(Offset(0, r.size.height)).dy)
          .reduce((a, b) => a > b ? a : b);
      final bottomBarTop =
          tester.getTopLeft(find.byKey(const Key('bottomBar'))).dy;
      expect(barBottom, lessThanOrEqualTo(bottomBarTop + 0.01),
          reason: '提示条底边应在底部按钮顶边之上（barBottom=$barBottom, '
              'barTop=$bottomBarTop）');
    });
  });
}
