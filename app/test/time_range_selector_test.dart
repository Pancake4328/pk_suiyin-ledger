import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/shared/time_range_selector.dart';

void main() {
  group('resolveRange 周边界', () {
    test('同一周内（周一 ~ now）', () {
      final now = DateTime(2026, 9, 15, 10, 30); // 周二
      final r = resolveRange(RangePreset.week, now);
      expect(r.preset, RangePreset.week);
      expect(r.start, DateTime(2026, 9, 14)); // 周一 00:00
      expect(r.end, now);
      expect(r.start.weekday, DateTime.monday);
    });

    test('跨月：周二所在周的周一在上月末', () {
      final now = DateTime(2026, 9, 1, 8); // 周二
      final r = resolveRange(RangePreset.week, now);
      expect(r.start, DateTime(2026, 8, 31));
      expect(r.end, now);
    });

    test('跨年：元旦所在周的周一在上一年', () {
      final now = DateTime(2026, 1, 1, 8); // 周四
      final r = resolveRange(RangePreset.week, now);
      expect(r.start, DateTime(2025, 12, 29));
      expect(r.end, now);
    });
  });

  group('resolveRange 月边界', () {
    test('本月 1 号 ~ now（含跨月）', () {
      final now = DateTime(2026, 9, 15, 23);
      final r = resolveRange(RangePreset.month, now);
      expect(r.preset, RangePreset.month);
      expect(r.start, DateTime(2026, 9, 1));
      expect(r.end, now);
    });

    test('跨年：1 月仍取本月 1 号', () {
      final now = DateTime(2026, 1, 5, 9);
      final r = resolveRange(RangePreset.month, now);
      expect(r.start, DateTime(2026, 1, 1));
      expect(r.start.month, 1);
      expect(r.end, now);
    });
  });

  group('resolveRange 年与自定义边界', () {
    test('今年 1 月 1 号 ~ now', () {
      final now = DateTime(2026, 9, 15, 12);
      final r = resolveRange(RangePreset.year, now);
      expect(r.preset, RangePreset.year);
      expect(r.start, DateTime(2026, 1, 1));
      expect(r.end, now);
    });

    test('自定义：起止为当天', () {
      final now = DateTime(2026, 9, 15, 12);
      final r = resolveRange(RangePreset.custom, now);
      expect(r.preset, RangePreset.custom);
      expect(r.start, DateTime(2026, 9, 15));
      expect(r.end, now);
    });
  });
}
