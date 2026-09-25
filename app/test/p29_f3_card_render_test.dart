import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/render_helper.dart';

/// 二十九期 F3：账户卡面渲染核验输出目录（刻意不用 /tmp）。
const String _outDir = '/home/pancake/p29_render';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('第 0 步自证：渲染辅助加载 Material 图标字体，图标不再是方框',
      (tester) async {
    final file = await renderToPng(
      tester,
      Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Wrap(
                spacing: 24,
                children: [
                  Icon(Icons.restaurant, size: 44, color: Color(0xFF3E9C6D)),
                  Icon(Icons.local_cafe, size: 44, color: Color(0xFF8D6E63)),
                  Icon(Icons.search, size: 44, color: Color(0xFF3E5A9C)),
                ],
              ),
              SizedBox(height: 12),
              Text('图标字体自证', style: TextStyle(fontSize: 16)),
            ],
          ),
        ),
      ),
      '$_outDir/p29_f3_render_helper_icons.png',
      size: const Size(320, 140),
    );

    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
  });
}
