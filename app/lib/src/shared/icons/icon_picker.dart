import 'package:flutter/material.dart';

import '../app_theme.dart';
import 'app_icons.dart';

/// 图标选择器：底部圆角弹层（分组胶囊 + 网格），返回选中的图标 key。
///
/// 用法：
/// ```dart
/// final key = await showIconPickerSheet(context: context, current: c.icon);
/// ```
Future<String?> showIconPickerSheet({
  required BuildContext context,
  String? current,
  String title = '选择图标',
  AppIcon? fallback,
}) {
  final resolved = AppIcons.resolve(current, fallback: fallback);
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppTokens.surface,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _IconPickerBody(
      title: title,
      initialGroup: resolved.group,
      currentKey: current,
    ),
  );
}

class _IconPickerBody extends StatefulWidget {
  const _IconPickerBody({
    required this.title,
    required this.initialGroup,
    this.currentKey,
  });

  final String title;
  final String initialGroup;
  final String? currentKey;

  @override
  State<_IconPickerBody> createState() => _IconPickerBodyState();
}

class _IconPickerBodyState extends State<_IconPickerBody> {
  late String _group = widget.initialGroup;

  @override
  Widget build(BuildContext context) {
    final groups = AppIcons.groups;
    final icons = AppIcons.all.where((e) => e.group == _group).toList();
    final scheme = Theme.of(context).colorScheme;
    final height = MediaQuery.of(context).size.height * 0.72;

    return SizedBox(
      height: height,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textPrimary,
                  ),
                ),
                const Spacer(),
                if (widget.currentKey != null)
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).pop(''),
                    icon: const Icon(Icons.restart_alt, size: 18),
                    label: const Text('恢复默认'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: AppTokens.surfaceSunk,
                borderRadius: BorderRadius.circular(AppTokens.radiusControl),
              ),
              child: Row(
                children: [
                  for (final g in groups)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _group = g),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: g == _group
                                ? AppTokens.surface
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(
                                AppTokens.radiusControl - 3),
                            boxShadow: g == _group
                                ? const [
                                    BoxShadow(
                                      color: Color(0x14000000),
                                      blurRadius: 6,
                                      offset: Offset(0, 2),
                                    ),
                                  ]
                                : null,
                          ),
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 180),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: g == _group
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: g == _group
                                  ? scheme.primary
                                  : AppTokens.textSecondary,
                            ),
                            child: Text(g),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.86,
              ),
              itemCount: icons.length,
              itemBuilder: (_, i) {
                final icon = icons[i];
                final selected = icon.key == widget.currentKey;
                return GestureDetector(
                  onTap: () => Navigator.of(context).pop(icon.key),
                  child: Container(
                    decoration: BoxDecoration(
                      color: selected
                          ? scheme.primary.withValues(alpha: 0.12)
                          : AppTokens.surfaceSunk,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected
                            ? scheme.primary.withValues(alpha: 0.5)
                            : Colors.transparent,
                        width: 1.4,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIconView(icon: icon, size: 26),
                        const SizedBox(height: 5),
                        Text(
                          icon.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: selected
                                ? scheme.primary
                                : AppTokens.textSecondary,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 表单用图标选择行：左侧当前图标预览 + 文案，点击弹出选择器。
///
/// [value] 为数据库存储值（图标 key 或历史 emoji），[onChanged] 回传新的 key。
class IconPickerField extends StatelessWidget {
  const IconPickerField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = '图标',
    this.fallback,
    this.title = '选择图标',
  });

  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;
  final AppIcon? fallback;
  final String title;

  @override
  Widget build(BuildContext context) {
    final icon = AppIcons.resolve(value, fallback: fallback);
    return InkWell(
      onTap: () async {
        final picked = await showIconPickerSheet(
          context: context,
          current: value,
          title: title,
          fallback: fallback,
        );
        if (picked != null) {
          onChanged(picked.isEmpty ? null : picked);
        }
      },
      borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppTokens.surfaceSunk,
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTokens.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: AppIconView(icon: icon, size: 22),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: AppTokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  icon.label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTokens.textTertiary,
                  ),
                ),
              ],
            ),
            const Spacer(),
            const Icon(
              Icons.chevron_right,
              size: 18,
              color: AppTokens.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
