import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/balance_calculator.dart';
import '../../data/database_provider.dart';
import '../../shared/app_theme.dart';
import '../../shared/ui/app_scaffold.dart';
import '../../shared/ui/soft_button.dart';

/// 余额体检：校验「逐笔余额（balance_after）」与「账户余额」的一致性。
/// 只读报告 + 一键按流水重算修复（二十期余额落库的自检入口）。
class BalanceCheckScreen extends ConsumerStatefulWidget {
  const BalanceCheckScreen({super.key});

  @override
  ConsumerState<BalanceCheckScreen> createState() => _BalanceCheckScreenState();
}

class _BalanceCheckScreenState extends ConsumerState<BalanceCheckScreen> {
  bool _running = false;
  List<String>? _problems;

  Future<void> _check() async {
    setState(() => _running = true);
    final db = ref.read(databaseProvider);
    final problems = await verifyRunningBalances(db);
    if (!mounted) return;
    setState(() {
      _problems = problems;
      _running = false;
    });
  }

  Future<void> _repair() async {
    setState(() => _running = true);
    final db = ref.read(databaseProvider);
    final accounts = await db.select(db.accounts).get();
    for (final a in accounts) {
      await recalcAccountBalances(db, a.id);
    }
    if (!mounted) return;
    final problems = await verifyRunningBalances(db);
    if (!mounted) return;
    setState(() {
      _problems = problems;
      _running = false;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已按流水重算全部账户余额')));
  }

  @override
  Widget build(BuildContext context) {
    final problems = _problems;
    return AppScaffold(
      title: '余额体检',
      children: [
        const Text(
          '检查每一笔流水「发生后的账户余额」是否与账户当前余额、流水差额序列一致。'
          '若发现不一致，可一键按流水重算修复。',
          style: TextStyle(fontSize: AppTokens.fontTileSubtitle),
        ),
        const SizedBox(height: 16),
        SoftButton(
          label: _running ? '检查中…' : '开始体检',
          icon: Icons.health_and_safety_outlined,
          onPressed: _running ? null : _check,
        ),
        const SizedBox(height: 12),
        if (problems != null) ...[
          if (problems.isEmpty)
            const Row(
              children: [
                Icon(Icons.check_circle_outline, color: Colors.green),
                SizedBox(width: 8),
                Expanded(child: Text('全部一致 ✓')),
              ],
            )
          else ...[
            Text('发现 ${problems.length} 处不一致：',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final p in problems)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('• $p',
                    style: const TextStyle(
                        fontSize: AppTokens.fontTileSubtitle)),
              ),
            const SizedBox(height: 16),
            SoftButton(
              label: '一键修复（按流水重算）',
              icon: Icons.build_outlined,
              onPressed: _running ? null : _repair,
            ),
          ],
        ],
      ],
    );
  }
}
