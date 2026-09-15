import 'package:flutter/material.dart';

import '../../data/database.dart';
import '../../shared/amount_format.dart';
import '../../shared/icons/app_icons.dart';
import 'goals_controller.dart';

/// 存钱目标进度卡片：名称 + 进度条 + 「已存 x / 目标 y」，达成时显示 🎉 与「已达成」。
class GoalProgressCard extends StatelessWidget {
  const GoalProgressCard({
    super.key,
    required this.goal,
    required this.progress,
  });

  final Goal goal;
  final int progress;

  bool get _reached => goal.targetAmount > 0 && progress >= goal.targetAmount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StoredIcon(goal.icon,
                  size: 20, fallback: AppIcons.fallbackCategory),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  goal.name,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              if (_reached)
                const Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: Text(
                    '🎉 已达成',
                    style: TextStyle(
                      color: Colors.green,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: GoalsController.ratio(progress, goal.targetAmount),
            color: _reached
                ? Colors.green
                : Theme.of(context).colorScheme.primary,
            backgroundColor:
                (_reached ? Colors.green : Theme.of(context).colorScheme.primary)
                    .withValues(alpha: 0.12),
          ),
          const SizedBox(height: 4),
          Text(
            '已存 ${formatFen(progress)} / 目标 ${formatFen(goal.targetAmount)}（${(GoalsController.ratio(progress, goal.targetAmount) * 100).round()}%）',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}