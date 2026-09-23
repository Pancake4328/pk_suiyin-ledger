import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/features/auth/auth_providers.dart';
import 'src/features/auth/login_screen.dart';
import 'src/features/shell/main_shell.dart';
import 'src/features/settings/theme_providers.dart';
import 'src/shared/app_theme.dart';
import 'src/shared/app_channel.dart';
import 'src/shared/ui/app_toast.dart';

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    if (!authState.isLoggedIn) {
      ref.read(authControllerProvider.notifier).restoreSession();
    }
    final seedKey = ref.watch(themeSeedProvider);
    return MaterialApp(
      title: AppChannel.title,
      theme: AppTheme.light(themeSeedColor(seedKey)),
      // 提示条生命周期统一入口：全局 messenger key + 路由观察者。
      navigatorKey: appNavigatorKey,
      scaffoldMessengerKey: appScaffoldMessengerKey,
      navigatorObservers: [appToastRouteObserver],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: authState.isLoggedIn ? const MainShell() : const LoginScreen(),
    );
  }
}