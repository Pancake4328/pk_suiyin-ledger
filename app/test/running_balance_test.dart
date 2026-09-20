import 'package:flutter_test/flutter_test.dart';
import 'package:suiyin_ledger/src/data/running_balance.dart';

BalanceRow row(int id, String type, int amount, {int day = 1}) => BalanceRow(
      id: id,
      datetime: DateTime(2026, 1, day, 12),
      type: type,
      amount: amount,
    );

void main() {
  group('runningBalancesAfter', () {
    test('空列表返回空表', () {
      expect(runningBalancesAfter(const <BalanceRow>[], currentBalance: 100), isEmpty);
    });

    test('单笔支出：该笔发生后余额 == 当前余额', () {
      final m = runningBalancesAfter([row(1, 'expense', 300)], currentBalance: 700);
      expect(m[1], 700);
    });

    test('多笔：最新一笔 == 当前余额，且相邻满足 bal(新) = bal(旧) + delta(旧)', () {
      // 1 日支出 300，2 日收入 500，3 日支出 100
      final rows = [row(1, 'expense', 300, day: 1), row(2, 'income', 500, day: 2), row(3, 'expense', 100, day: 3)];
      final m = runningBalancesAfter(rows, currentBalance: 1100);
      expect(m[3], 1100);                    // 最新一笔
      expect(m[2], m[3]! - balanceDeltaOf('expense', 100));  // 1200
      expect(m[1], m[2]! - balanceDeltaOf('income', 500));   // 700
      expect(m[1], 700);
    });

    test('同账户多笔互不相同（核心诉求）', () {
      final rows = [row(1, 'expense', 100, day: 1), row(2, 'expense', 200, day: 2)];
      final m = runningBalancesAfter(rows, currentBalance: 700);
      expect(m[1], 900);
      expect(m[2], 700);
      expect(m[1] != m[2], isTrue);
    });

    test('转账两腿语义：转出减、转入加', () {
      expect(balanceDeltaOf('transfer_out', 500), -500);
      expect(balanceDeltaOf('transfer_in', 500), 500);
      final out = runningBalancesAfter([row(1, 'transfer_out', 500)], currentBalance: 0);
      expect(out[1], 0);
    });

    test('调账：amount 为负即调减', () {
      expect(balanceDeltaOf('adjust', -200), -200);
      final m = runningBalancesAfter([row(1, 'adjust', -200)], currentBalance: 800);
      expect(m[1], 800);
    });

    test('未知类型按 0 处理', () {
      expect(balanceDeltaOf('unknown_type', 999), 0);
      final m = runningBalancesAfter([row(1, 'unknown_type', 999)], currentBalance: 100);
      expect(m[1], 100);
    });

    test('同一时间多笔按 id 倒序稳定（id 大者为更晚一笔）', () {
      final rows = [row(1, 'expense', 100), row(2, 'expense', 200)];
      final m = runningBalancesAfter(rows, currentBalance: 700);
      expect(m[2], 700); // id 大的视为较新
      expect(m[1], 900);
      // 输入顺序颠倒，结果不变
      final m2 = runningBalancesAfter(rows.reversed.toList(), currentBalance: 700);
      expect(m2[1], m[1]);
      expect(m2[2], m[2]);
    });
  });
}
