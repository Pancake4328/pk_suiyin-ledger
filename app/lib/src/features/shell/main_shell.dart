import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:suiyin_ledger/src/shared/ui/app_toast.dart';

import '../../data/database_provider.dart';
import '../accounts/accounts_providers.dart';
import '../accounts/assets_screen.dart';
import '../budgets/budgets_providers.dart';
import '../categories/categories_providers.dart';
import '../goals/goals_providers.dart';
import '../journals/journals_providers.dart';
import '../reports/reports_screen.dart';
import '../settings/settings_screen.dart';
import '../transactions/transactions_providers.dart';
import '../transactions/ledger_screen.dart';
import '../transactions/quick_entry_screen.dart';
import '../transactions/recurrence_service.dart';
import '../../shared/app_startup.dart';
import '../../shared/data_revision.dart';
import '../../shared/app_theme.dart';
import '../../shared/back_exit_guard.dart';
import '../settings/wipe_service.dart';

/// 底部胶囊导航主壳：五页（账单/洞察/记账/资产/设置）。
/// 返回逻辑（十期 Q1）：五个一级页**同级** —— 任意 tab 按返回均为「再按一次返回退出应用」；
/// 侧滑抽屉打开时返回优先关闭抽屉；记账 tab 由 QuickEntry 内层独占三级返回。
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _index = 0;
  bool _loadedOnce = false;

  /// 账单页 Scaffold key：返回键据此优先关闭侧滑 Drawer。
  final GlobalKey<ScaffoldState> _ledgerScaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitial());
  }

  /// 启动首载：登录进入主壳后加载全部数据（旧主页此职责由 HomeScreen._ensureLoaded 承担，
  /// 改版后改为 MainShell 统一触发）。仅执行一次。
  Future<void> _loadInitial() async {
    if (_loadedOnce) return;
    _loadedOnce = true;
    // 三十九期 F1：广播启动阶段，页面可据此在"首载完成"后自动补一次加载。
    ref.read(appStartupProvider.notifier).state = AppStartupState.loading;
    final j = ref.read(journalsControllerProvider.notifier);
    await j.load(); // 先定当前账本
    await ref.read(accountsControllerProvider.notifier).load();
    // 三十七期 F2：首屏只取"最近 N 条 + 当月"，不再全量加载（大账本启动卡顿的根因之一）。
    await ref.read(transactionsControllerProvider.notifier).loadInitial();
    await ref.read(budgetsControllerProvider.notifier).load();
    await ref.read(goalsControllerProvider.notifier).load();
    await ref.read(categoriesControllerProvider.notifier).load();
    await ref.read(tagsControllerProvider.notifier).load();
    // 三十九期 F1：首载完成 → 通知各页面（账单页等）可在就绪后自动加载。
    if (mounted) {
      ref.read(appStartupProvider.notifier).state = AppStartupState.ready;
    }
    // 三十七期 F2：周期生成与自动备份**移出首屏 await 链**，
    // 首帧可交互后再在后台跑（失败静默，行为与原来一致）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 三十八期 F4：再等 2 秒（让首屏交互先稳定），避免与用户进入账单页抢占数据库。
      Future<void>(() async {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        await _checkRecurrence();
        await _runAutoBackup();
      });
    });
  }

  /// 进入主界面时检查周期规则并补齐到期记录（十三期 F4）。
  /// 幂等：重复进入不会重复生成；失败不阻塞进入 App。
  Future<void> _checkRecurrence() async {
    try {
      final db = ref.read(databaseProvider);
      final n = await RecurrenceService(db).generateDueOnLaunch();
      if (n > 0) {
        await ref.read(transactionsControllerProvider.notifier).loadInitial();
        await ref.read(accountsControllerProvider.notifier).load();
        // 四十期 F2：开屏后台生成的数据也要广播，账单页等自缓存页自动刷新
        ref.read(dataRevisionProvider.notifier).bump();
      }
      await RecurrenceService.recordLastError(null);
    } catch (e) {
      // 三十八期 F4：失败不再静默 —— 记下原因，周期规则页可见。
      await RecurrenceService.recordLastError('$e');
    }
  }

  /// 启动自动备份（十期 Q4 补位）：开关开启时备份一次。
  /// 历史上该触发只在已废弃的旧主页 HomeScreen 中调用，导致功能实际失效；
  /// 这里补回主壳首载链路，并自吞异常（备份失败不影响进入应用）。
  Future<void> _runAutoBackup() async {
    try {
      if (!await AutoBackupService.isEnabled()) return;
      await AutoBackupService(ref.read(databaseProvider)).runOnce();
    } catch (_) {
      // 静默失败：用户可在「设置 → 立即备份一次」手动重试
    }
  }

  /// 一级页统一返回确认：2 秒内再按一次退出应用，否则给出提示。
  /// 判定来源为 `backExitGuardProvider`（与记账页共用），切页时会统一重置。
  void _confirmExit() {
    if (ref.read(backExitGuardProvider.notifier).registerPress()) {
      SystemNavigator.pop();
      return;
    }
    showAppToast(context, '再按一次返回退出应用', duration: Duration(seconds: 2));
  }

  /// 切换一级页：**同时**重置退出判定与残留提示（提示与判定同源，避免跨页凑成双击而意外退出）。
  void _switchTo(int index) {
    ref.read(backExitGuardProvider.notifier).reset();
    clearAppToasts(context);
    if (index == _index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      LedgerScreen(scaffoldKey: _ledgerScaffoldKey), // 账单
      const ReportsScreen(), // 洞察
      const QuickEntryScreen(), // 记账
      const AssetsScreen(), // 资产
      const SettingsScreen(), // 设置
    ];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        // ① 侧滑抽屉打开时：返回 = 关闭抽屉（不参与双击退出计数）
        final drawerState = _ledgerScaffoldKey.currentState;
        if (drawerState != null && drawerState.isDrawerOpen) {
          drawerState.closeDrawer();
          ref.read(backExitGuardProvider.notifier).reset();
          return;
        }
        // ② 记账 tab：返回由 QuickEntry 内层独占（逐级回退 / 首层双击退出）
        if (_index == 2) return;
        // ③ 五个一级页同级：任意 tab 均为「再按一次返回退出应用」
        _confirmExit();
      },
      child: Scaffold(
        // 二十一期 F1：让页面内容延伸到悬浮胶囊下方（去掉胶囊底下的方形底色）
        extendBody: true,
        backgroundColor: AppTokens.bg,
        body: SafeArea(
          // 二十一期热修：底部不内缩，页面内容延伸到悬浮胶囊下方（毛玻璃才有真实背景）
          bottom: false,
          child: IndexedStack(index: _index, children: pages),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: AppTokens.navGlassBlurSigma,
                    sigmaY: AppTokens.navGlassBlurSigma,
                  ),
                  child: Container(
                    height: 64,
                    decoration: BoxDecoration(
                      // 透明 + 毛玻璃：不再有实心底色，胶囊悬浮在页面上
                      color: AppTokens.navGlassTint
                          .withValues(alpha: AppTokens.navGlassAlpha),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: Colors.white
                            .withValues(alpha: AppTokens.navGlassBorderAlpha),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _navItem(0, Icons.receipt_long_outlined, '账单'),
                        _navItem(1, Icons.insights_outlined, '洞察'),
                        _navItem(2, Icons.add_circle_outline, '记账',
                            highlight: true),
                        _navItem(3, Icons.account_balance_wallet_outlined, '资产'),
                        _navItem(4, Icons.settings_outlined, '设置'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String label,
      {bool highlight = false}) {
    final selected = _index == index;
    final primary = Theme.of(context).colorScheme.primary;
    final color = selected ? primary : AppTokens.textSecondary;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => _switchTo(index),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? primary.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                highlight && !selected ? Icons.add_circle : icon,
                size: 22,
                color: color,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight:
                      selected ? FontWeight.w600 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
