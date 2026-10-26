import 'package:flutter/material.dart';
import 'package:suiyin_ledger/src/shared/amount_format.dart';
import 'package:suiyin_ledger/src/shared/app_theme.dart';
import 'package:suiyin_ledger/src/shared/ui/section_card.dart';
import 'budgets_controller.dart';

/// 预算卡片：与全站一致的卡片外观（复用 [SectionCard]），内嵌预算进度内容。
///
/// [onTap] 非空时显示右侧箭头并整卡可点（洞察页 → 预算流水页）。
/// [embedded] 为 true 时不再自带 [SectionCard]，改为「内嵌浅色小卡」形态，
/// 供洞察页预算区放入一张大卡片内（子卡更紧凑、视觉成组）。
class BudgetCard extends StatelessWidget {
  const BudgetCard({
    super.key,
    required this.budget,
    required this.spent,
    this.onTap,
    this.embedded = false,
    this.ended = false,
    this.rangeText,
  });

  final BudgetBrief budget;
  final int spent;
  final VoidCallback? onTap;
  final bool embedded;

  /// 三十四期 F1 / D2=C：窗口已结束（非循环且过期）→ 收进「历史预算」分组灰显，
  /// 不再用超支/预警色，也不显示超支徽标。
  final bool ended;

  /// 三十五期 F2：该卡当前统计窗口的区间文案（如 `10/5–11/5`）。
  /// 洞察页/账单页切月时随窗口变化；为空则不显示。
  final String? rangeText;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        Expanded(
          child: BudgetProgressCard(
            budget: budget,
            spent: spent,
            ended: ended,
            rangeText: rangeText,
          ),
        ),
        if (onTap != null) ...[
          const SizedBox(width: 4),
          const Icon(
            Icons.chevron_right,
            size: 18,
            color: AppTokens.textTertiary,
          ),
        ],
      ],
    );
    if (embedded) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            color: AppTokens.surfaceSunk,
            borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          ),
          child: row,
        ),
      );
    }
    return SectionCard(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        child: row,
      ),
    );
  }
}

/// 预算进度卡片：分类/账本整体名 + 周期 + 进度条（healthy 蓝/warning 橙/exceeded 红）+ 金额文本。
class BudgetProgressCard extends StatelessWidget {
  const BudgetProgressCard({
    super.key,
    required this.budget,
    required this.spent,
    this.ended = false,
    this.rangeText,
  });

  final BudgetBrief budget;
  final int spent;

  /// 统计窗口区间文案（切月时变化）。
  final String? rangeText;

  /// 窗口已结束（历史预算）：灰显、不参与预警（三十四期 F1 / D2=C）。
  final bool ended;

  int get _amount => budget.amount;

  BudgetStatus get _status => BudgetsController.statusOf(spent, _amount);

  Color get _barColor => ended
      ? AppTokens.textTertiary
      : switch (_status) {
          BudgetStatus.exceeded => Colors.red,
          BudgetStatus.warning => Colors.orange,
          BudgetStatus.healthy => Colors.blue,
        };

  String get _periodText => budget.period.label;

  int get _percent {
    if (_amount <= 0) return 100;
    return ((spent / _amount) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${budget.categoryName}预算（$_periodText）',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: ended ? AppTokens.textSecondary : null,
                      ),
                ),
              ),
              if (ended)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    '已结束',
                    style: TextStyle(
                      color: AppTokens.textTertiary,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                )
              else if (_status == BudgetStatus.exceeded)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Text(
                    '已超支',
                    style: TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          if (rangeText != null && rangeText!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              '区间 $rangeText',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTokens.textTertiary,
                    fontSize: AppTokens.fontGroupSubtitle,
                  ),
            ),
          ],
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: _amount <= 0 ? 1 : (spent / _amount).clamp(0.0, 1.0),
            color: _barColor,
            backgroundColor: _barColor.withValues(alpha: 0.15),
          ),
          const SizedBox(height: 4),
          Text(
            '已用 ${formatFen(spent)} / 预算 ${formatFen(_amount)}（$_percent%）',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: ended ? AppTokens.textTertiary : null,
                ),
          ),
        ],
      ),
    );
  }
}