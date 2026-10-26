import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 三十五期（三十四期复盘后）：合并前机械自检 `tools/check_branch_base.sh` 的回归锁。
///
/// 背景：三十四期把 5 条功能分支从同一旧基点切出并批量合并，提交图出现并行泳道 + 交叉线；
/// 本脚本把"分叉点必须等于合入时的 main 头"变成可执行检查。
///
/// 说明：造临时分支一律用 `git commit-tree`（零工作区副作用）——
/// 早先用 `git stash` + `git checkout` 会与其它贮藏互相干扰（实测踩过）。
void main() {
  String repoRoot() {
    if (Directory('tools').existsSync() && File('app/pubspec.yaml').existsSync()) return '.';
    if (Directory('../tools').existsSync()) return '..';
    return '.';
  }

  Future<ProcessResult> gitResult(List<String> args, {String? cwd}) =>
      Process.run('git', args, workingDirectory: cwd ?? repoRoot());

  Future<String> git(List<String> args, {String? cwd}) async {
    final r = await gitResult(args, cwd: cwd);
    return '${r.stdout}'.trim();
  }

  Future<ProcessResult> runCheck(List<String> args) =>
      Process.run('bash', ['tools/check_branch_base.sh', ...args],
          workingDirectory: repoRoot());

  /// 用 `git commit-tree` 直接造一个提交并挂到临时分支（不切分支、不 stash、不动工作区）。
  Future<void> makeBranchFrom(String branch, String parent, String message) async {
    final root = repoRoot();
    final tree = await git(['rev-parse', '$parent^{tree}'], cwd: root);
    final r = await gitResult(
      ['commit-tree', tree, '-p', parent, '-m', message],
      cwd: root,
    );
    final commit = '${r.stdout}'.trim();
    expect(r.exitCode, 0, reason: 'commit-tree 失败：${r.stderr}');
    expect(commit, isNotEmpty, reason: 'commit-tree 未输出提交哈希');
    final b = await gitResult(['branch', '-f', branch, commit], cwd: root);
    expect(b.exitCode, 0, reason: 'branch 失败：${b.stderr}');
  }

  test('脚本存在且可执行（含 merge-base 判定与 --no-ff 合并提示）', () {
    final f = File('${repoRoot()}/tools/check_branch_base.sh');
    expect(f.existsSync(), isTrue, reason: '缺少 tools/check_branch_base.sh');
    final src = f.readAsStringSync();
    expect(src.contains('merge-base'), isTrue);
    expect(src.contains('--no-ff'), isTrue);
    expect(src.contains('从旧基点'), isTrue);
  });

  test('参数缺失/未知参数 → 退出码 2', () async {
    final noArg = await runCheck([]);
    expect(noArg.exitCode, 2);
    expect('${noArg.stderr}', contains('用法'));

    final badFlag = await runCheck(['HEAD', '--nope', 'x']);
    expect(badFlag.exitCode, 2);
  });

  test('分支不存在 → 退出码 3', () async {
    final r = await runCheck(['__no_such_branch__']);
    expect(r.exitCode, 3);
    expect('${r.stderr}', contains('分支不存在'));
  });

  test('已合入的分支 → 退出码 4（不误报为"没有新增提交"）', () async {
    // chore/p35-git-topology 已合入 main，是稳定的"已合入"样本
    final r = await runCheck(['chore/p35-git-topology', '--base', 'main']);
    expect(r.exitCode, 4, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    expect('${r.stderr}', contains('已合入'));
  });

  test('空分支（头 == 基线头）→ 退出码 6，且不误报"已合入"', () async {
    final name = '__test_empty_${DateTime.now().microsecondsSinceEpoch}';
    addTearDown(() async => git(['branch', '-D', name]));
    await git(['branch', name, 'HEAD']);

    final r = await runCheck([name, '--base', 'HEAD']);
    expect(r.exitCode, 6, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    expect('${r.stderr}', contains('还没开始写'));
  });

  test('从旧基点拉的分支（且有自己的提交）→ 退出码 5，并给出修法', () async {
    final name = '__test_old_base_${DateTime.now().microsecondsSinceEpoch}';
    addTearDown(() async => git(['branch', '-D', name]));
    await makeBranchFrom(name, 'HEAD~1', 'test: 旧基点分支上的提交');

    final r = await runCheck([name, '--base', 'HEAD']);
    expect(r.exitCode, 5, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    expect('${r.stderr}', contains('分叉点不是'));
    expect('${r.stderr}', contains('修法'));
  });

  test('从当前基点分出且有提交 → 退出码 0（可合入）', () async {
    final name = '__test_fresh_${DateTime.now().microsecondsSinceEpoch}';
    addTearDown(() async => git(['branch', '-D', name]));
    await makeBranchFrom(name, 'HEAD', 'test: 自检用临时提交');

    final r = await runCheck([name, '--base', 'HEAD']);
    expect(r.exitCode, 0, reason: 'stdout=${r.stdout}\nstderr=${r.stderr}');
    expect('${r.stdout}', contains('可合入'));
    expect('${r.stdout}', contains('git merge --no-ff'));
  });
}
