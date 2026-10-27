import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database_provider.dart';
import '../../shared/tx_query_service.dart';
import 'transactions_controller.dart';

final transactionsControllerProvider =
    NotifierProvider<TransactionsController, List<TransactionBrief>>(
  TransactionsController.new,
);
/// 三十七期 F2：某账本的**完整历史流水**（按需查库，`autoDispose` 用完即释放）。
///
/// 用途：少数"必须看全历史"的页面（净值趋势、资产页净值图、账户详情流水）。
/// 注意：常规列表/统计一律按区间查库，**不要**再把它当成"全量 state"用。
final fullHistoryTransactionsProvider =
    FutureProvider.autoDispose.family<List<TransactionBrief>, int>(
  (ref, journalId) {
    final db = ref.watch(databaseProvider);
    return TxQueryService.query(db, journalId: journalId);
  },
);
