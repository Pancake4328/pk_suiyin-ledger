import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/ui/progress_dialog.dart';

/// 三十九期 F2：进度快照/速率/ETA 计算（时钟可注入，结果确定）。
void main() {
  test('样本不足时不给速率/ETA（UI 显示"计算中"）', () {
    var t = DateTime(2026);
    final tracker = ProgressTracker(clock: () => t);
    final s1 = tracker.update(10, total: 1000);
    expect(s1.speedPerSecond, isNull);
    expect(s1.etaSeconds, isNull);
    expect(s1.fraction, 0.01);

    t = t.add(const Duration(milliseconds: 100));
    final s2 = tracker.update(20, total: 1000);
    expect(s2.speedPerSecond, isNull, reason: '时间跨度不足 minSpan');
  });

  test('稳定速率下 ETA 正确', () {
    var t = DateTime(2026);
    final tracker = ProgressTracker(clock: () => t);
    tracker.update(0, total: 1000);
    t = t.add(const Duration(seconds: 1));
    tracker.update(100, total: 1000); // 100 条/秒
    t = t.add(const Duration(seconds: 1));
    final snap = tracker.update(200, total: 1000);
    expect(snap.speedPerSecond, closeTo(100, 0.01));
    expect(snap.etaSeconds, 8, reason: '剩 800 条 / 100 条每秒 = 8 秒');
    expect(snap.fraction, 0.2);
  });

  test('滑动窗口只取最近 3 秒（早先慢速不影响当前速率）', () {
    var t = DateTime(2026);
    final tracker = ProgressTracker(clock: () => t);
    tracker.update(0, total: 10000);
    t = t.add(const Duration(seconds: 1));
    tracker.update(10, total: 10000); // 前 1 秒只 10 条
    t = t.add(const Duration(seconds: 3)); // 越过窗口，旧样本被淘汰
    tracker.update(3010, total: 10000);
    t = t.add(const Duration(seconds: 1));
    final snap = tracker.update(6010, total: 10000);
    expect(snap.speedPerSecond, isNotNull);
    expect(snap.speedPerSecond!, greaterThan(1000),
        reason: '窗口内是快速阶段，不应被早期慢速拉低');
  });

  test('无总数时不确定进度条（fraction == null）且不报 ETA', () {
    var t = DateTime(2026);
    final tracker = ProgressTracker(clock: () => t);
    tracker.update(5);
    t = t.add(const Duration(seconds: 1));
    final snap = tracker.update(50);
    expect(snap.fraction, isNull);
    expect(snap.etaSeconds, isNull);
    expect(snap.speedPerSecond, isNotNull);
  });

  test('处理数不涨（卡住）时不产生负 ETA', () {
    var t = DateTime(2026);
    final tracker = ProgressTracker(clock: () => t);
    tracker.update(100, total: 1000);
    t = t.add(const Duration(seconds: 1));
    final snap = tracker.update(100, total: 1000);
    expect(snap.etaSeconds, isNull);
  });
}
