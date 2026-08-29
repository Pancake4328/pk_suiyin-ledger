import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import 'transfer_service.dart';

final transferServiceProvider = Provider<TransferService>(
  (ref) => TransferService(ref.watch(databaseProvider)),
);

/// 转账操作封装：直接调用 service，返回 pairId。
/// 流水列表的刷新由调用方在拿到结果后触发（invalidate/重新 load），
/// 此处不耦合既有 TransactionsController 的刷新时机。
extension TransferActions on Ref {
  Future<int> doTransfer({
    required int fromAccountId,
    required int toAccountId,
    required int amount,
    DateTime? datetime,
    String note = '',
  }) async {
    return read(transferServiceProvider).transfer(
      fromAccountId: fromAccountId,
      toAccountId: toAccountId,
      amount: amount,
      datetime: datetime,
      note: note,
    );
  }
}