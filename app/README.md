# 碎银本（Suiyin Ledger）· 应用层

离线优先的个人记账应用 —— **Android + Web** 单代码库（Flutter）。

- Dart 包名：`suiyin_ledger`
- 应用版本：见 `pubspec.yaml` 的 `version:` 字段
- 完整项目说明、安装包下载、文档索引：见**仓库根目录 README**

## 本地开发

```bash
export FLUTTER_GIT_URL=https://gitee.com/mirrors/Flutter.git
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
export PUB_HOSTED_URL=https://pub.flutter-io.cn

flutter pub get
flutter analyze                # 必须零 issue
flutter test --concurrency=1   # 全量测试
flutter build apk --release    # Android
flutter build web --release    # Web
```

## 目录

| 路径 | 内容 |
|---|---|
| `lib/src/data/` | 数据库、DAO、迁移（SQLite / Drift，离线优先） |
| `lib/src/features/` | 功能模块：记账 / 账本 / 账户 / 报表 / 设置 / 标签 / 项目 / 导入导出 |
| `lib/src/shared/` | 共享组件（自绘饼图、槽位布局、金额格式化等） |
| `test/` | 单元与组件测试（含布局/几何不变量测试） |

## 注意

- Android 包标识（`applicationId` / `namespace`）与本地数据库文件名**保持 `bookkeeping` 不变**：它们是应用身份与既有数据文件，改动会导致已安装应用与数据"失联"。
