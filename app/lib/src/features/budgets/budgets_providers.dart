import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'budgets_controller.dart';

final budgetsControllerProvider =
    NotifierProvider<BudgetsController, List<BudgetBrief>>(
  BudgetsController.new,
);