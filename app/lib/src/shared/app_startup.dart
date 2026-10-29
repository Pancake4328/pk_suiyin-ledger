import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 应用启动阶段（三十九期 F1）。
///
/// 背景：主壳与各 tab 页在同一帧注册 postFrame；主壳的 `journals.load()` 是异步的，
/// 页面此时读 `currentJournalId` 还是 null。之前账单页 `_loadMonth()` 直接 return 且无重试，
/// 导致"冷启动进入首页不加载、要下拉刷新"。
///
/// 页面据此（或直接监听 journals）在**首载完成**后自动补一次加载，不再依赖用户下拉。
enum AppStartupState { idle, loading, ready }

final appStartupProvider =
    StateProvider<AppStartupState>((ref) => AppStartupState.idle);
