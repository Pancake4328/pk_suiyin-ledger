import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 三十四期 F5（技术债 7/8）：发布与 Wiki 工具链入仓后的可用性锁。
///
/// 只做**安全**校验：dry-run 可跑通、参数错误给出用法、脚本确实存在且不写工作区外。
void main() {
  String repoRoot() {
    if (Directory('tools').existsSync() && File('app/pubspec.yaml').existsSync()) return '.';
    if (Directory('../tools').existsSync()) return '..';
    return '.';
  }

  String pubspecVersion(String root) {
    final line = File('$root/app/pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    return line.substring('version:'.length).trim().split('+').first;
  }

  test('脚本存在、可执行，且不含 /tmp 写入', () {
    final root = repoRoot();
    for (final name in ['release.sh', 'wiki_update.sh']) {
      final f = File('$root/tools/$name');
      expect(f.existsSync(), isTrue, reason: '缺少 tools/$name');
      final src = f.readAsStringSync();
      expect(src.contains('/tmp/'), isFalse,
          reason: '$name 不应写工作区外的 /tmp（工作区边界）');
    }
  });

  test('release.sh 参数校验：渠道/版本号非法时退出码 2 并打印用法', () async {
    final root = repoRoot();
    final r = await Process.run(
      'bash',
      ['tools/release.sh', 'gamma', '1.0.0', 'x.md'],
      workingDirectory: root,
    );
    expect(r.exitCode, 2);
    expect('${r.stderr}${r.stdout}', contains('用法'));

    final r2 = await Process.run(
      'bash',
      ['tools/release.sh', 'alpha', 'not-a-version', 'x.md'],
      workingDirectory: root,
    );
    expect(r2.exitCode, 2);
    expect('${r2.stderr}${r2.stdout}', contains('版本号格式'));
  });

  test('release.sh --dry-run 可跑通，且不创建 tag', () async {
    final root = repoRoot();
    final ver = pubspecVersion(root);
    final notes = File('${Directory.systemTemp.path}/p34_f5_notes.md')
      ..writeAsStringSync('# 三十四期发布说明（测试）\n\n- 校验 dry-run\n');
    addTearDown(() {
      if (notes.existsSync()) notes.deleteSync();
    });

    final tagsBefore = await Process.run('git', ['tag', '--list'], workingDirectory: root);
    final statusBefore = await Process.run('git', ['status', '--porcelain'], workingDirectory: root);

    final r = await Process.run(
      'bash',
      ['tools/release.sh', 'alpha', ver, notes.path, '--dry-run'],
      workingDirectory: root,
    );
    expect(r.exitCode, 0, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    final out = '${r.stdout}';
    expect(out, contains('dry-run'));
    expect(out, contains('release_channel.sh alpha'));
    expect(out, contains('flutter build apk --release --flavor alpha'));
    expect(out, contains('git tag -f v$ver-alpha'));

    // dry-run 不得新增 tag、不得改动工作区（版本可能已发布过，故比对前后集合而非判空）。
    final tagsAfter = await Process.run('git', ['tag', '--list'], workingDirectory: root);
    final statusAfter = await Process.run('git', ['status', '--porcelain'], workingDirectory: root);
    expect('${tagsAfter.stdout}', '${tagsBefore.stdout}', reason: 'dry-run 不应创建/修改 tag');
    expect('${statusAfter.stdout}', '${statusBefore.stdout}', reason: 'dry-run 不应改动工作区');
  });

  test('脚本用 Basic Auth（账号口令不是 API token），且发布支持幂等重跑', () {
    final root = repoRoot();
    final release = File('$root/tools/release.sh').readAsStringSync();
    final wiki = File('$root/tools/wiki_update.sh').readAsStringSync();
    for (final src in [release, wiki]) {
      expect(src.contains('Authorization: token'),
          isFalse, reason: '账号口令不是 API token，不能走 Authorization: token（实测 401）');
      expect(src.contains('AUTH=(-u') || src.contains('-u "{user}:{password}"'), isTrue,
          reason: '应使用 curl -u 基本认证');
    }
    // 幂等：同提交不复写 tag；Release 附件一致时跳过重建；支持复用构建产物
    expect(release.contains('tag 已指向当前提交'), isTrue);
    expect(release.contains('跳过重建与重传'), isTrue);
    expect(release.contains('--reuse-build'), isTrue);
    // wiki slug 解析：不得使用会吞掉整串的 ".*\.git$" 写法（应只剥离后缀）
    expect(wiki.contains(r'.*\.git$'), isFalse, reason: 'wiki slug 正则会吞掉整串');
  });

  test('wiki_update.sh 缺参数时退出码 2', () async {
    final root = repoRoot();
    final r = await Process.run('bash', ['tools/wiki_update.sh'], workingDirectory: root);
    expect(r.exitCode, 2);
    expect('${r.stderr}${r.stdout}', contains('用法'));
  });
}
