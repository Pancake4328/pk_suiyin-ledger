import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 进度快照（三十九期 F2）：UI 只读这个对象。
class ProgressSnapshot {
  const ProgressSnapshot({
    this.processed = 0,
    this.total = 0,
    this.stage,
    this.speedPerSecond,
    this.etaSeconds,
  });

  final int processed;

  /// 总数；0 表示"未知总数"（不确定进度条）。
  final int total;
  final String? stage;

  /// 处理速率（条/秒）；样本不足时为 null（UI 显示"计算中"）。
  final double? speedPerSecond;

  /// 预计剩余秒数；无法估算时为 null。
  final int? etaSeconds;

  double? get fraction => total > 0 ? processed / total : null;

  bool get isComplete => total > 0 && processed >= total;
}

/// 进度跟踪：滑动窗口算速率与 ETA（三十九期 F2）。
///
/// - 只保留最近 [window] 内的样本，避免早期抖动导致 ETA 乱跳；
/// - 至少 [minSpan] 时间跨度且 ≥2 个样本才给速率（否则返回 null，UI 显示"计算中"）；
/// - 时钟可注入，便于单测。
class ProgressTracker {
  ProgressTracker({DateTime Function()? clock, this.window = const Duration(seconds: 3)})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration window;
  final List<({DateTime at, int processed})> _samples = [];

  /// 计算区间：需要的最小时间跨度。
  static const Duration minSpan = Duration(milliseconds: 400);

  ProgressSnapshot update(int processed, {int total = 0, String? stage}) {
    final now = _clock();
    _samples.add((at: now, processed: processed));
    _samples.removeWhere((s) => now.difference(s.at) > window);

    double? speed;
    int? eta;
    if (_samples.length >= 2) {
      final first = _samples.first;
      final span = now.difference(first.at);
      final delta = processed - first.processed;
      if (span >= minSpan && delta > 0) {
        speed = delta / (span.inMilliseconds / 1000.0);
        if (total > 0 && speed > 0) {
          eta = ((total - processed) / speed).ceil().clamp(0, 86400);
        }
      }
    }
    return ProgressSnapshot(
      processed: processed,
      total: total,
      stage: stage,
      speedPerSecond: speed,
      etaSeconds: eta,
    );
  }
}

/// 进度上报器：由业务流程调用（每 N 条一次）。
class ProgressReporter {
  ProgressReporter(this._onUpdate, this._isCancelled);

  final void Function(int processed, {int total, String? stage}) _onUpdate;
  final bool Function() _isCancelled;

  void update(int processed, {int total = 0, String? stage}) =>
      _onUpdate(processed, total: total, stage: stage);

  bool get isCancelled => _isCancelled();
}

/// 统一进度对话框（三十九期 F2）：百分比 + 已处理/总数 + 速率 + ETA + 取消。
///
/// 用法：
/// ```dart
/// final result = await runWithProgressDialog(context, title: '正在导入',
///   task: (report) async {
///     for (...) { ...; report.update(i + 1, total: rows.length, stage: '写入流水'); }
///     return result;
///   });
/// ```
/// 返回 null 表示被取消（业务方应保留已写入数据并允许重试）。
Future<T?> runWithProgressDialog<T>(
  BuildContext context, {
  required String title,
  required Future<T> Function(ProgressReporter report) task,
  bool cancellable = true,
}) async {
  final navigator = Navigator.of(context);
  var cancelled = false;
  var dialogOpen = true;
  final tracker = ProgressTracker();
  final state = ValueNotifier<ProgressSnapshot>(const ProgressSnapshot());

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 320,
          child: ValueListenableBuilder<ProgressSnapshot>(
            valueListenable: state,
            builder: (_, snap, __) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: snap.fraction,
                  minHeight: 6,
                ),
                const SizedBox(height: 12),
                Text(
                  snap.total > 0
                      ? '已处理 ${snap.processed} / ${snap.total}'
                      : '已处理 ${snap.processed}',
                  style: const TextStyle(fontSize: AppTokens.fontTileSubtitle),
                ),
                const SizedBox(height: 4),
                Text(
                  _detailText(snap),
                  style: const TextStyle(
                    fontSize: AppTokens.fontGroupSubtitle,
                    color: AppTokens.textTertiary,
                  ),
                ),
                if (snap.stage != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    snap.stage!,
                    style: const TextStyle(
                      fontSize: AppTokens.fontGroupSubtitle,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (cancellable)
            TextButton(
              onPressed: () {
                cancelled = true;
                Navigator.of(ctx).pop();
              },
              child: const Text('取消'),
            ),
        ],
      );
    },
  ).then((_) => dialogOpen = false);

  final reporter = ProgressReporter(
    (processed, {int total = 0, String? stage}) {
      state.value = tracker.update(processed, total: total, stage: stage);
    },
    () => cancelled,
  );

  try {
    return await task(reporter);
  } finally {
    if (dialogOpen) {
      // 任务结束（或被取消）后关闭对话框
      navigator.pop();
    }
    state.dispose();
  }
}

String _detailText(ProgressSnapshot snap) {
  if (snap.isComplete) return '已完成';
  if (snap.speedPerSecond != null && snap.etaSeconds != null) {
    final speed = snap.speedPerSecond!.toStringAsFixed(0);
    final eta = snap.etaSeconds!;
    final etaText = eta >= 60
        ? '约 ${(eta / 60).toStringAsFixed(1)} 分钟'
        : '约 $eta 秒';
    return '$speed 条/秒 · 预计剩余 $etaText';
  }
  if (snap.speedPerSecond != null) {
    return '${snap.speedPerSecond!.toStringAsFixed(0)} 条/秒';
  }
  return '正在统计速度…';
}
