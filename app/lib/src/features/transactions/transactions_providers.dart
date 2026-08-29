import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'transactions_controller.dart';

final transactionsControllerProvider =
    NotifierProvider<TransactionsController, List<TransactionBrief>>(
  TransactionsController.new,
);