import 'package:flutter/material.dart';

/// 二十七期 F1：全站统一提示条（黑条 SnackBar）入口。
///
/// 目标行为（决策 D12–D15）：
/// - 新提示**立即替换**旧提示，不排队、不堆叠；
/// - 短时间内的**相同文本**合并忽略（去重）；
/// - **返回 / 切换页面**时自动清除当前提示（见 [AppToastRouteObserver]）。
///
/// 外观完全沿用既有黑条样式（由全局 `snackBarTheme` 决定），[AppToastKind]
/// 仅作为语义标注保留，当前不改变外观。

/// 提示语义类型（info/success/warning/error）。
///
/// 目前仅作标注，供后续按需选择图标或强调色，不改变现有黑条外观。
enum AppToastKind { info, success, warning, error }

/// 根 [MaterialApp] 的导航 key，供路由观察者与全局提示定位使用。
final GlobalKey<NavigatorState> appNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'appNavigatorKey');

/// 根 [MaterialApp] 的 [ScaffoldMessenger] key，提示条统一经此显示。
final GlobalKey<ScaffoldMessengerState> appScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>(debugLabel: 'appScaffoldMessengerKey');

ScaffoldMessengerState? _activeMessenger;
String? _activeMessage;

ScaffoldMessengerState? _resolveMessenger(BuildContext context) {
  final keyed = appScaffoldMessengerKey.currentState;
  if (keyed != null) return keyed;
  final navContext = appNavigatorKey.currentContext;
  if (navContext != null) {
    final viaNav = ScaffoldMessenger.maybeOf(navContext);
    if (viaNav != null) return viaNav;
  }
  return ScaffoldMessenger.maybeOf(context);
}

/// Material 3 浮动提示条的默认外边距，与 [SnackBar] 默认 `insetPadding`
/// （`EdgeInsets.fromLTRB(15, 5, 15, 10)`）保持一致。
///
/// 传 [showAppToast.bottomInset] 时在此基础之上加大 `bottom`，从而在**不改变
/// 水平边距与外观**的前提下把提示条整体上抬。
const EdgeInsets _floatingSnackBarBaseMargin = EdgeInsets.fromLTRB(15, 5, 15, 10);

/// 显示一条统一提示。
///
/// - 先 [ScaffoldMessengerState.removeCurrentSnackBar] 再显示 → 新提示立即
///   替换旧的，绝不排队；
/// - 同一 [ScaffoldMessengerState] 上正在展示的**相同文本**会被忽略（去重）；
/// - [kind] 为语义标注（当前不影响外观），[duration] 可覆盖默认时长；
/// - [bottomInset]（三十二期 F2）：**按需**把浮动提示条上抬到页面底部固定
///   按钮（如保存）之上。默认 `0` = 完全保持既有沉底行为；传入后仅加大
///   `SnackBar.margin.bottom`（默认底距 + [bottomInset] + 系统底部安全区），
///   颜色/圆角/文案/水平边距一律不变。
void showAppToast(
  BuildContext context,
  String message, {
  AppToastKind kind = AppToastKind.info,
  Duration? duration,
  double bottomInset = 0,
}) {
  final messenger = _resolveMessenger(context);
  if (messenger == null) return;

  // 去重：同一 messenger 上正在显示的相同文本直接忽略。
  if (identical(_activeMessenger, messenger) && _activeMessage == message) {
    return;
  }
  _activeMessenger = messenger;
  _activeMessage = message;

  messenger.removeCurrentSnackBar();

  // 默认不设 margin（走主题默认沉底浮动）；只有显式要求避让时才上抬。
  // 上抬必须为 floating 行为（margin 仅 floating 可用）：全站主题已是 floating，
  // 这里再显式声明一次，保证在非主题环境（如个别测试壳）下也不触发断言。
  final EdgeInsets? margin = bottomInset <= 0
      ? null
      : _floatingSnackBarBaseMargin.copyWith(
          bottom: _floatingSnackBarBaseMargin.bottom +
              bottomInset +
              MediaQuery.viewPaddingOf(context).bottom,
        );
  final SnackBarBehavior? behavior =
      margin == null ? null : SnackBarBehavior.floating;

  final bar = duration == null
      ? SnackBar(content: Text(message), margin: margin, behavior: behavior)
      : SnackBar(
          content: Text(message),
          duration: duration,
          margin: margin,
          behavior: behavior,
        );
  messenger.showSnackBar(bar).closed.then((_) {
    if (identical(_activeMessenger, messenger) && _activeMessage == message) {
      _activeMessenger = null;
      _activeMessage = null;
    }
  });
}

/// 立即清除当前提示并重置去重状态。
///
/// 优先使用根 [ScaffoldMessenger]；无全局 key 时（如独立 widget 测试）
/// 可回退到传入的 [context]。
void clearAppToasts([BuildContext? context]) {
  _activeMessenger = null;
  _activeMessage = null;
  final messenger = _resolveMessengerNullable(context);
  messenger?.removeCurrentSnackBar();
}

ScaffoldMessengerState? _resolveMessengerNullable(BuildContext? context) {
  final keyed = appScaffoldMessengerKey.currentState;
  if (keyed != null) return keyed;
  final navContext = appNavigatorKey.currentContext;
  if (navContext != null) {
    final viaNav = ScaffoldMessenger.maybeOf(navContext);
    if (viaNav != null) return viaNav;
  }
  return context == null ? null : ScaffoldMessenger.maybeOf(context);
}

/// 监听路由变化：返回 / 切换页面（push/pop/replace/remove）时清除提示。
///
/// 注册位置：`app/lib/app.dart` 的根 [MaterialApp.navigatorObservers]。
class AppToastRouteObserver extends RouteObserver<ModalRoute<void>> {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    clearAppToasts();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    clearAppToasts();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    clearAppToasts();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    clearAppToasts();
  }
}

/// 全局唯一的提示路由观察者实例，挂到根 [MaterialApp.navigatorObservers]。
final AppToastRouteObserver appToastRouteObserver = AppToastRouteObserver();
