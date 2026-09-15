import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 单个指标项定义
class MetricItem {
  const MetricItem({
    required this.label,
    required this.value,
    this.sub,
    this.valueColor,
    this.dotColor,
  });

  /// 指标名（如「结余」）
  final String label;

  /// 指标值（已格式化，如 "¥1,234.56"）
  final String value;

  /// 次要说明（如「日均 ¥74」）
  final String? sub;

  /// 数值颜色（默认主文字色）
  final Color? valueColor;

  /// 左侧色点（可选，用于收入/支出等语义着色）
  final Color? dotColor;
}

/// 指标网格（默认 2 列）：关键数字一眼可比。
class MetricGrid extends StatelessWidget {
  const MetricGrid({
    super.key,
    required this.items,
    this.columns = 2,
    this.centered = false,
    this.showDots = true,
    this.compact = false,
    this.dense = false,
  });

  final List<MetricItem> items;
  final int columns;

  /// 为 true 时各指标单元内容水平居中（色点+标签、数值、说明）。
  final bool centered;

  /// 为 true 时绘制各指标单元的色点（[MetricItem.dotColor] 非空时）。
  final bool showDots;

  /// 为 true 时使用更小一档的数值字号与更紧凑的纵向留白。
  final bool compact;

  /// 为 true 时在 [compact] 基础上再收紧一档纵向留白
  /// （单元内边距、标签与数值间距、行间距）。默认 false，不影响既有调用。
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += columns) {
      final rowItems = items.skip(i).take(columns).toList();
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < columns; j++) ...[
                Expanded(
                  child: j < rowItems.length
                      ? MetricTile(
                          item: rowItems[j],
                          centered: centered,
                          showDots: showDots,
                          compact: compact,
                          dense: dense,
                        )
                      : const SizedBox.shrink(),
                ),
                if (j != columns - 1)
                  const VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: AppTokens.hairline,
                  ),
              ],
            ],
          ),
        ),
      );
      if (i + columns < items.length) {
        rows.add(
          Divider(
            height: dense ? 16 : 22,
            thickness: 1,
            color: AppTokens.hairline,
          ),
        );
      }
    }
    return Column(children: rows);
  }
}

/// 单个指标卡片单元（标签小而灰 + 数值大而粗 + 可选说明）
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.item,
    this.compact = false,
    this.dense = false,
    this.centered = false,
    this.showDots = true,
  });

  final MetricItem item;
  final bool compact;

  /// 为 true 时在 [compact] 基础上再收紧一档纵向留白。
  final bool dense;

  /// 为 true 时内容水平居中。
  final bool centered;

  /// 为 false 时不绘制色点（即使 [MetricItem.dotColor] 非空）。
  final bool showDots;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: dense ? 6 : (compact ? 8 : 10)),
      child: Column(
        crossAxisAlignment:
            centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment:
                centered ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              if (showDots && item.dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: item.dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                item.label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTokens.textTertiary,
                ),
              ),
            ],
          ),
          SizedBox(height: dense ? 4 : 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: centered ? Alignment.center : Alignment.centerLeft,
            child: Text(
              item.value,
              maxLines: 1,
              textAlign: centered ? TextAlign.center : null,
              style: TextStyle(
                fontSize: compact ? 17 : 20,
                fontWeight: FontWeight.w700,
                color: item.valueColor ?? AppTokens.textPrimary,
                letterSpacing: -0.2,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (item.sub != null) ...[
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: centered ? Alignment.center : Alignment.centerLeft,
              child: Text(
                item.sub!,
                maxLines: 1,
                textAlign: centered ? TextAlign.center : null,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTokens.textTertiary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
