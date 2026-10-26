import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 三十五期（三十四期复盘后）：合并前机械自检 `tools/check_branch_base.sh` 的回归锁。
///
/// 背景：三十四期把 5 条功能分支从同一旧基点切出并批量合并，提交图出现并行泳道 + 交叉线；
/// 本脚本把"分叉点必须等于合入时的 main 头"变成可执行检查。
void main() {
  String repoRoot() {
    if (Directory('tools').existsSync() && File('app/pubspec.yaml').existsSync()) return '.';
    if (Directory('../tools').existsSync()) return '..';
    return '.';
  }

  Future<ProcessResult> run(List<String> args, {String? cwd}) =>
      Process.run('bash', ['tools/check_branch_base.sh', ...args],
          workingDirectory: cwd ?? repoRoot());

  Future<String> git(List<String> args, {String? cwd}) async {
    final r = await Process.run('git', args, workingDirectory: cwd ?? repoRoot());
    return '${r.stdout}'.trim();
  }

  test('脚本存在且可执行（含 merge-base 判定与 --no-ff 合并提示）', () {
    final f = File('${repoRoot()}/tools/check_branch_base.sh');
    expect(f.existsSync(), isTrue, reason: '缺少 tools/check_branch_base.sh');
    final src = f.readAsStringSync();
    expect(src.contains('merge-base'), isTrue);
    expect(src.contains('--no-ff'), isTrue);
    expect(src.contains('禁止批量合并') || src.contains('从旧基点'), isTrue);
  });

  test('参数缺失/未知参数 → 退出码 2', () async {
    final noArg = await run([]);
    expect(noArg.exitCode, 2);
    expect('${noArg.stderr}', contains('用法'));

    final badFlag = await run(['HEAD', '--nope', 'x']);
    expect(badFlag.exitCode, 2);
  });

  test('分支不存在 → 退出码 3', () async {
    final r = await run(['__no_such_branch__']);
    expect(r.exitCode, 3);
    expect('${r.stderr}', contains('分支不存在'));
  });

  test('已合入的分支 → 退出码 4（不误报为"没有新增提交"）', () async {
    // chore/p35-git-topology 已合入 main，是稳定的"已合入"样本
    final r = await run(['chore/p35-git-topology', '--base', 'main']);
    expect(r.exitCode, 4, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    expect('${r.stderr}', contains('已合入'));
  });

  test('从旧基点拉的分支（且有自己的提交）→ 退出码 5，并给出修法', () async {
    final root = repoRoot();
    final name = '__test_old_base_${DateTime.now().microsecondsSinceEpoch}';
    addTearDown(() async => git(['branch', '-D', name]));
    // 复现真实场景：从旧提交切出，并且分支上有自己的提交
    await git(['branch', name, 'HEAD~1']);
    await Process.run('git', ['stash', 'push', '-q', '--include-untracked'], workingDirectory: root);
    try {
      await Process.run('git', ['checkout', '-q', name], workingDirectory: root);
      await Process.run('git', ['commit', '-q', '--allow-empty', '-m', 'test: 旧基点分支上的提交'],
          workingDirectory: root);
    } finally {
      await Process.run('git', ['checkout', '-q', '-'], workingDirectory: root);
      await Process.run('git', ['stash', 'pop', '-q'], workingDirectory: root);
    }

    final r = await run([name, '--base', 'HEAD']);
    expect(r.exitCode, 5, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    expect('${r.stderr}', contains('分叉点不是'));
    expect('${r.stderr}', contains('修法'));
  });

  test('从当前基点分出且有提交 → 退出码 0（可合入）', () async {
    final root = repoRoot();
    final name = '__test_fresh_${DateTime.now().microsecondsSinceEpoch}';
    addTearDown(() async => git(['branch', '-D', name]));
    await git(['branch', name, 'HEAD']);
    // 在该临时分支上加一个空提交（保持工作区不变），使其领先基线 1 个提交
    await Process.run('git', ['stash', 'push', '-q', '--include-untracked'],
        workingDirectory: root);
    try {
      await Process.run('git', ['checkout', '-q', name], workingDirectory: root);
      await Process.run('git', ['commit', '-q', '--allow-empty', '-m', 'test: 自检用临时提交'],
          workingDirectory: root);
    } finally {
      await Process.run('git', ['checkout', '-q', '-'], workingDirectory: root);
      await Process.run('git', ['stash', 'pop', '-q'], workingDirectory: root);
    }

    final r = await run([name, '--base', 'HEAD']);
    expect(r.exitCode, 0, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    expect('${r.stdout}', contains('可合入'));
    expect('${r.stdout}', contains('git merge --no-ff'));
  });
}
