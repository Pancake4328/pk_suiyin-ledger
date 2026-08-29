#!/bin/bash
# 通用任务验收：用法 bash verify_task.sh <分支> <任务ID>
set -e
cd /home/pancake/bookkeeping
export PATH="/home/pancake/flutter/bin:$PATH"
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export LD_LIBRARY_PATH="/home/pancake/bookkeeping/app/.dart_tool/libsqlite:$LD_LIBRARY_PATH"
BRANCH="${1:-}"; TASK="${2:-}"

echo "===== ① 编排查验（$BRANCH）====="
git checkout "$BRANCH" 2>&1 | tail -1
cd app && flutter analyze 2>&1 | tail -1 && flutter test --concurrency=1 2>&1 | tail -1 && cd ..

echo "===== ② 合入 dev ====="
git checkout dev && git pull origin dev 2>&1 | tail -1
git merge --no-ff "$BRANCH" -m "merge $BRANCH: 任务 $TASK 验收通过(编排者复核) → dev 测试" 2>&1 | tail -1
git push origin dev 2>&1 | tail -1

echo "===== ③ dev 复核 ====="
cd app && flutter analyze 2>&1 | tail -1 && flutter test --concurrency=1 2>&1 | tail -1 && cd ..

echo "===== ④ 合入 main（保留分支）====="
git checkout main && git pull origin main 2>&1 | tail -1
git merge --no-ff dev -m "merge dev: $TASK 验收通过 → main" 2>&1 | tail -1
git push origin main 2>&1 | tail -1

echo "===== 状态 ====="
git log --oneline -3