import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

/// 二十七期 F1：统一提示条入口行为测试（替换 / 去重 / 路由清除）。
Widget _harness(Widget home) => MaterialApp(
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
}
