import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../../shared/ui/account_balance_text.dart';
import '../../shared/ui/account_card_row.dart';
import 'accounts_controller.dart';

/// 记一笔「账户选择」底部弹层（二十九期 F8）。
///
/// - 每条显示该账户**自己的图标**（图标管理里的账户图标）；
/// - D13 版式：**左右外侧边距保持 16 不收窄**，**条目内部左右内边距收紧**（10），
///   条目内部上下留白较大（16）；三十期 F8 仅把**相邻条目之间的纵向间隔**收到 6；
/// - 有 [AccountBrief.cardFaceStrip] 的账户以横条图作背景并叠必要遮罩，无则默认底色。
Future<int?> showAccountPickerSheet(
  BuildContext context, {
  required String title,
  required List<AccountBrief> accounts,
  int? current,
}) {
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: AppTokens.surface,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final maxHeight = MediaQuery.of(ctx).size.height * 0.7;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  // 以主题样式为基底（保留字体族），避免裸 TextStyle 丢字体。
                  style: (Theme.of(ctx).textTheme.titleMedium ??
                          const TextStyle())
                      .copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                // 左右外侧边距保持 16（D13：不收窄）。
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                itemCount: accounts.length,
                itemBuilder: (_, i) {
                  final a = accounts[i];
                  return Padding(
                    // 三十期 F8 / I7（D12=A）：相邻账户**纵向间隔** 12 → 6，
                    // 收紧条目之间的距离；横向内边距与条目内边距不动。
                    padding: const EdgeInsets.only(bottom: 6),
                    child: AccountPickerRow(
                      account: a,
                      selected: a.id == current,
                      onTap: () => Navigator.of(ctx).pop(a.id),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// 账户选择单行：图标 + 名称（+ 选中勾），可选卡面横条背景。
class AccountPickerRow extends StatelessWidget {
  const AccountPickerRow({
    super.key,
    required this.account,
    required this.selected,
    required this.onTap,
  });

  final AccountBrief account;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 三十一期 F3：与资产页账户条目共用 [AccountCardRow]，
    // 长宽比 / 图标尺寸 / 内边距 / 卡面横条与遮罩天然一致。
    // 三十三期 F4：仅在右侧追加余额（与名称同行垂直居中）；选中勾随之移到余额右侧，
    // 卡片形态/卡面铺满/间距不变。
    return AccountCardRow(
      icon: account.icon,
      name: account.name,
      strip: account.cardFaceStrip,
      opacity: account.cardFaceOpacity,
      selected: selected,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AccountBalanceText(account.balance),
          if (selected) ...[
            const SizedBox(width: 6),
            Icon(
              Icons.check,
              size: 20,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ],
      ),
      onTap: onTap,
    );
  }
}
