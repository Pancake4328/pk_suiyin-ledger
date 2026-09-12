import 'package:flutter_test/flutter_test.dart';

import 'package:bookkeeping_app/src/features/accounts/account_tx_sort.dart';
import 'package:bookkeeping_app/src/features/transactions/transactions_controller.dart';

TransactionBrief _tx(int id, int accountId, DateTime dt) => TransactionBrief(
      id: id,
      journalId: 1,
      accountId: accountId,
      type: 'expense',
      amount: 100,
      categoryId: null,
      datetime: dt,
      note: '',
      recurrence: null,
    );

void main() {
  group('账户流水排序（十期 Q4）', () {
    test('时间倒序；同一时刻按 id 倒序（顺序稳定）', () {
      final base = DateTime(2026, 9, 12, 10, 0);
      final list = [
        _tx(1, 7, base),
        _tx(3, 7, base),
        _tx(2, 7, base.add(const Duration(minutes: 5))),
        _tx(5, 9, base),
      ];
      final sorted = sortAccountTransactions(list);
      expect(sorted.map((t) => t.id).toList(), [2, 5, 3, 1]);
    });

    test('不修改入参列表（返回新列表）', () {
      final base = DateTime(2026, 9, 12, 10, 0);
      final list = [_tx(1, 7, base), _tx(2, 7, base.add(const Duration(hours: 1)))];
      final sorted = sortAccountTransactions(list);
      expect(sorted.first.id, 2);
      expect(list.first.id, 1);
    });
  });
}
