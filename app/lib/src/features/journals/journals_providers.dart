import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'journals_controller.dart';

final journalsControllerProvider =
    NotifierProvider<JournalsController, List<JournalBrief>>(
  JournalsController.new,
);