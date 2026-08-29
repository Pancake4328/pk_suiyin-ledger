import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'accounts_controller.dart';

final accountsControllerProvider =
    NotifierProvider<AccountsController, List<AccountBrief>>(
  AccountsController.new,
);