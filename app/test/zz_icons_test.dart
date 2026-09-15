import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/icons/app_icons.dart';

Future<void> loadFont(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
  await loader.load();
}

void main() {
  setUpAll(() async {
    await loadFont('Preview', '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc');
  });

  testWidgets('icons contact sheet', (tester) async {
    tester.view.physicalSize = const Size(460, 1750);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final theme = AppTheme.light(const Color(0xFF14B8A6));
    final groups = AppIcons.groups;
    final children = <Widget>[];
    for (final g in groups) {
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text(g,
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w700, color: AppTokens.textPrimary)),
      ));
      children.add(Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final i in AppIcons.all.where((e) => e.group == g))
            SizedBox(
              width: 72,
              child: Column(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: (i.color ?? const Color(0xFF14B8A6)).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: Alignment.center,
                    child: AppIconView(icon: i, size: 26),
                  ),
                  const SizedBox(height: 4),
                  Text(i.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10.5, color: AppTokens.textSecondary)),
                ],
              ),
            ),
        ],
      ));
    }
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Preview')),
      home: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Preview'),
        child: Scaffold(
          backgroundColor: AppTokens.bg,
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 420,
              child: ListView(padding: const EdgeInsets.all(14), children: children),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/icons_sheet.png'));
  });
}
