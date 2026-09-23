import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/changelog.dart';

/// 二十四期 F6-1：内置更新日志数据完整性。
void main() {
  List<int> parse(String v) =>
      v.split('.').map((s) => int.parse(s)).toList(growable: false);

  int compareDesc(String a, String b) {
    final pa = parse(a);
    final pb = parse(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pb[i].compareTo(pa[i]); // 降序
    }
    return 0;
  }

  test('版本倒序排列（最新在前）', () {
    expect(kChangelog, isNotEmpty);
    for (var i = 0; i + 1 < kChangelog.length; i++) {
      final cmp = compareDesc(
        kChangelog[i].version,
        kChangelog[i + 1].version,
      );
      expect(cmp, lessThan(0),
          reason: '${kChangelog[i].version} 应排在新于 ${kChangelog[i + 1].version} 的位置');
    }
  });

  test('至少覆盖 v1.0.0 起的各期版本', () {
    final versions = kChangelog.map((e) => e.version).toSet();
    for (final v in [
      '1.0.0',
      '1.0.1',
      '1.1.0',
      '1.1.1',
      '1.1.2',
      '1.2.0',
      '1.3.0',
      '1.4.0',
    ]) {
      expect(versions, contains(v), reason: '缺少版本 $v');
    }
  });

  test('无空条目：字段非空且至少一条要点；要点文字非空', () {
    final datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
    for (final e in kChangelog) {
      expect(e.version.trim(), isNotEmpty);
      expect(e.channel, isIn(['alpha', 'beta', 'prod']));
      expect(datePattern.hasMatch(e.date), isTrue, reason: '${e.version} 日期格式应为 yyyy-MM-dd');
      expect(e.added.length + e.fixed.length, greaterThan(0),
          reason: '${e.version} 至少要有 1 条要点');
      for (final s in [...e.added, ...e.fixed]) {
        expect(s.trim(), isNotEmpty);
      }
    }
  });

  test('要点数量每期 3~6 条（含新增+修复）', () {
    for (final e in kChangelog) {
      final total = e.added.length + e.fixed.length;
      expect(total, inInclusiveRange(3, 6), reason: '${e.version} 要点数 $total');
    }
  });

  test('当前 pubspec 版本存在于更新日志列表中（本期 1.4.0）', () {
    final root = File('pubspec.yaml').existsSync()
        ? '.'
        : (File('app/pubspec.yaml').existsSync() ? 'app' : '.');
    final line = File('$root/pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    final current = line
        .substring('version:'.length)
        .trim()
        .split('+')
        .first; // 去掉 build 号
    expect(
      kChangelog.map((e) => e.version),
      contains(current),
      reason: '当前版本 v$current 必须收录在更新日志中',
    );
  });

  test('v1.0.0 为正式版（prod）且为首个版本', () {
    final first = kChangelog.last;
    expect(first.version, '1.0.0');
    expect(first.channel, 'prod');
  });
}
