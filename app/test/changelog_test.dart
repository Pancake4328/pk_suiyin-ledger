import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/changelog.dart' as effective;
import 'package:suiyin_ledger/src/data/changelog_alpha.dart' as alpha;
import 'package:suiyin_ledger/src/data/changelog_beta.dart' as beta;
import 'package:suiyin_ledger/src/data/changelog_prod.dart' as prod;
import 'package:suiyin_ledger/src/data/release_note.dart';

/// 二十五期 F6：三渠道更新日志源文件的**数据完整性 + 渠道隔离** + 渠道断言。
///
/// 2026-10-25 口径修正（用户拍板）：**日志只在对应版本具有** ——
/// 每份源文件**只含自己渠道的版本记录**，不再是 `alpha ⊇ beta ⊇ prod` 的包含关系。
/// （alpha 版只显示内测发布过的版本；beta / prod 同理，各看各的。）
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

  group('渠道隔离（每份源文件只含本渠道记录）', () {
    test('各文件渠道集合 = 自身渠道', () {
      expect(channelsOf(alpha.kChangelog), {
        'alpha',
      }, reason: 'alpha 源文件只能含 alpha 记录（不再混入 beta / prod）');
      expect(channelsOf(beta.kChangelog), {
        'beta',
      }, reason: 'beta 源文件只能含 beta 记录');
      expect(channelsOf(prod.kChangelog), {
        'prod',
      }, reason: 'prod 源文件只能含 prod 记录');
    });

    test('三份源文件记录互不交叉（版本#渠道 组合不重复）', () {
      final a = keysOf(alpha.kChangelog);
      final b = keysOf(beta.kChangelog);
      final p = keysOf(prod.kChangelog);
      expect(a.intersection(b), isEmpty, reason: 'alpha 与 beta 出现同一条记录');
      expect(a.intersection(p), isEmpty, reason: 'alpha 与 prod 出现同一条记录');
      expect(b.intersection(p), isEmpty, reason: 'beta 与 prod 出现同一条记录');
    });
  });

  group('源文件数据完整性', () {
    for (final entry in files.entries) {
      final name = entry.key;
      final list = entry.value;

      test('$name：非空、版本非递增、字段完整、要点 3~24 条', () {
        expect(list, isNotEmpty);
        final datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
        for (var i = 0; i < list.length; i++) {
          final e = list[i];
          expect(e.version.trim(), isNotEmpty);
          expect(e.channel, name, reason: '$name 文件混入了 ${e.channel} 记录');
          expect(
            datePattern.hasMatch(e.date),
            isTrue,
            reason: '${e.version} 日期格式应为 yyyy-MM-dd',
          );
          // 上限由 6 放宽到 24：用户要求「更新日志写全上一个版本到本版本的全部变化」。
          final total = e.added.length + e.fixed.length;
          expect(
            total,
            inInclusiveRange(3, 24),
            reason: '${e.version}（${e.channel}）要点数 $total',
          );
          for (final s in [...e.added, ...e.fixed]) {
            expect(s.trim(), isNotEmpty);
          }
          if (i + 1 < list.length) {
            final cmp = compareDesc(list[i].version, list[i + 1].version);
            // 单文件内只有本渠道记录，版本必须严格降序。
            expect(
              cmp,
              lessThanOrEqualTo(0),
              reason: '${list[i].version} 应不早于 ${list[i + 1].version} 的位置',
            );
          }
        }
      });
    }

    test('版本覆盖：alpha 自 1.0.1 起各期；beta 1.0.0/1.4.0/1.5.2/1.5.8；prod 1.0.0/1.5.2/1.5.8/1.6.0/1.6.1/1.6.4/1.6.6', () {
      final alphaVersions = alpha.kChangelog.map((e) => e.version).toSet();
      for (final v in [
        '1.0.1',
        '1.1.0',
        '1.1.1',
        '1.1.2',
        '1.2.0',
        '1.3.0',
        '1.4.0',
        '1.5.0',
        '1.5.1',
        '1.5.2',
        '1.5.3',
        '1.5.4',
        '1.5.5',
        '1.5.6',
        '1.5.7',
        '1.5.8',
      ]) {
        expect(alphaVersions, contains(v), reason: 'alpha 缺少版本 $v');
      }
      expect(beta.kChangelog.map((e) => e.version).toSet(), {
        '1.0.0',
        '1.4.0',
        '1.5.2',
        '1.5.8',
      });
      expect(prod.kChangelog.map((e) => e.version).toSet(), {
        '1.0.0',
        '1.5.2',
        '1.5.8',
        '1.6.0',
        '1.6.1',
        '1.6.4',
        '1.6.6',
      });
    });

    test('各文件末条为各自渠道最早的版本', () {
      expect(prod.kChangelog.last.version, '1.0.0');
      expect(prod.kChangelog.last.channel, 'prod');
      expect(beta.kChangelog.last.version, '1.0.0');
      expect(beta.kChangelog.last.channel, 'beta');
      expect(alpha.kChangelog.last.version, '1.0.1');
      expect(alpha.kChangelog.last.channel, 'alpha');
    });
  });

  group('渠道断言（构建前切换的生效文件）', () {
    test(
      'pubspec 当前版本存在于「当前渠道」源文件（默认 alpha，可用 --dart-define=APP_CHANNEL 指定）',
      () {
        // 与 release_channel.sh 的切换口径一致：构建该渠道时用 dart-define 注入渠道号，
        // 测试即校验该渠道文件；本地默认按 alpha（开发渠道）。
        const channel = String.fromEnvironment(
          'APP_CHANNEL',
          defaultValue: 'alpha',
        );
        expect(files.containsKey(channel), isTrue, reason: '未知渠道 $channel');
        final current = readPubspecVersion();
        expect(
          files[channel]!.map((e) => e.version),
          contains(current),
          reason: '当前版本 v$current 必须收录在 $channel 渠道日志中',
        );
      },
    );

    test('生效文件 changelog.dart 可用，且开发态只含 alpha（= alpha 源文件）', () {
      expect(effective.kChangelog, isNotEmpty);
      expect(channelsOf(effective.kChangelog), {'alpha'});
      expect(keysOf(effective.kChangelog), keysOf(alpha.kChangelog));
    });
  });
}
