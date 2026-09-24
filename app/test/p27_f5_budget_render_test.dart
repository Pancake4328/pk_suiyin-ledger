import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:suiyin_ledger/src/features/budgets/budget_progress_card.dart';
import 'package:suiyin_ledger/src/features/budgets/budgets_controller.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';

import 'support/render_helper.dart';

/// 二十七期 F5：洞察页预算「一张大卡片」离屏渲染核验（F0 中文字体辅助）。
const String _outPath =
    '/home/pancake/p27_render/p27_f5_budget_single_card.png';

void main() {
  testWidgets('预算大卡片渲染 PNG：中文可读、结构无异常', (tester) async {
    BudgetBrief brief({
      required int id,
      required String name,
      required List<int> cats,
      required int amount,
      required int sort,
    }) =>
        BudgetBrief(
          id: id,
          journalId: 1,
          categoryIds: cats,
          categoryName: name,
          period: BudgetPeriod.month,
          amount: amount,
          periodStart: DateTime(2026, 9, 1),
          recurring: true,
          sort: sort,
        );

    final widget = Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: SectionCard(
            title: '预算',
            action: TextButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('预算设置'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BudgetCard(
                  embedded: true,
                  onTap: () {},
                  budget: brief(
                    id: 1,
                    name: '账本整体',
                    cats: const [],
                    amount: 500000,
                    sort: 0,
                  ),
                  spent: 328000,
                ),
                const SizedBox(height: 6),
                BudgetCard(
                  embedded: true,
                  onTap: () {},
                  budget: brief(
                    id: 2,
                    name: '饮食',
                    cats: const [1],
                    amount: 200000,
                    sort: 1,
                  ),
                  spent: 168000,
                ),
                const SizedBox(height: 6),
                BudgetCard(
                  embedded: true,
                  onTap: () {},
                  budget: brief(
                    id: 3,
                    name: '交通',
                    cats: const [2],
                    amount: 80000,
                    sort: 2,
                  ),
                  spent: 92000,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final file = await renderToPng(
      tester,
      widget,
      _outPath,
      size: const Size(420, 430),
    );
    expect(file.path, _outPath);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(0));
  });
}
