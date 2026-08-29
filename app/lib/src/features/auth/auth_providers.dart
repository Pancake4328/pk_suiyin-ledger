import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_controller.dart';

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);