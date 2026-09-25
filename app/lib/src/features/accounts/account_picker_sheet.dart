import 'package:flutter/material.dart';

import '../../shared/app_theme.dart';
import '../../shared/icons/app_icons.dart';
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
    final strip = account.cardFaceStrip;
    final hasStrip = strip != null;
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: hasStrip ? Colors.transparent : AppTokens.surfaceSunk,
      borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            if (hasStrip)
              Positioned.fill(
                child: Image.memory(
                  strip,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
            if (hasStrip)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    // 可读性遮罩：浅色蒙层，保证深色文字/图标可读。
                    color: AppTokens.surface.withValues(alpha: 0.72),
                  ),
                ),
              ),
            Padding(
              // D13：内部左右内边距收紧（10），上下留白加大（16）。
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: StoredIcon(
                      account.icon,
                      size: 20,
                      fallback: AppIcons.fallbackAccount,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // 以主题样式为基底（保留字体族），避免裸 TextStyle 丢字体。
                      style: (Theme.of(context).textTheme.titleMedium ??
                              const TextStyle())
                          .copyWith(
                        fontSize: 15,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? primary : AppTokens.textPrimary,
                      ),
                    ),
                  ),
                  if (selected) Icon(Icons.check, size: 20, color: primary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
