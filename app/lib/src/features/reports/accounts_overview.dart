import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database.dart';
import '../../data/database_provider.dart';
import '../../shared/amount_format.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/report_cache.dart';

/// 单个账户的一览行数据（含停用标记）。
class AccountOverviewItem {
  const AccountOverviewItem({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.balance,
    required this.active,
  });

  final int id;
  final String name;
  final String icon;
  final String? color;
  final int balance;
  final bool active;
}

/// 账户一览数据（纯数据类，可测试）：
/// accounts 含当前账本全部账户（含停用），totalActive 仅累加活跃账户余额。
class AccountsOverviewData {
  const AccountsOverviewData({
    required this.accounts,
    required this.totalActive,
  });

  /// 当前账本全部账户（含停用账户）。
  final List<AccountOverviewItem> accounts;

  /// 总资产 = Σ 活跃账户余额（分）；停用账户不计入。
  final int totalActive;

  /// 计算某账本全部账户及总资产（同账户页同源：accounts 表 balance 字段）。
  static Future<AccountsOverviewData> compute(
    AppDatabase db, {
    required int journalId,
  }) async {
    final rows =
        await (db.select(db.accounts)
              ..where((t) => t.journalId.equals(journalId))
              ..orderBy([
                (t) => OrderingTerm.desc(t.active),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .get();
    var totalActive = 0;
    final accounts = <AccountOverviewItem>[];
    for (final row in rows) {
      if (row.active) {
        totalActive += row.balance;
      }
      accounts.add(
        AccountOverviewItem(
          id: row.id,
          name: row.name,
          icon: row.icon,
          color: row.color,
          balance: row.balance,
          active: row.active,
        ),
      );
    }
    return AccountsOverviewData(accounts: accounts, totalActive: totalActive);
  }
}

/// 账户一览：顶部总资产大数字卡片 + 各账户余额卡片列表。
/// 列表显示全部账户（停用账户带「已停用」灰标），总资产只算活跃账户。
class AccountsOverview extends ConsumerWidget {
  const AccountsOverview({super.key, required this.journalId});

  /// 当前账本（null 表示未选择，显示提示）。
  final int? journalId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journalId = this.journalId;
    if (journalId == null) {
      return const Card(
        child: Padding(padding: EdgeInsets.all(16), child: Text('请先选择账本')),
      );
    }
    final db = ref.watch(databaseProvider);
    return FutureBuilder<AccountsOverviewData>(
      future: cachedReportAggregate(
        reportCacheKey('accounts', journalId),
        () => AccountsOverviewData.compute(db, journalId: journalId),
      ),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('加载失败：${snapshot.error}'),
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('账户一览', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                _totalAssetCard(context, data.totalActive),
                const SizedBox(height: 12),
                if (data.accounts.isEmpty)
                  _emptyState(context)
                else
                  for (final account in data.accounts)
                    _accountCard(context, account),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 总资产大数字卡片。
  Widget _totalAssetCard(BuildContext context, int totalActive) {
    return Card(
      color: Colors.indigo.shade600,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '总资产',
                  style: TextStyle(color: Colors.indigo.shade100, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  formatFen(totalActive),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              '${totalActive ~/ 100} 元',
              style: TextStyle(color: Colors.indigo.shade100, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  /// 无账户空态。
  Widget _emptyState(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24),
      alignment: Alignment.center,
      child: Column(
        children: [
          Text('暂无账户', style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 4),
          Text('去「账户」页新建第一个账户吧', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  /// 单个账户余额卡片：Emoji + 名称（+停用灰标）+ 余额。
  Widget _accountCard(BuildContext context, AccountOverviewItem account) {
    final color = _accountColor(context, account);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.04),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          StoredIcon(account.icon,
              size: 22, fallback: AppIcons.fallbackAccount),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        account.name,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    if (!account.active) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '已停用',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Text(
            formatFen(account.balance),
            style: TextStyle(fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }

  /// 账户色：停用灰、有自定义色用之、否则蓝色。
  Color _accountColor(BuildContext context, AccountOverviewItem account) {
    if (!account.active) return Colors.grey;
    final custom = account.color;
    if (custom != null && custom.isNotEmpty) {
      try {
        return Color(int.parse(custom.replaceFirst('#', '0xFF')));
      } on FormatException {
        // 非法色值回退默认色
      }
    }
    return Colors.blue;
  }
}
