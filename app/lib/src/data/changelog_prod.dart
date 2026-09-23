/// 正式版（prod）更新日志**源文件**：只含 prod 记录（**不含 beta / alpha**）。
///
/// ⚠️ App **不要**直接 import 本文件；生效文件是 `changelog.dart`，
/// 由 `release_channel.sh` 在构建前按渠道把对应源文件复制过去。
/// 详见 `doc/01-规范与流程/渠道配置与更新日志切换.md`。
library;

import 'release_note.dart';
export 'release_note.dart';

/// 正式版可见更新日志（版本倒序）。
const List<ReleaseNote> kChangelog = <ReleaseNote>[
  ReleaseNote(
    version: '1.0.0',
    channel: 'prod',
    date: '2026-09-16',
    added: <String>[
      '首个正式版：支出 / 收入 / 转账 / 调账记账',
      '账单流水、资产账户与余额走势',
      '预算、储蓄目标与周期记账',
      '分类、标签管理与洞察报表（分类占比 / 收支趋势 / 年度对比）',
      '数据备份与恢复、离线本地存储、图片附件',
      '正式版 / 公测版 / 内测版三渠道',
    ],
  ),
];
