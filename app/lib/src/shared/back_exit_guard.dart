import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 返回退出判定（十一期 R1 · 单一判定源）。
///
/// 背景：主壳（`MainShell`）与记账页（`QuickEntryScreen`）原先**各持一份**双击退出计时器，
/// 切换一级页面只重置主壳那份 → 记账页残留判定可与其它页面的按键凑成"双击"而**意外退出应用**。
/// 现统一由本 Notifier 持有唯一判定，切页/关抽屉/逐级回退时统一 `reset()`。
class BackExitGuard extends Notifier<DateTime?> {
  /// 判定窗口：2 秒内再次返回视为确认退出。
  static const Duration window = Duration(seconds: 2);

  @override
  DateTime? build() => null;

  /// 记录一次返回按键：距上次按下不超过 [window] 时返回 true（应退出应用），否则 false（需提示）。
  bool registerPress() {
    final now = DateTime.now();
    final last = state;
    state = now;
    return last != null && now.difference(last) < window;
  }

  /// 重置判定（切换一级页面 / 关闭抽屉 / 逐级回退时调用）。
  void reset() => state = null;
}

final backExitGuardProvider =
    NotifierProvider<BackExitGuard, DateTime?>(BackExitGuard.new);
