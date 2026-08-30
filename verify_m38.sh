#!/bin/bash
set -e
export PATH="/home/pancake/flutter/bin:$PATH"
export JAVA_HOME=/home/pancake/jdk17
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_SKIP_UPDATE_CHECK=true

echo "===== ① 主工作区终验（feat/m3.8-goals）====="
cd /home/pancake/bookkeeping
git checkout feat/m3.8-goals 2>&1 | tail -1
cd app
flutter analyze 2>&1 | tail -1
flutter test --concurrency=1 2>&1 | tail -1
cd ..

echo "===== ② 副本复核（bk-test @ 7c8607b）====="
cd /home/pancake/bk-test
git fetch origin 2>&1 | tail -1
git checkout 7c8607b 2>&1 | tail -1
cd app
flutter analyze 2>&1 | tail -1
flutter test --concurrency=1 2>&1 | tail -1
cd ..

echo "===== ③ 构建 ======"
cd /home/pancake/bookkeeping
git checkout feat/m3.8-goals 2>&1 | tail -1
cd app
flutter build apk --release 2>&1 | tail -2
flutter build web --release 2>&1 | tail -2
ls -lh build/app/outputs/flutter-apk/app-release.apk