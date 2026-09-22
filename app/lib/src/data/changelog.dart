/// 内置更新日志（二十四期 I6，决策 D8：离线常量表，不联网拉取）。
///
/// 只收录**对外可见的用户价值点**（新功能 / 修复的问题），不写内部实现细节。
/// 版本按**倒序**排列（最新在前）。
library;

/// 单条版本更新记录。
class ReleaseNote {
  const ReleaseNote({
    required this.version,
    required this.channel,
    required this.date,
    this.added = const <String>[],
    this.fixed = const <String>[],
  });

  /// 版本号，如 '1.3.0'（不含渠道后缀与 build）。
  final String version;

  /// 发布渠道：alpha（内测版）/ beta（公测版）/ prod（正式版）。
  final String channel;

  /// 发布日期（yyyy-MM-dd）。
  final String date;

  /// 新功能要点。
  final List<String> added;

  /// 修复的问题要点。
  final List<String> fixed;
}

/// 全量更新日志（版本倒序）。
const List<ReleaseNote> kChangelog = <ReleaseNote>[
  ReleaseNote(
    version: '1.4.0',
    channel: 'alpha',
    date: '2026-09-23',
    added: <String>[
      '关于软件：版本号可点开查看「版本信息」，按版本列出各期的新增与修复',
    ],
    fixed: <String>[
      '洞察页分类饼图归并到一级分类，与「一级分类统计」口径完全一致（只显示一级分类）',
      '分类最多支持三级：第三级上不能再建子分类，已有更深数据仍可查看与编辑',
      '记账选分类改为一次性平铺，不再进入次级页面：子分类用「饮食-奶茶」形式显示，父子相邻不乱序，长按可创建子分类',
      '图标管理列表支持收起 / 展开：分类栏默认折叠，有子级的行提供「更改图标」按钮',
      '设置内各页字体统一，以分类管理页为准',
    ],
  ),
  ReleaseNote(
    version: '1.3.0',
    channel: 'alpha',
    date: '2026-09-22',
    added: <String>[
      '分类名称显示完整路径（如 饮食-奶茶-蜜雪冰城），分类选择页改为卡片式',
      '金额统一三色：收入红 / 支出绿 / 结余黄',
      '标签支持 12 色取色板与自定义颜色',
    ],
    fixed: <String>[
      '洞察「一级分类统计」：子 / 孙分类金额统一归入顶级分类',
      '修复「新建子分类」类型恒为支出的问题',
      '「余额体检」补上图标与箭头，设置项风格统一',
    ],
  ),
  ReleaseNote(
    version: '1.2.0',
    channel: 'alpha',
    date: '2026-09-21',
    added: <String>[
      '新增「图标管理」：分类与账户图标可逐个修改，支持一键恢复默认',
      '账单、分类流水、账户详情统一流水行样式，分类名与余额显示更完整',
      '账户详情页显示每笔流水发生后的余额',
    ],
    fixed: <String>[
      '选择子分类时可直接选中其父级',
      '统一页面边距，卡片离屏幕边缘更近、更清爽',
      '调整悬浮底栏毛玻璃配色，层次更清晰',
    ],
  ),
  ReleaseNote(
    version: '1.1.2',
    channel: 'alpha',
    date: '2026-09-21',
    added: <String>[
      '悬浮底栏毛玻璃更明显、更通透',
      '采用浅蓝灰底色 + 轻描边，与页面背景可区分又柔和',
    ],
    fixed: <String>[
      '修复底栏毛玻璃几乎不可见：去掉阴影与白色渐变、内容铺到胶囊下方',
    ],
  ),
  ReleaseNote(
    version: '1.1.1',
    channel: 'alpha',
    date: '2026-09-21',
    added: <String>[
      '底栏内容延伸到毛玻璃胶囊下方，悬浮效果更真实',
      '分类与标签支持长按拖拽排序',
      '记账分类步骤直接展示一级分类',
    ],
    fixed: <String>[
      '去掉底栏毛玻璃下方的白色矩形',
      '统一全站页面左右边距，由测试锁定',
    ],
  ),
  ReleaseNote(
    version: '1.1.0',
    channel: 'alpha',
    date: '2026-09-20',
    added: <String>[
      '逐笔余额写入本地数据库，账单与账户余额即时准确、不再闪现',
      '新增「余额体检」：一键校验并修复账户余额',
    ],
    fixed: <String>[
      '修复开屏时余额短暂跳动 / 显示错误的问题',
      '修复编辑某笔流水后其后余额未随之更新的问题',
    ],
  ),
  ReleaseNote(
    version: '1.0.1',
    channel: 'alpha',
    date: '2026-09-20',
    added: <String>[
      '账单每笔流水显示「该笔发生后的账户余额」',
      '分类选择支持逐级进入，顶部面包屑可快速回跳',
      '分类管理支持任意层级，默认折叠、可展开',
    ],
    fixed: <String>[
      '记账页选择账户 / 分类 / 日期 / 标签后不再自动弹出键盘',
      '去掉底部导航的不透明底色，改为半透明胶囊',
    ],
  ),
  ReleaseNote(
    version: '1.0.0',
    channel: 'prod',
    date: '2026-09-16',
    added: <String>[
      '首个正式版：支出 / 收入 / 转账 / 调账记账',
      '账单流水、资产账户与余额走势',
      '预算、储蓄目标与周期记账',
      '分类、标签管理与洞察报表（分类占比 / 收支趋势 / 年度对比）',
      '数据备份与恢复、离线本地存储、图片附件',
      '正式版 / 公测版 / 内测版三渠道',
    ],
  ),
];
