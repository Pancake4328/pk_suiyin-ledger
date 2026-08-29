import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import 'categories_controller.dart';

final categoriesControllerProvider =
    NotifierProvider<CategoriesController, List<CategoryNode>>(
  CategoriesController.new,
);

final tagsControllerProvider = NotifierProvider<TagsController, List<Tag>>(
  TagsController.new,
);