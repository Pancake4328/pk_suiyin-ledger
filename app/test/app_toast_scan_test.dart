import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 二十七期 F1：源扫描锁——全站提示条必须走统一入口 [showAppToast]，
/// 除入口文件外不得再直接调用 `showSnackBar(`（否则又会退回超时/排队行为）。
void main() {
  String appRoot() {
    if (File('pubspec.yaml').existsSync()) return '.';
    if (File('app/pubspec.yaml').existsSync()) return 'app';
    return '.';
  }

  const entry = 'lib/src/shared/ui/app_toast.dart';

  test('除统一入口外，lib 内不再有直接 showSnackBar( 调用', () {
    final root = appRoot();
    final dir = Directory('$root/lib');
    expect(dir.existsSync(), isTrue, reason: '找不到 lib 目录');

    final offenders = <String>[];
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final rel = entity.path.substring(root.length + 1);
      if (rel == entry) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('showSnackBar(')) {
          offenders.add('$rel:${i + 1} → ${lines[i].trim()}');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: '以下位置仍直接调用 showSnackBar，请改用 showAppToast：\n'
          '${offenders.join('\n')}',
    );
  });

  test('统一入口文件确实直接调用 showSnackBar（保证扫描非空扫）', () {
    final root = appRoot();
    final file = File('$root/$entry');
    expect(file.existsSync(), isTrue, reason: '找不到统一入口 $entry');
    expect(
      file.readAsStringSync().contains('showSnackBar('),
      isTrue,
      reason: '统一入口应承接 showSnackBar 调用',
    );
  });
}
