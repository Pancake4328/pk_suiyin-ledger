import 'package:flutter/material.dart';

/// 碎银本视觉设计令牌（UI v2）：浅色系 · 低饱和 · 柔和圆角 · 轻量阴影 · 充足留白
class AppTokens {
  const AppTokens._();

  // —— 颜色（低饱和浅色系）——
  static const Color bg = Color(0xFFF4F6F8);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceSunk = Color(0xFFEFF2F6);
  static const Color textPrimary = Color(0xFF1B1F27);
  static const Color textSecondary = Color(0xFF5B6472);
  static const Color textTertiary = Color(0xFF98A0AE);
  static const Color hairline = Color(0xFFE9EDF2);

  // ── 金额三色（二十三期 F2，用户口径：收入红 / 支出绿 / 结余黄）──
  /// 收入金额色（红）
  static const Color incomeColor = Color(0xFFC0654F);
  /// 支出金额色（绿）
  static const Color expenseColor = Color(0xFF3E9C6D);
  /// 结余/净值色（黄）——沿用账单页汇总卡现有的结余黄内联色值
  /// `Color(0xFFD08C3F)`（F2-1 曾暂用 0xFFC08A2E，F2-2 归口为现值以保持视觉不变）。
  static const Color balanceColor = Color(0xFFD08C3F);

  /// 流水类型 → 金额颜色（全站唯一口径，禁止各页自定义）。
  ///
  /// 约定：
  /// - `income` / `transfer_in` → 收入色（红）
  /// - `expense` / `transfer_out` → 支出色（绿）
  /// - `adjust`：按 [amountSign]（+1 收入方向 / -1 支出方向 / 0 中性）；未提供时按收入色
  /// - 其它未知类型 → 中性文本色
  static Color colorForTxType(String type, {int? amountSign}) {
    switch (type) {
      case 'income':
      case 'transfer_in':
        return incomeColor;
      case 'expense':
      case 'transfer_out':
        return expenseColor;
      case 'adjust':
        if (amountSign != null && amountSign < 0) return expenseColor;
        return incomeColor;
      default:
        return textPrimary;
    }
  }

  /// 悬浮底栏玻璃底色（二十二期 F5）：比页面底色略深偏冷的浅蓝灰，
  /// 保证与背景可区分但不偏离主体色系
  static const Color navGlassTint = Color(0xFFD6DFEC);
  static const double navGlassAlpha = 0.55; // 原 0.22 → 更明显（用户拍板）
  static const double navGlassBlurSigma = 20; // 保持不变
  static const double navGlassBorderAlpha = 0.25; // 原 0.14 → 描边更清晰

  /// 悬浮底栏留白：页面内容底部需预留的高度（胶囊 64 + 上下间距 + 手势条）
  static const double navFloatingInset = 112; // 原 88 → 让最后一行同时避开胶囊与手势条

  // —— 圆角 ——
  static const double radiusCard = 20;
  static const double radiusControl = 14;

  // —— 间距 ——
  static const double gapPage = 8; // 二十二期 F4：页面内容距屏幕左右 = 原来的一半（用户要求）
  static const double gapSection = 14;
  static const double padCard = 18;

  /// 按天隔断（`DayGroupHeader`）固定紧凑高度（三十一期 F1 / D3 纠偏）。
  ///
  /// 三十二期 F1（I1/D3）：在**原版高度 28 的基础上再压缩** → 取 **22**
  /// （原版 28 → 新版 22，明显更矮）；字号降为 13 后文字行盒约 19，居中后
  /// 保留可见字形留白（渲染逐像素约上 7 / 下 6，详见 p32 渲染核验）。
  static const double dayHeaderHeight = 22;

  /// 表单页底部固定操作区高度（`AppScaffold.bottom` 容器：上下 padding 各 12 +
  /// `SoftButton` 高 46）。三十二期 F2：供提示条 `showAppToast(bottomInset:)`
  /// 避让，保证浮动提示上抬到保存按钮之上、不遮挡也不影响点击。
  static const double formBottomActionBarHeight = 12 + 46 + 12;

  /// 按天隔断（`DayGroupHeader`）内容相对卡片左右边界的水平内缩量（三十二期 F1）。
  ///
  /// 用户口径：旧版日期的左右起点**比下方卡片左右边界再向内一点**，和卡片圆角
  /// （[radiusCard] = 20）的过渡衔接自然；恢复历史取值（`d819dd6` 的
  /// `EdgeInsets.fromLTRB(16, ...)`）：内缩 16，与 20 圆角相称。
  static const double dayHeaderInset = 16;

  // —— 字号（二十四期 F3：设置域基准 = 分类管理页 SoftListTile / SoftGroupCard）——
  /// 分组标题（SoftGroupCard.title，w600）
  static const double fontGroupTitle = 13;
  /// 分组副标题
  static const double fontGroupSubtitle = 11.5;
  /// 条目标题（SoftListTile.title，w500）
  static const double fontTileTitle = 14.5;
  /// 紧凑条目标题（SoftListTile.dense，w500）
  static const double fontTileTitleDense = 13.5;
  /// 条目副标题 / 次级正文
  static const double fontTileSubtitle = 12;
  /// 条目尾部数值（SoftListTile.trailingText，w600）
  static const double fontTrailingValue = 14;

  /// 账户卡面余额主数字（二十九期 F3 / D4）：在既有 28 档之上再升一档 → 34。
  /// 卡片不再显示账户名后，余额作为唯一主信息需要更醒目。
  static const double fontBalanceHero = 34;

  /// 轻量阴影：一层大范围柔光 + 一层贴边细影
  static const List<BoxShadow> cardShadow = <BoxShadow>[
    BoxShadow(color: Color(0x0D1B1F27), blurRadius: 22, offset: Offset(0, 8)),
    BoxShadow(color: Color(0x07000000), blurRadius: 3, offset: Offset(0, 1)),
  ];
}

/// 全局浅色主题
class AppTheme {
  const AppTheme._();

  static ThemeData light(Color seed) {
    final scheme = ColorScheme.fromSeed(seedColor: seed);
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final textTheme = base.textTheme
        .apply(
          bodyColor: AppTokens.textPrimary,
          displayColor: AppTokens.textPrimary,
        )
        .copyWith(
          titleLarge: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
            letterSpacing: 0.1,
          ),
          titleMedium: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppTokens.textPrimary,
            letterSpacing: 0.1,
          ),
          titleSmall: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppTokens.textSecondary,
          ),
          bodyMedium: const TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: AppTokens.textSecondary,
          ),
          bodySmall: const TextStyle(
            fontSize: 12,
            height: 1.4,
            color: AppTokens.textTertiary,
          ),
          labelLarge: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        );

    return base.copyWith(
      scaffoldBackgroundColor: AppTokens.bg,
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppTokens.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        // 二十九期 F1（I5/D8）：压低顶栏垂直内边距，减少标题文字上下留白；
        // 左右内边距（titleSpacing）与字号体系保持不变。
        toolbarHeight: 44,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: AppTokens.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: AppTokens.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AppTokens.hairline,
        thickness: 1,
        space: 1,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.primary.withValues(alpha: 0.12)
                : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.primary
                : AppTokens.textSecondary,
          ),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppTokens.hairline),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radiusControl),
            ),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        textColor: AppTokens.textPrimary,
        iconColor: AppTokens.textSecondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        ),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppTokens.surfaceSunk,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusControl),
          borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.5)),
        ),
      ),
      dialogTheme: DialogThemeData(
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusCard),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppTokens.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
    );
  }
}

/// 柔和卡片：白面 + 大圆角 + 轻阴影（无边框）
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppTokens.padCard),
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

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
      child: child,
    );
  }
}

/// 区块标题：主标题（可带副标题与右侧动作）
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: t.titleMedium),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(subtitle!, style: t.bodySmall),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 现代胶囊分段控件（低饱和槽底 + 选中态白面轻影 + 平滑过渡）
class PillTabs extends StatelessWidget {
  const PillTabs({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
  });

  final List<String> items;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTokens.surfaceSunk,
        borderRadius: BorderRadius.circular(AppTokens.radiusControl),
      ),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selectedIndex
                        ? AppTokens.surface
                        : Colors.transparent,
                    borderRadius:
                        BorderRadius.circular(AppTokens.radiusControl - 3),
                    boxShadow: i == selectedIndex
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
                    // 以主题 labelLarge 为基底（保留主题字体族/回退），仅覆盖字号/字重/颜色；
                    // 否则裸 TextStyle 会丢掉 fontFamily，离屏渲染/自定义字体时显示异常。
                    style: (Theme.of(context).textTheme.labelLarge ??
                            const TextStyle())
                        .copyWith(
                      fontSize: 13.5,
                      fontWeight:
                          i == selectedIndex ? FontWeight.w600 : FontWeight.w500,
                      color: i == selectedIndex
                          ? scheme.primary
                          : AppTokens.textSecondary,
                    ),
                    child: Text(items[i]),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 金额主展示：小标签 + 大金额（等宽数字，层次分明）
class AmountHero extends StatelessWidget {
  const AmountHero({
    super.key,
    required this.label,
    required this.amount,
  });

  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.bodySmall),
        const SizedBox(height: 6),
        Text(
          amount,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: AppTokens.textPrimary,
            letterSpacing: -0.2,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
