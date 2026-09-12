import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bookkeeping_app/src/shared/back_exit_guard.dart';

void main() {
  group('返回退出判定（十一期 R1）', () {
    test('首次按键不退出；窗口内第二次按键才退出', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final guard = container.read(backExitGuardProvider.notifier);
      expect(guard.registerPress(), isFalse);
      expect(guard.registerPress(), isTrue);
    });

    test('reset 后判定归零（切页不跨页累积成双击）', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final guard = container.read(backExitGuardProvider.notifier);
      expect(guard.registerPress(), isFalse);
      guard.reset();
      expect(guard.registerPress(), isFalse, reason: '切页后首次返回只能提示、不得退出');
    });

    test('超过 2 秒窗口不退出', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final guard = container.read(backExitGuardProvider.notifier);
      expect(guard.registerPress(), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(guard.registerPress(), isFalse);
    });
  });
}
