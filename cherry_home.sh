#!/bin/bash
set -e
cd /home/pancake/bookkeeping
export PATH="/home/pancake/flutter/bin:$PATH"
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_SKIP_UPDATE_CHECK=true

echo "===== ① cherry-pick 主页业务代码到 dev ====="
git checkout dev
git cherry-pick 7af0370 732e6fc 2>&1 | tail -3

echo "===== ② dev 完整测试（analyze + 全量）====="
cd app
flutter analyze 2>&1 | tail -1
flutter test --concurrency=1 2>&1 | tail -1
cd ..

echo "===== ③ 合入 main（保留分支）====="
git checkout main
git merge --no-ff dev -m "merge dev: 主页 UI（布局+快捷记账）验收通过 → main" 2>&1 | tail -2
git push origin main 2>&1 | tail -1
git push origin dev 2>&1 | tail -1

echo "===== 状态 ====="
git log --oneline -3