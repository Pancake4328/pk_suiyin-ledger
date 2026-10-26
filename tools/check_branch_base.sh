#!/usr/bin/env bash
# 三十四期复盘后的机械自检（三十五期起强制）：合并前确认"分支是从最新 main 分出"。
#
# 背景：三十四期把 5 条功能分支都从同一个旧基点（F1 头）切出，最后批量合 main，
# 导致提交图出现多条并行泳道 + 交叉线（历史各期基本 100% 串行阶梯）。
# 本脚本把那条规则变成可执行检查。
#
# 用法：
#   tools/check_branch_base.sh <分支> [--base <基线引用，默认 main>]
#
# 检查项（任一不通过即退出非 0，并给出修法）：
#   1) 分支存在，且不是基线本身
#   2) 分支尚未合入基线（已合入 → 不必再合）
#   3) ★ 分叉点 == 基线当前头（否则 = 从旧基点拉的 → 图上会出现并行泳道）
#   4) 分支领先基线 ≥1 个提交
#   5) 合入后确实是双父合并（基线不能是分支的祖先）
#
# 退出码：0 通过｜2 参数错｜3 分支不存在/即基线｜4 已合入（分支是基线祖先）｜5 基点不是最新｜6 无新增提交（含空分支）
set -euo pipefail

BRANCH="${1:-}"; shift || true
BASE="main"
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="${2:?--base 需要参数}"; shift 2 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done
[ -n "$BRANCH" ] || { echo "用法: tools/check_branch_base.sh <分支> [--base <基线，默认 main>]" >&2; exit 2; }

cd "$(dirname "${BASH_SOURCE[0]}")/.."

git rev-parse -q --verify "refs/heads/$BRANCH" >/dev/null || {
  echo "✗ 分支不存在：$BRANCH" >&2; exit 3; }
[ "$BRANCH" != "$BASE" ] || { echo "✗ 不能拿基线自身做检查（$BASE）" >&2; exit 3; }
git rev-parse -q --verify "$BASE" >/dev/null || { echo "✗ 基线引用不存在：$BASE" >&2; exit 3; }

BASE_HEAD="$(git rev-parse "$BASE")"
BRANCH_HEAD="$(git rev-parse "$BRANCH")"

AHEAD="$(git rev-list --count "$BASE_HEAD..$BRANCH_HEAD")"
if [ "$AHEAD" -eq 0 ]; then
  # 已合入（--no-ff 合并后分支相对基线必然 0 领先）→ 明确报"已合入"，不要误报成"还没开始写"
  if [ "$BRANCH_HEAD" = "$BASE_HEAD" ]; then
    echo "✗ $BRANCH 与 $BASE 指向同一提交：还没开始写（空分支）" >&2; exit 6
  fi
  if git merge-base --is-ancestor "$BRANCH_HEAD" "$BASE_HEAD"; then
    echo "✗ $BRANCH 已合入 $BASE（无需再合；若刚合过请直接继续下一功能点）" >&2
    exit 4
  fi
  echo "✗ $BRANCH 相对 $BASE 没有新增提交（还没开始写）" >&2; exit 6
fi

FORK="$(git merge-base "$BASE_HEAD" "$BRANCH_HEAD")"
if [ "$FORK" != "$BASE_HEAD" ]; then
  echo "✗ 分叉点不是 $BASE 当前头 —— 属于「从旧基点拉分支」，图上会出现并行泳道" >&2
  echo "    分叉点   : $(git log -1 --format='%h %s' "$FORK")" >&2
  echo "    $BASE 头 : $(git log -1 --format='%h %s' "$BASE_HEAD")" >&2
  echo "    修法（二选一，不要 rebase/squash 压平历史）：" >&2
  echo "      a) 重新从最新 $BASE 拉一条分支，把 $BRANCH 的提交 cherry-pick 过去（推荐）" >&2
  echo "      b) 若该分支尚未推送过：git rebase $BASE $BRANCH（本地分支才允许）" >&2
  exit 5
fi

echo "✓ $BRANCH 可合入 $BASE"
echo "  基点 = $BASE 头（$(git log -1 --format='%h' "$BASE_HEAD")），领先 $AHEAD 个提交"
echo "  合并命令：git merge --no-ff $BRANCH -m 'merge $BRANCH: 验收通过 -> $BASE'"
