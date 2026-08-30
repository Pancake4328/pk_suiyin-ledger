#!/bin/bash
set -e
export PATH="/home/pancake/flutter/bin:$PATH"
export JAVA_HOME=/home/pancake/jdk17
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_SKIP_UPDATE_CHECK=true

echo "===== ① 副本复核（bk-test @ b27733a）====="
cd /home/pancake/bk-test
git fetch origin 2>&1 | tail -1
git checkout b27733a 2>&1 | tail -1
cd app
flutter analyze 2>&1 | tail -1
flutter test --concurrency=1 2>&1 | tail -1
cd ..

echo "===== ② 主工作区构建（feat/m3.7-attachments @ b27733a）====="
cd /home/pancake/bookkeeping
git checkout feat/m3.7-attachments 2>&1 | tail -1
cd app
flutter build apk --release 2>&1 | tail -2
flutter build web --release 2>&1 | tail -2
ls -lh build/app/outputs/flutter-apk/app-release.apk