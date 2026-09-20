import 'package:flutter/material.dart';

import 'soft_list_tile.dart';

/// 流水行（账单页 / 分类流水页 / 账户详情页共用）。
///
/// 统一三件事：
/// 1. 标题兜底规则：备注优先；无备注时用 [fallbackTitle]（分类名），再兜底「未分类」
/// 2. 副标题：[timeText] +（可选）[subtitleSuffix]
/// 3. 右侧金额：默认用 [amountText]（走 SoftListTile.trailingText）；
///    账单页那种「金额 + 账户名 余额」两行尾部用 [trailing] 覆盖
class TxListTile extends StatelessWidget {
  const TxListTile({
    super.key,
    required this.timeText,
    required this.fallbackTitle,
    this.note = '',
    this.subtitleSuffix,
    this.leading,
    this.trailing,
    this.amountText,
    this.trailingTextColor,
    this.onTap,
  });

  /// HH:mm
  final String timeText;

  /// 无备注时显示的标题（通常是该笔的分类名）
  final String fallbackTitle;

  /// 该笔备注
  final String note;

  /// 副标题追加内容（「账户名 余额」等）
  final String? subtitleSuffix;

  /// 前导图标/色块
  final Widget? leading;

  /// 完全自定义尾部（优先于 [amountText]）
  final Widget? trailing;

  /// 右侧金额文本（已含正负号，调用方决定口径）
  final String? amountText;
  final Color? trailingTextColor;
  final VoidCallback? onTap;

  /// 标题兜底：备注 → [fallbackTitle] → '未分类'
  String get resolvedTitle {
    if (note.trim().isNotEmpty) return note;
    if (fallbackTitle.trim().isNotEmpty) return fallbackTitle;
    return '未分类';
  }

  /// 副标题：HH:mm [· 追加内容]
  String get resolvedSubtitle {
    final suffix = subtitleSuffix?.trim() ?? '';
    return suffix.isEmpty ? timeText : '$timeText  $suffix';
  }

  @override
  Widget build(BuildContext context) {
    return SoftListTile(
      leading: leading,
      title: resolvedTitle,
      subtitle: resolvedSubtitle,
      trailing: trailing,
      trailingText: amountText,
      trailingTextColor: trailingTextColor,
      onTap: onTap,
    );
  }
}
