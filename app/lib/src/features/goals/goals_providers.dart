import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import 'goals_controller.dart';

final goalsControllerProvider =
    NotifierProvider<GoalsController, List<Goal>>(
  GoalsController.new,
);