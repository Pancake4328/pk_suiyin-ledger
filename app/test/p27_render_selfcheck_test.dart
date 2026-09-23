import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/render_helper.dart';

/// 持久输出目录（刻意不用 /tmp：本机 /tmp 曾被系统清理）。
const String _outPath = '/home/pancake/p27_render/p27_f0_selfcheck_cjk.png';

void main() {
  testWidgets('中文字体渲染自证：导出 PNG 无异常且非空', (tester) async {
    final file = await renderToPng(
      tester,
      const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Text(
            '本月预算 已用 ¥328.00',
            style: TextStyle(fontSize: 28, color: Colors.black),
          ),
        ),
      ),
      _outPath,
      size: const Size(420, 160),
    );

    expect(file.path, _outPath);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
  });
}
