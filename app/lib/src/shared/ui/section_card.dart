import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 分区卡片：白面大圆角 + 轻阴影；可选标题行（标题 + 副标 + 右侧操作）。
///
/// 页面内容应尽量由 SectionCard 承载，形成「分区」节奏。
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.action,
    this.padding = const EdgeInsets.all(AppTokens.padCard),
    this.margin = const EdgeInsets.only(bottom: AppTokens.gapSection),
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? action;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        boxShadow: AppTokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title!,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppTokens.textPrimary,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTokens.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?action,
              ],
            ),
            const SizedBox(height: 14),
          ],
          child,
        ],
      ),
    );
  }
}

/// 分组卡片：把多个行组装成「分组 + 内缩分割线」的形态（设置页 / 管理页用）。
///
/// 行高与分割线缩进自动处理：分割线左侧缩进 16，符合分组列表的视觉惯例。
class SoftGroupCard extends StatelessWidget {
  const SoftGroupCard({
    super.key,
    this.children = const <Widget>[],
    this.child,
    this.title,
    this.subtitle,
    this.margin = const EdgeInsets.only(bottom: AppTokens.gapSection),
    this.padding = const EdgeInsets.symmetric(vertical: 4),
  });

  /// 组内各行：容器会自动在相邻行之间插入内缩分割线。
  final List<Widget> children;

  /// 自定义内容（与 [children] 二选一）：用于需要把可重排列表等
  /// 整体塞进圆角容器的场景（三十一期 F4），此时不自动插入分割线。
  final Widget? child;

  final String? title;
  final String? subtitle;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i != children.length - 1) {
        rows.add(
          const Padding(
            padding: EdgeInsets.only(left: 16),
            child: Divider(height: 1, thickness: 1, color: AppTokens.hairline),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title!,
                  style: const TextStyle(
                    fontSize: AppTokens.fontGroupTitle,
                    fontWeight: FontWeight.w600,
                    color: AppTokens.textSecondary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: const TextStyle(
                      fontSize: AppTokens.fontGroupSubtitle,
                      color: AppTokens.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        Container(
          margin: margin,
          padding: padding,
          // 三十期 F9：账户条目可用「卡面横条」作行背景，需裁到卡片圆角内。
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppTokens.surface,
            borderRadius: BorderRadius.circular(AppTokens.radiusCard),
            boxShadow: AppTokens.cardShadow,
          ),
          child: child ?? Column(children: rows),
        ),
      ],
    );
  }
}
