import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// 四十期补丁（Web 版登录报错）：Web 端打开数据库必须提供 wasm + worker 资源。
///
/// 报错原文：`操作失败：Invalid argument(s): When compiling to the web, the `web` parameter needs to be set.`
/// 根因：`driftDatabase(name: ...)` 在 Web 上必须传 `web: DriftWebOptions(...)`，且
/// `sqlite3.wasm` / `drift_worker.js` 必须随应用打包（`web/` 目录会被 `flutter build web` 复制）。
void main() {
  String appRoot() {
    if (File('pubspec.yaml').existsSync()) return '.';
    if (File('app/pubspec.yaml').existsSync()) return 'app';
    return '.';
  }

  test('web/ 中必须有 sqlite3.wasm 与 drift_worker.js', () {
    final root = appRoot();
    final wasm = File('$root/web/sqlite3.wasm');
    final worker = File('$root/web/drift_worker.js');
    expect(wasm.existsSync(), isTrue, reason: '缺少 web/sqlite3.wasm（Web 端数据库无法初始化）');
    expect(worker.existsSync(), isTrue, reason: '缺少 web/drift_worker.js（Web 端数据库无法初始化）');

    final wasmBytes = wasm.readAsBytesSync();
    expect(wasmBytes.length, greaterThan(200 * 1024), reason: 'wasm 体积异常，可能不是真正的 sqlite3.wasm');
    // WASM 魔数：\0asm
    expect(wasmBytes.sublist(0, 4), equals(Uint8List.fromList([0x00, 0x61, 0x73, 0x6d])),
        reason: 'sqlite3.wasm 文件头不是 WebAssembly 模块');

    final workerSrc = worker.readAsStringSync();
    expect(workerSrc.length, greaterThan(1000), reason: 'drift_worker.js 内容异常');
  });

  test('database.dart 必须给 driftDatabase 传 web: DriftWebOptions（含两个资源 URI）', () {
    final root = appRoot();
    final src = File('$root/lib/src/data/database.dart').readAsStringSync();
    expect(src.contains('DriftWebOptions('), isTrue,
        reason: 'Web 端缺少 DriftWebOptions → 打开数据库会抛 "When compiling to the web..."');
    expect(src.contains("Uri.parse('sqlite3.wasm')"), isTrue);
    expect(src.contains("Uri.parse('drift_worker.js')"), isTrue);
  });
}
