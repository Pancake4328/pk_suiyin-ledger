import '../data/database.dart';

/// 净资产聚合：口径与 `data/balance_calculator.dart` 严格一致。
///
/// 某时点「净资产」= 该时点**所有账户余额之和**，
/// 而单账户余额 = `initialBalance + Σ(该账户截至该时点全部流水的差额)`。
///
/// 差额规则（与 balance_calculator 一致）：
/// - `expense` / `transfer_out` → 减 amount
/// - `income` / `transfer_in` / `adjust` → 加 amount（adjust 的 amount 可为负）
/// - 其它未知类型 → 0
///
/// 说明：账户表的 `balance` 字段由 recalcAccountBalance 维护，恒等于上式结果，
/// 因此「当前净资产」直接取 Σ balance；历史时点则由当前值**反向扣除其后流水差额**得到，
/// 这样既不需要遍历全部历史重合计算，也保证曲线最新一点与资产页总资产严格相等。
class NetWorthAggregator {
  const NetWorthAggregator._();

  /// 单条流水对账户余额的影响（分）
  static int deltaOf(String type, int amount) {
    switch (type) {
      case 'expense':
      case 'transfer_out':
        return -amount;
      case 'income':
      case 'transfer_in':
      case 'adjust':
        return amount;
      default:
        return 0;
    }
  }

  /// 当前净资产（分）= Σ 账户 balance
  static int currentTotal(List<Account> accounts) =>
      accounts.fold<int>(0, (sum, a) => sum + a.balance);

  /// 净值分解（展示用）：返回 (总资产, 总负债, 净值)。
  ///
  /// - 净值 = Σ(全部启用账户 balance)（与 [currentTotal] 同一口径，是唯一权威值）
  /// - 总资产 = Σ(非信用类账户 balance)，总负债 = Σ(信用类账户 balance 的绝对值)
  /// - 若存在信用类账户为正余额（溢缴）等非常态，仍以净值为准，两栏仅作分解展示
  static ({int assets, int debts, int net}) breakdown(List<Account> accounts) {
    var assets = 0;
    var debts = 0;
    for (final a in accounts) {
      if (a.type == 'credit') {
        debts += a.balance.abs();
      } else {
        assets += a.balance;
      }
    }
    return (assets: assets, debts: debts, net: currentTotal(accounts));
  }

  /// [at] 时点（含该时刻）的净资产（分）
  static int netWorthAt({
    required List<Account> accounts,
    required List<Transaction> txs,
    required DateTime at,
  }) {
    var total = currentTotal(accounts);
    for (final t in txs) {
      if (t.datetime.isAfter(at)) {
        total -= deltaOf(t.type, t.amount);
      }
    }
    return total;
  }

  /// 近 [months] 个月的「月末净资产」序列（自最早月 → 最新月）。
  ///
  /// - 历史月取**该月最后时刻**的净资产
  /// - 当月取**当前时刻**（因此最后一个元素恒等于 [currentTotal]）
  static List<({DateTime at, int netWorth})> monthlySeries({
    required List<Account> accounts,
    required List<Transaction> txs,
    required DateTime now,
    int months = 12,
  }) {
    final out = <({DateTime at, int netWorth})>[];
    for (var i = months - 1; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i);
      final monthEnd = DateTime(m.year, m.month + 1, 0, 23, 59, 59);
      final at = monthEnd.isAfter(now) ? now : monthEnd;
      out.add((
        at: at,
        netWorth: netWorthAt(accounts: accounts, txs: txs, at: at),
      ));
    }
    return out;
  }

  /// 按天取点与按月取点的跨度阈值（天）。
  static const int monthlyThresholdDays = 62;

  /// [start] ~ [end] 范围内的净资产序列（自早 → 晚）。
  ///
  /// [monthly] 为 true 时按月取点（每月最后时刻），否则按天取点（每日最后时刻）。
  /// 超出 [now] 的时点统一收敛到 [now]，因此最后一点恒等于当前净资产。
  static List<({DateTime at, int netWorth})> rangeSeries({
    required List<Account> accounts,
    required List<Transaction> txs,
    required DateTime start,
    required DateTime end,
    DateTime? now,
    required bool monthly,
  }) {
    final cap = now ?? DateTime.now();
    final out = <({DateTime at, int netWorth})>[];
    void add(DateTime candidate) {
      var at = candidate.isAfter(cap) ? cap : candidate;
      if (at.isBefore(start)) at = start;
      out.add((
        at: at,
        netWorth: netWorthAt(accounts: accounts, txs: txs, at: at),
      ));
    }

    if (monthly) {
      var m = DateTime(start.year, start.month);
      final lastMonth = DateTime(end.year, end.month);
      while (!m.isAfter(lastMonth)) {
        add(DateTime(m.year, m.month + 1, 0, 23, 59, 59));
        m = DateTime(m.year, m.month + 1);
      }
    } else {
      var d = DateTime(start.year, start.month, start.day);
      final lastDay = DateTime(end.year, end.month, end.day);
      while (!d.isAfter(lastDay)) {
        add(DateTime(d.year, d.month, d.day, 23, 59, 59));
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // 三十七期 F4：**快速版**序列（O(n log n + 点数·log n)，替代 O(点数 × n)）。
  //
  // 口径与 [rangeSeries] / [monthlySeries] 完全一致（用旧实现做 oracle 对照）：
  // 某时点净资产 = 当前 Σbalance − Σ(delta of 该时点之后的流水)。
  // 做法：流水按时间排序后求 delta 后缀和，每个点二分定位"第一条晚于该点的流水"。
  // ---------------------------------------------------------------------------

  /// 排序后的时间轴 + delta 后缀和（不可变，供多点复用）。
  static ({List<DateTime> times, List<int> suffix}) _prepare(
    List<Transaction> txs,
  ) {
    final sorted = List<Transaction>.of(txs)
      ..sort((a, b) {
        final byTime = a.datetime.compareTo(b.datetime);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
    final times = <DateTime>[];
    final suffix = List<int>.filled(sorted.length + 1, 0);
    for (var i = sorted.length - 1; i >= 0; i--) {
      suffix[i] = suffix[i + 1] + deltaOf(sorted[i].type, sorted[i].amount);
      times.add(sorted[i].datetime);
    }
    final ascendingTimes = times.reversed.toList(growable: false);
    return (times: ascendingTimes, suffix: suffix);
  }

  /// 第一条**晚于** [at] 的流水下标（无则返回 times.length）。
  static int _firstAfter(List<DateTime> times, DateTime at) {
    var lo = 0, hi = times.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (times[mid].isAfter(at)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  /// 快速版 [rangeSeries]（口径完全一致，仅算法不同）。
  static List<({DateTime at, int netWorth})> rangeSeriesFast({
    required List<Account> accounts,
    required List<Transaction> txs,
    required DateTime start,
    required DateTime end,
    DateTime? now,
    required bool monthly,
  }) {
    final prep = _prepare(txs);
    final base = currentTotal(accounts);
    final cap = now ?? DateTime.now();
    int worthAt(DateTime at) =>
        base - prep.suffix[_firstAfter(prep.times, at)];

    final out = <({DateTime at, int netWorth})>[];
    void add(DateTime candidate) {
      var at = candidate.isAfter(cap) ? cap : candidate;
      if (at.isBefore(start)) at = start;
      out.add((at: at, netWorth: worthAt(at)));
    }

    if (monthly) {
      var m = DateTime(start.year, start.month);
      final lastMonth = DateTime(end.year, end.month);
      while (!m.isAfter(lastMonth)) {
        add(DateTime(m.year, m.month + 1, 0, 23, 59, 59));
        m = DateTime(m.year, m.month + 1);
      }
    } else {
      var d = DateTime(start.year, start.month, start.day);
      final lastDay = DateTime(end.year, end.month, end.day);
      while (!d.isAfter(lastDay)) {
        add(DateTime(d.year, d.month, d.day, 23, 59, 59));
        d = DateTime(d.year, d.month, d.day + 1);
      }
    }
    return out;
  }

  /// 快速版 [monthlySeries]（口径完全一致）。
  static List<({DateTime at, int netWorth})> monthlySeriesFast({
    required List<Account> accounts,
    required List<Transaction> txs,
    required DateTime now,
    int months = 12,
  }) {
    final prep = _prepare(txs);
    final base = currentTotal(accounts);
    final out = <({DateTime at, int netWorth})>[];
    for (var i = months - 1; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i);
      final monthEnd = DateTime(m.year, m.month + 1, 0, 23, 59, 59);
      final at = monthEnd.isAfter(now) ? now : monthEnd;
      out.add((
        at: at,
        netWorth: base - prep.suffix[_firstAfter(prep.times, at)],
      ));
    }
    return out;
  }
}
