#!/bin/bash
set -e
cd /home/pancake/bookkeeping
export PATH="/home/pancake/flutter/bin:$PATH"
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_SKIP_UPDATE_CHECK=true

echo "===== ① fix 合入 dev ====="
git checkout dev
git pull origin dev 2>&1 | tail -1
git merge --no-ff fix/m1.9-tests-refresh -m "merge fix/m1.9-tests-refresh: 测试补强+刷新修复验收通过 → dev 测试" 2>&1 | tail -2
git push origin dev 2>&1 | tail -1

echo "===== ② dev 完整测试（analyze + 全量）====="
cd app
flutter analyze 2>&1 | tail -1
flutter test --concurrency=1 2>&1 | tail -1
cd ..

echo "===== ③ 合入 main（保留分支）====="
git checkout main
git pull origin main 2>&1 | tail -1
git merge --no-ff dev -m "merge dev: v0.1.3 修复+测试补强验收通过 → main" 2>&1 | tail -1
git push origin main 2>&1 | tail -1

echo "===== ④ 状态 ====="
git log --oneline -3 main