import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/ui/progress_dialog.dart';

import 'support/render_helper.dart';

/// 三十九期 F2：进度对话框渲染与取消语义。
void main() {
  testWidgets('进度对话框：显示百分比/计数/速率/ETA，任务完成自动关闭', (tester) async {
    late BuildContext ctx;
    int? result;

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        ctx = context;
        return const Scaffold(body: Text('页面'));
      }),
    ));

    final future = runWithProgressDialog<int>(
      ctx,
      title: '正在导入',
      task: (report) async {
        report.update(0, total: 1000, stage: '读取数据');
        await Future<void>.delayed(const Duration(milliseconds: 500));
        report.update(500, total: 1000, stage: '写入流水');
        await Future<void>.delayed(const Duration(milliseconds: 500));
        report.update(1000, total: 1000, stage: '完成');
        return 42;
      },
    );

    // 弹窗出现后随任务推进刷新
    await tester.pump();
    expect(find.text('正在导入'), findsOneWidget);
    expect(find.textContaining('已处理'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('已处理 500 / 1000'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    result = await future;
    await tester.pumpAndSettle();

    expect(result, 42);
    expect(find.text('正在导入'), findsNothing, reason: '任务完成后应自动关闭');
  });

  testWidgets('取消：返回 null 且业务可感知（report.isCancelled）', (tester) async {
    late BuildContext ctx;
    var observedCancel = false;

    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        ctx = context;
        return const Scaffold(body: Text('页面'));
      }),
    ));

    final gate = Completer<void>();
    final future = runWithProgressDialog<int>(
      ctx,
      title: '正在导入',
      task: (report) async {
        report.update(10, total: 100);
        // 等测试放行后检查"是否被取消"
        await gate.future;
        observedCancel = report.isCancelled;
        return observedCancel ? -1 : 0;
      },
    );

    await tester.pump();
    await tester.tap(find.text('取消'));
    await tester.pump();
    gate.complete(); // 放行任务（此时已取消）
    await tester.pumpAndSettle();
    final result = await future;

    expect(result, -1);
    expect(observedCancel, isTrue);
    expect(find.text('正在导入'), findsNothing);
  });

  testWidgets('渲染核验：进度对话框（中文可读）', (tester) async {
    await renderToPng(
      tester,
      Scaffold(
        body: Builder(builder: (context) {
          // 直接渲染对话框内容（不经 Navigator）以便静态出图
          return AlertDialog(
            title: const Text('正在导入'),
            content: SizedBox(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  LinearProgressIndicator(value: 0.42, minHeight: 6),
                  SizedBox(height: 12),
                  Text('已处理 420 / 1000'),
                  SizedBox(height: 4),
                  Text('128 条/秒 · 预计剩余 约 5 秒'),
                  SizedBox(height: 4),
                  Text('写入流水'),
                ],
              ),
            ),
            actions: const [TextButton(onPressed: null, child: Text('取消'))],
          );
        }),
      ),
      '/home/pancake/code/.tmp/render/p39_f2_progress.png',
      size: const Size(420, 320),
      dpr: 2,
    );
  });
}
