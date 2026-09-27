import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 选择行：左标签 + 当前值 + 箭头；点击弹出底部圆角弹层（配合 showSoftPickerSheet）。
class PickerRow extends StatelessWidget {
  const PickerRow({
    super.key,
    required this.label,
    required this.value,
    this.onTap,
    this.icon,
    this.placeholder = '未选择',
    this.enabled = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    this.boxed = false,
    this.trailing,
  });

  final String label;

  /// 当前值文本；为空时展示 placeholder（三级灰）
  final String? value;
  final VoidCallback? onTap;
  final IconData? icon;
  final String placeholder;
  final bool enabled;
  final EdgeInsetsGeometry padding;

  /// 输入框形态：圆角矩形底 + 细边框，与金额输入框观感一致。
  final bool boxed;

  /// 值右侧、箭头左侧的附加内容（如账户余额）。默认 null = 不显示。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasValue = value != null && value!.isNotEmpty;
    final row = Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 19, color: AppTokens.textTertiary),
          const SizedBox(width: 10),
        ],
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            color: AppTokens.textSecondary,
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            hasValue ? value! : placeholder,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 14,
              fontWeight: hasValue ? FontWeight.w600 : FontWeight.w400,
              color: hasValue ? AppTokens.textPrimary : AppTokens.textTertiary,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing!,
        ],
        const SizedBox(width: 4),
        Icon(
          Icons.chevron_right,
          size: 18,
          color: enabled
              ? scheme.primary.withValues(alpha: 0.7)
              : AppTokens.textTertiary,
        ),
      ],
    );
    if (!boxed) {
      return InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: padding,
          child: row,
        ),
      );
    }
    return Material(
      color: AppTokens.surfaceSunk,
      borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.radiusControl),
            border: Border.all(color: AppTokens.hairline),
          ),
          child: row,
        ),
      ),
    );
  }
}

/// 弹层选项定义
class SoftPickerOption<T> {
  const SoftPickerOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.color,
  });

  final T value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final Color? color;
}

/// 统一的底部圆角选项弹层；返回选中值（未选择返回 null）。
Future<T?> showSoftPickerSheet<T>({
  required BuildContext context,
  required String title,
  required List<SoftPickerOption<T>> options,
  T? current,
}) {
  return showModalBottomSheet<T>(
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
                  style: const TextStyle(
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
                padding: const EdgeInsets.only(bottom: 16),
                itemCount: options.length,
                itemBuilder: (_, i) {
                  final o = options[i];
                  final selected = current != null && o.value == current;
                  return ListTile(
                    onTap: () => Navigator.of(ctx).pop(o.value),
                    leading: o.icon != null
                        ? Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: (o.color ?? Colors.transparent)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              o.icon,
                              size: 19,
                              color: o.color ?? AppTokens.textSecondary,
                            ),
                          )
                        : (o.color != null
                            ? Container(
                                margin: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 12),
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: o.color,
                                  shape: BoxShape.circle,
                                ),
                              )
                            : null),
                    title: Text(
                      o.label,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected
                            ? Theme.of(ctx).colorScheme.primary
                            : AppTokens.textPrimary,
                      ),
                    ),
                    subtitle: o.subtitle != null
                        ? Text(
                            o.subtitle!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTokens.textTertiary,
                            ),
                          )
                        : null,
                    trailing: selected
                        ? Icon(
                            Icons.check,
                            size: 20,
                            color: Theme.of(ctx).colorScheme.primary,
                          )
                        : null,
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
