import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';

/// 三十五期 F1：预算周期模型扩展（日/周/月/季/年）+ 锚点推进 + 窗口定位。
///
/// 口径：`period_start` 是**锚点**；循环预算第 n 期 = 锚点按日历推进 n 次（月/季/年保留锚点日并夹取）。
void main() {
  BudgetBrief brief({
    required BudgetPeriod period,
    required DateTime periodStart,
    bool recurring = true,
    DateTime? endDate,
    int amount = 10000,
    List<int> categoryIds = const [],
    int sort = 0,
  }) =>
      BudgetBrief(
        id: 1,
        journalId: 1,
        categoryIds: categoryIds,
        categoryName: '账本整体',
        period: period,
        amount: amount,
        periodStart: periodStart,
        recurring: recurring,
        sort: sort,
        endDate: endDate,
      );

  group('枚举与分组顺序（D10=A：日 → 周 → 月 → 季 → 年）', () {
    test('displayOrder / label / parse 往返', () {
      expect(BudgetPeriod.day.displayOrder, 0);
      expect(BudgetPeriod.week.displayOrder, 1);
      expect(BudgetPeriod.month.displayOrder, 2);
      expect(BudgetPeriod.quarter.displayOrder, 3);
      expect(BudgetPeriod.year.displayOrder, 4);
      expect(BudgetPeriod.week.label, '周');
      for (final p in BudgetPeriod.values) {
        expect(BudgetPeriod.parse(p.toStr()), p);
      }
    });

    test('sortBaseFor 五档互不相同（组内重排不会串组）', () {
      final bases = {for (final p in BudgetPeriod.values) BudgetsController.sortBaseFor(p)};
      expect(bases.length, 5);
      // 月/季/年沿用旧基址，保证既有数据 sort 值不变
      expect(BudgetsController.sortBaseFor(BudgetPeriod.month), 0);
      expect(BudgetsController.sortBaseFor(BudgetPeriod.quarter), 1000);
      expect(BudgetsController.sortBaseFor(BudgetPeriod.year), 2000);
    });

    test('orderedForDisplay 先按组序（日→周→月→季→年），组内再按 sort', () {
      final ordered = BudgetsController.orderedForDisplay([
        brief(period: BudgetPeriod.year, periodStart: DateTime(2026, 1, 1), categoryIds: const [5]),
        brief(period: BudgetPeriod.day, periodStart: DateTime(2026, 10, 1), categoryIds: const [1]),
        brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 10, 1), categoryIds: const [2], sort: 5),
        brief(period: BudgetPeriod.week, periodStart: DateTime(2026, 10, 5), categoryIds: const [3]),
        brief(period: BudgetPeriod.quarter, periodStart: DateTime(2026, 10, 1), categoryIds: const [4]),
      ]);
      expect(ordered.map((b) => b.period), [
        BudgetPeriod.day,
        BudgetPeriod.week,
        BudgetPeriod.month,
        BudgetPeriod.quarter,
        BudgetPeriod.year,
      ]);
    });
  });

  group('锚点推进 advanceAnchor（月末夹取）', () {
    test('月：31 号锚点跨 2 月 → 28/29 号，且不会永久退化为 28', () {
      final anchor = DateTime(2026, 1, 31);
      expect(BudgetsController.advanceAnchor(BudgetPeriod.month, anchor, 1), DateTime(2026, 2, 28));
      expect(BudgetsController.advanceAnchor(BudgetPeriod.month, anchor, 2), DateTime(2026, 3, 31));
      expect(BudgetsController.advanceAnchor(BudgetPeriod.month, anchor, 3), DateTime(2026, 4, 30));
      expect(BudgetsController.advanceAnchor(BudgetPeriod.month, anchor, 4), DateTime(2026, 5, 31));
    });

    test('月：闰年 2/29 锚点 → 次年 2/28', () {
      final anchor = DateTime(2024, 2, 29);
      expect(BudgetsController.advanceAnchor(BudgetPeriod.month, anchor, 12),
          DateTime(2025, 2, 28));
    });

    test('季 / 年：保留锚点月日', () {
      final anchor = DateTime(2026, 3, 1);
      expect(BudgetsController.advanceAnchor(BudgetPeriod.quarter, anchor, 1), DateTime(2026, 6, 1));
      expect(BudgetsController.advanceAnchor(BudgetPeriod.year, anchor, 1), DateTime(2027, 3, 1));
    });

    test('周 / 日：等差推进', () {
      final anchor = DateTime(2026, 10, 5);
      expect(BudgetsController.advanceAnchor(BudgetPeriod.week, anchor, 1), DateTime(2026, 10, 12));
      expect(BudgetsController.advanceAnchor(BudgetPeriod.day, anchor, 3), DateTime(2026, 10, 8));
    });
  });

  group('窗口定位 windowStartAt（自定义起始天）', () {
    test('每月 5 号锚点：10/3 落在 9/5 期，10/6 落在 10/5 期', () {
      final anchor = DateTime(2026, 9, 5);
      expect(BudgetsController.windowStartAt(BudgetPeriod.month, anchor, DateTime(2026, 10, 3)),
          DateTime(2026, 9, 5));
      expect(BudgetsController.windowStartAt(BudgetPeriod.month, anchor, DateTime(2026, 10, 6)),
          DateTime(2026, 10, 5));
    });

    test('每周一锚点：周三参考日落在本周（周一）期', () {
      final anchor = DateTime(2026, 10, 5); // 周一
      expect(BudgetsController.windowStartAt(BudgetPeriod.week, anchor, DateTime(2026, 10, 7)),
          DateTime(2026, 10, 5));
      expect(BudgetsController.windowStartAt(BudgetPeriod.week, anchor, DateTime(2026, 10, 12)),
          DateTime(2026, 10, 12));
    });

    test('参考日早于锚点：向前回退到包含它的那一期', () {
      final anchor = DateTime(2026, 10, 20);
      // 锚点 10/20 → 各期 8/20–9/20、7/20–8/20…；参考 8/15 落在 **7/20–8/20** 这一期
      expect(BudgetsController.windowStartAt(BudgetPeriod.month, anchor, DateTime(2026, 8, 15)),
          DateTime(2026, 7, 20));
    });
  });

  group('锚点构造 anchorFor（默认规则与旧行为一致）', () {
    test('默认：日=当天 / 周=本周一 / 月=1 号 / 季=当季首日 / 年=1/1', () {
      final d = DateTime(2026, 10, 7); // 周三
      expect(BudgetsController.anchorFor(BudgetPeriod.day, d), DateTime(2026, 10, 7));
      expect(BudgetsController.anchorFor(BudgetPeriod.week, d), DateTime(2026, 10, 5));
      expect(BudgetsController.anchorFor(BudgetPeriod.month, d), DateTime(2026, 10, 1));
      expect(BudgetsController.anchorFor(BudgetPeriod.quarter, d), DateTime(2026, 10, 1));
      expect(BudgetsController.anchorFor(BudgetPeriod.year, d), DateTime(2026, 1, 1));
      // 与旧 periodStartOf 完全一致（兼容既有测试与旧数据）
      for (final p in [BudgetPeriod.month, BudgetPeriod.quarter, BudgetPeriod.year]) {
        expect(BudgetsController.anchorFor(p, d), BudgetsController.periodStartOf(p, d));
      }
    });

    test('自定义：每月 5 号 / 每周三 / 每年 3-1 / 每季 2-1', () {
      final d = DateTime(2026, 10, 3);
      expect(BudgetsController.anchorFor(BudgetPeriod.month, d, dayOfMonth: 5),
          DateTime(2026, 9, 5), reason: '10 月 5 号还没到 → 用 9/5（窗口需包含参考日）');
      expect(BudgetsController.anchorFor(BudgetPeriod.month, DateTime(2026, 10, 8), dayOfMonth: 5),
          DateTime(2026, 10, 5));
      expect(BudgetsController.anchorFor(BudgetPeriod.week, d, weekday: 3), DateTime(2026, 9, 30));
      expect(BudgetsController.anchorFor(BudgetPeriod.year, DateTime(2026, 10, 1), month: 3, dayOfMonth: 1),
          DateTime(2026, 3, 1));
      expect(BudgetsController.anchorFor(BudgetPeriod.quarter, DateTime(2026, 10, 1), month: 2, dayOfMonth: 1),
          DateTime(2026, 8, 1));
    });

    test('自定义日超出该月天数时夹取（每月 31 号在 2 月 → 28 号）', () {
      final anchor = BudgetsController.anchorFor(BudgetPeriod.month, DateTime(2026, 2, 10),
          dayOfMonth: 31);
      expect(anchor, DateTime(2026, 1, 31), reason: '2 月没有 31 号，参考 2/10 时窗口应由 1/31 开启');
    });
  });

  group('windowOf：切换参考日即切换窗口（修 I1 的底座）', () {
    test('每月 5 号循环预算：参考 9/20 → 9/5–10/5；参考 10/6 → 10/5–11/5', () {
      final b = brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 9, 5));
      final w1 = BudgetsController.windowOf(b, reference: DateTime(2026, 9, 20));
      expect(w1.start, DateTime(2026, 9, 5));
      expect(w1.end, DateTime(2026, 10, 5));
      expect(w1.active, isTrue);
      final w2 = BudgetsController.windowOf(b, reference: DateTime(2026, 10, 6));
      expect(w2.start, DateTime(2026, 10, 5));
      expect(w2.end, DateTime(2026, 11, 5));
    });

    test('月预算：参考 8 月 / 9 月 / 10 月，窗口逐月移动', () {
      final b = brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 1, 1));
      for (final m in [8, 9, 10]) {
        final w = BudgetsController.windowOf(b, reference: DateTime(2026, m, 15));
        expect(w.start, DateTime(2026, m, 1));
        expect(w.end, DateTime(2026, m + 1, 1));
      }
    });

    test('周预算：参考日不同则窗口按周移动', () {
      final b = brief(period: BudgetPeriod.week, periodStart: DateTime(2026, 10, 5));
      final w = BudgetsController.windowOf(b, reference: DateTime(2026, 10, 21));
      expect(w.start, DateTime(2026, 10, 19));
      expect(w.end, DateTime(2026, 10, 26));
    });

    test('季度预算（D3=A）：参考 11 月 → 10/1–次年 1/1', () {
      final b = brief(period: BudgetPeriod.quarter, periodStart: DateTime(2026, 1, 1));
      final w = BudgetsController.windowOf(b, reference: DateTime(2026, 11, 5));
      expect(w.start, DateTime(2026, 10, 1));
      expect(w.end, DateTime(2027, 1, 1));
    });

    test('锚点在未来：窗口停在锚点段且未激活', () {
      final b = brief(period: BudgetPeriod.month, periodStart: DateTime(2026, 12, 1));
      final w = BudgetsController.windowOf(b, reference: DateTime(2026, 10, 15));
      expect(w.start, DateTime(2026, 12, 1));
      expect(w.active, isFalse);
    });

    test('非循环预算：窗口固定、不随参考日变化（D2=A）', () {
      final b = brief(
        period: BudgetPeriod.month,
        periodStart: DateTime(2026, 8, 10),
        recurring: false,
        endDate: DateTime(2026, 9, 9),
      );
      final w1 = BudgetsController.windowOf(b, reference: DateTime(2026, 8, 20));
      final w2 = BudgetsController.windowOf(b, reference: DateTime(2026, 12, 1));
      expect(w1.start, DateTime(2026, 8, 10));
      expect(w1.end, DateTime(2026, 9, 10));
      expect(w2.start, w1.start);
      expect(w2.end, w1.end);
      expect(w1.active, isTrue);
      expect(w2.active, isFalse);
    });
  });

  group('旧数据零迁移（锚点都在 1 号 → 行为与三十四期一致）', () {
    test('月/季/年：与旧的 periodStartOf 口径逐项一致', () {
      final ref = DateTime(2026, 10, 15);
      for (final p in [BudgetPeriod.month, BudgetPeriod.quarter, BudgetPeriod.year]) {
        final anchor = BudgetsController.periodStartOf(p, ref);
        final w = BudgetsController.windowOf(
          brief(period: p, periodStart: anchor),
          reference: ref,
        );
        expect(w.start, anchor, reason: '锚点即当期首日');
        expect(BudgetsController.advanceAnchor(p, w.start, 1), w.end);
        expect(w.active, isTrue);
      }
    });
  });
}
