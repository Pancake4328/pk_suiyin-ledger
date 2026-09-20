import 'package:flutter/material.dart';

import '../app_theme.dart';

/// 统一页面骨架：浅灰底 + 大标题 + 统一内容留白。
///
/// 用于一级页面与主要子页，替代各自手写的 Scaffold + ListView。
class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.bottom,
    this.padding = const EdgeInsets.fromLTRB(
      AppTokens.gapPage,
      4,
      AppTokens.gapPage,
      24,
    ),
    this.scrollable = true,
    this.floatingNav = false,
  });

  /// 页面大标题（24/700）
  final String title;

  /// 内容分区（建议每项为一个 SectionCard）
  final List<Widget> children;

  /// 右上角动作（图标圆底按钮等）
  final List<Widget>? actions;

  /// 底部固定区（如主操作按钮），传入时内容自动留出底部安全间距
  final Widget? bottom;

  final EdgeInsetsGeometry padding;
  final bool scrollable;

  /// 该页底部是否有悬浮胶囊（tab 主页传 true）：为内容预留 navFloatingInset 留白。
  final bool floatingNav;

  @override
  Widget build(BuildContext context) {
    final header = Padding(
      padding: EdgeInsets.fromLTRB(
        padding.horizontal / 2 + AppTokens.gapPage / 2,
        10,
        AppTokens.gapPage,
        12,
      ),
      child: Row(
        children: [
          if (Navigator.of(context).canPop())
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: BackButton(),
            ),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: AppTokens.textPrimary,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ...?actions?.map(
            (a) => Padding(
              padding: const EdgeInsets.only(left: 8),
              child: a,
            ),
          ),
        ],
      ),
    );

    final content = <Widget>[
      header,
      ...children,
    ];

    return Scaffold(
      backgroundColor: AppTokens.bg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: scrollable
                  ? ListView(
                      padding: floatingNav
                          ? (padding as EdgeInsets).copyWith(
                              bottom: (padding as EdgeInsets).bottom +
                                  AppTokens.navFloatingInset,
                            )
                          : padding,
                      children: content,
                    )
                  : Padding(
                      padding: padding,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: content,
                      ),
                    ),
            ),
            if (bottom != null)
              Container(
                padding: const EdgeInsets.fromLTRB(
                  AppTokens.gapPage,
                  12,
                  AppTokens.gapPage,
                  12,
                ),
                decoration: const BoxDecoration(
                  color: AppTokens.surface,
                  border: Border(top: BorderSide(color: AppTokens.hairline)),
                ),
                child: bottom,
              ),
          ],
        ),
      ),
    );
  }
}

/// 图标圆底按钮（AppBar 动作位的现代替代）
class IconBubbleButton extends StatelessWidget {
  const IconBubbleButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final btn = Material(
      color: AppTokens.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            icon,
            size: 21,
            color: AppTokens.textSecondary,
          ),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}
