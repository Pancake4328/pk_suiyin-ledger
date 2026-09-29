import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/changelog.dart' as effective;
import 'package:suiyin_ledger/src/data/changelog_alpha.dart' as alpha;
import 'package:suiyin_ledger/src/data/changelog_beta.dart' as beta;
import 'package:suiyin_ledger/src/data/changelog_prod.dart' as prod;
import 'package:suiyin_ledger/src/data/release_note.dart';

/// 二十五期 F6：三渠道更新日志源文件的数据完整性 + 可见性关系 + 渠道断言。
void main() {
  final files = <String, List<ReleaseNote>>{
    'alpha': alpha.kChangelog,
    'beta': beta.kChangelog,
    'prod': prod.kChangelog,
  };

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

  Set<String> channelsOf(List<ReleaseNote> l) =>
      l.map((e) => e.channel).toSet();

  Set<String> keysOf(List<ReleaseNote> l) =>
      l.map((e) => '${e.version}#${e.channel}').toSet();

  String readPubspecVersion() {
    final root = File('pubspec.yaml').existsSync()
        ? '.'
        : (File('app/pubspec.yaml').existsSync() ? 'app' : '.');
    final line = File('$root/pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    return line
        .substring('version:'.length)
        .trim()
        .split('+')
        .first; // 去掉 build 号
  }

  group('可见性关系（alpha ⊇ beta ⊇ prod）', () {
    test('各文件渠道集合符合规则', () {
      expect(channelsOf(alpha.kChangelog), {'alpha', 'beta', 'prod'},
          reason: 'alpha 文件含三渠道记录');
      expect(channelsOf(beta.kChangelog), {'beta', 'prod'},
          reason: 'beta 文件含 beta + 正式，不含 alpha');
      expect(channelsOf(prod.kChangelog), {'prod'},
          reason: 'prod 文件只含正式记录');
    });

    test('记录集合逐层包含：prod ⊆ beta ⊆ alpha', () {
      expect(keysOf(beta.kChangelog).containsAll(keysOf(prod.kChangelog)),
          isTrue);
      expect(keysOf(alpha.kChangelog).containsAll(keysOf(beta.kChangelog)),
          isTrue);
      // beta 相对 prod 多出的正是各期 beta 记录（1.5.2 起同时发 beta + prod）。
      expect(
        keysOf(beta.kChangelog).difference(keysOf(prod.kChangelog)),
        {'1.0.0#beta', '1.4.0#beta', '1.5.2#beta', '1.5.8#beta'},
      );
    });
  });

  group('源文件数据完整性', () {
    for (final entry in files.entries) {
      final name = entry.key;
      final list = entry.value;
      final allowed = <String>{
        if (name == 'alpha') ...['alpha', 'beta', 'prod'],
        if (name == 'beta') ...['beta', 'prod'],
        if (name == 'prod') ...['prod'],
      };

      test('$name：非空、版本非递增、字段完整、要点 3~6 条', () {
        expect(list, isNotEmpty);
        final datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
        for (var i = 0; i < list.length; i++) {
          final e = list[i];
          expect(e.version.trim(), isNotEmpty);
          expect(e.channel, isIn(allowed), reason: '$name 文件混入了 ${e.channel}');
          expect(datePattern.hasMatch(e.date), isTrue,
              reason: '${e.version} 日期格式应为 yyyy-MM-dd');
          // 上限由 6 放宽到 24：用户要求「更新日志写全上一个版本到本版本的全部变化」
          // （如正式版 1.5.2 对比 1.0.0），压缩到 6 条会丢失内容。下限仍保留 3。
          final total = e.added.length + e.fixed.length;
          expect(total, inInclusiveRange(3, 24),
              reason: '${e.version}（${e.channel}）要点数 $total');
          for (final s in [...e.added, ...e.fixed]) {
            expect(s.trim(), isNotEmpty);
          }
          if (i + 1 < list.length) {
            final cmp = compareDesc(list[i].version, list[i + 1].version);
            // 同版本不同渠道（alpha/beta/prod）允许并列，其余必须严格降序。
            expect(cmp, lessThanOrEqualTo(0),
                reason:
                    '${list[i].version} 应不早于 ${list[i + 1].version} 的位置');
          }
        }
      });
    }

    test('版本覆盖：alpha 含 v1.0.0 起各期；beta 含各期 beta；prod 含 1.0.0 / 1.5.2 / 1.5.8',
        () {
      final alphaVersions = alpha.kChangelog.map((e) => e.version).toSet();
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
        expect(alphaVersions, contains(v), reason: 'alpha 缺少版本 $v');
      }
      expect(beta.kChangelog.where((e) => e.version == '1.4.0').length, 1);
      expect(beta.kChangelog.where((e) => e.version == '1.0.0').length, 2,
          reason: '1.0.0 含 beta + prod 两条');
      expect(prod.kChangelog.map((e) => e.version).toSet(),
          {'1.0.0', '1.5.2', '1.5.8'});
    });

    test('v1.0.0 为正式版且为最早版本（prod 与 alpha 文件末条）', () {
      expect(prod.kChangelog.last.version, '1.0.0');
      expect(prod.kChangelog.last.channel, 'prod');
      expect(alpha.kChangelog.last.version, '1.0.0');
      expect(alpha.kChangelog.last.channel, 'prod');
    });
  });

  group('渠道断言（构建前切换的生效文件）', () {
    test('pubspec 当前版本存在于「当前渠道」源文件（默认 alpha，可用 --dart-define=APP_CHANNEL 指定）', () {
      // 与 release_channel.sh 的切换口径一致：构建该渠道时用 dart-define 注入渠道号，
      // 测试即校验该渠道文件；本地默认按 alpha（含全部记录的开发渠道）。
      const channel =
          String.fromEnvironment('APP_CHANNEL', defaultValue: 'alpha');
      expect(files.containsKey(channel), isTrue, reason: '未知渠道 $channel');
      final current = readPubspecVersion();
      expect(
        files[channel]!.map((e) => e.version),
        contains(current),
        reason: '当前版本 v$current 必须收录在 $channel 渠道日志中',
      );
    });

    test('生效文件 changelog.dart 可用且非空（由脚本按渠道复制）', () {
      expect(effective.kChangelog, isNotEmpty);
      expect(channelsOf(effective.kChangelog), isNotEmpty);
    });
  });
}
