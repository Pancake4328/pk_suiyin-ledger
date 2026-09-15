import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// 图标来源类型
enum AppIconKind {
  /// Flutter 内置 Material 图标字体（通用分类）
  material,

  /// 品牌图标（内置 SVG）
  brand,

  /// 自绘金融/银行卡图标（内置 SVG）
  custom,
}

/// 一个内置图标的定义
class AppIcon {
  const AppIcon({
    required this.key,
    required this.label,
    required this.group,
    required this.kind,
    this.icon,
    this.asset,
    this.color,
  });

  /// 存储用 key（写入数据库），形如 material:restaurant / brand:wechat / custom:card_bank
  final String key;

  /// 中文名（选择器展示）
  final String label;

  /// 分组（选择器分页）
  final String group;

  final AppIconKind kind;

  /// kind == material 时的图标
  final IconData? icon;

  /// kind != material 时的 SVG 资源路径
  final String? asset;

  /// 品牌/自绘图标的主色（不传则使用当前主题色）
  final Color? color;

  bool get isSvg => kind != AppIconKind.material;
}

/// 内置图标包：通用分类（Material）+ 金融银行卡（自绘）+ 品牌（内置 SVG）。
///
/// - 所有图标以 key 形式存入数据库，不再使用 emoji
/// - 存量 emoji 通过 [AppIcons.resolve] 自动映射到最接近的内置图标
class AppIcons {
  const AppIcons._();

  static const String groupGeneral = '通用';
  static const String groupLife = '生活';
  static const String groupFinance = '金融';
  static const String groupBrand = '品牌';

  /// 全量图标目录
  static const List<AppIcon> all = <AppIcon>[
    // —————— 通用 ——————
    AppIcon(key: 'material:restaurant', label: '餐饮', group: groupGeneral, kind: AppIconKind.material, icon: Icons.restaurant),
    AppIcon(key: 'material:local_cafe', label: '咖啡', group: groupGeneral, kind: AppIconKind.material, icon: Icons.local_cafe),
    AppIcon(key: 'material:lunch_dining', label: '快餐', group: groupGeneral, kind: AppIconKind.material, icon: Icons.lunch_dining),
    AppIcon(key: 'material:icecream', label: '零食', group: groupGeneral, kind: AppIconKind.material, icon: Icons.icecream),
    AppIcon(key: 'material:local_bar', label: '酒水', group: groupGeneral, kind: AppIconKind.material, icon: Icons.local_bar),
    AppIcon(key: 'material:shopping_bag', label: '购物', group: groupGeneral, kind: AppIconKind.material, icon: Icons.shopping_bag),
    AppIcon(key: 'material:checkroom', label: '服饰', group: groupGeneral, kind: AppIconKind.material, icon: Icons.checkroom),
    AppIcon(key: 'material:shopping_cart', label: '日用', group: groupGeneral, kind: AppIconKind.material, icon: Icons.shopping_cart),
    AppIcon(key: 'material:devices', label: '数码', group: groupGeneral, kind: AppIconKind.material, icon: Icons.devices),
    AppIcon(key: 'material:brush', label: '文具', group: groupGeneral, kind: AppIconKind.material, icon: Icons.brush),
    AppIcon(key: 'material:medical_services', label: '医疗', group: groupGeneral, kind: AppIconKind.material, icon: Icons.medical_services),
    AppIcon(key: 'material:medication', label: '药品', group: groupGeneral, kind: AppIconKind.material, icon: Icons.medication),
    AppIcon(key: 'material:school', label: '教育', group: groupGeneral, kind: AppIconKind.material, icon: Icons.school),
    AppIcon(key: 'material:menu_book', label: '书籍', group: groupGeneral, kind: AppIconKind.material, icon: Icons.menu_book),
    AppIcon(key: 'material:home', label: '居住', group: groupGeneral, kind: AppIconKind.material, icon: Icons.home),
    AppIcon(key: 'material:bolt', label: '水电', group: groupGeneral, kind: AppIconKind.material, icon: Icons.bolt),
    AppIcon(key: 'material:water_drop', label: '燃气', group: groupGeneral, kind: AppIconKind.material, icon: Icons.water_drop),
    AppIcon(key: 'material:wifi', label: '网络', group: groupGeneral, kind: AppIconKind.material, icon: Icons.wifi),
    AppIcon(key: 'material:phone_iphone', label: '话费', group: groupGeneral, kind: AppIconKind.material, icon: Icons.phone_iphone),
    AppIcon(key: 'material:directions_bus', label: '公交', group: groupGeneral, kind: AppIconKind.material, icon: Icons.directions_bus),
    AppIcon(key: 'material:local_taxi', label: '打车', group: groupGeneral, kind: AppIconKind.material, icon: Icons.local_taxi),
    AppIcon(key: 'material:train', label: '火车', group: groupGeneral, kind: AppIconKind.material, icon: Icons.train),
    AppIcon(key: 'material:flight', label: '机票', group: groupGeneral, kind: AppIconKind.material, icon: Icons.flight),
    AppIcon(key: 'material:directions_bike', label: '单车', group: groupGeneral, kind: AppIconKind.material, icon: Icons.directions_bike),
    AppIcon(key: 'material:local_gas_station', label: '加油', group: groupGeneral, kind: AppIconKind.material, icon: Icons.local_gas_station),
    AppIcon(key: 'material:local_parking', label: '停车', group: groupGeneral, kind: AppIconKind.material, icon: Icons.local_parking),
    AppIcon(key: 'material:build', label: '维修', group: groupGeneral, kind: AppIconKind.material, icon: Icons.build),
    AppIcon(key: 'material:receipt_long', label: '账单', group: groupGeneral, kind: AppIconKind.material, icon: Icons.receipt_long),
    AppIcon(key: 'material:subscriptions', label: '订阅', group: groupGeneral, kind: AppIconKind.material, icon: Icons.subscriptions),
    AppIcon(key: 'material:category', label: '其他', group: groupGeneral, kind: AppIconKind.material, icon: Icons.category),

    // —————— 生活 ——————
    AppIcon(key: 'material:pets', label: '宠物', group: groupLife, kind: AppIconKind.material, icon: Icons.pets),
    AppIcon(key: 'material:child_care', label: '育儿', group: groupLife, kind: AppIconKind.material, icon: Icons.child_care),
    AppIcon(key: 'material:spa', label: '美容', group: groupLife, kind: AppIconKind.material, icon: Icons.spa),
    AppIcon(key: 'material:fitness_center', label: '运动', group: groupLife, kind: AppIconKind.material, icon: Icons.fitness_center),
    AppIcon(key: 'material:sports_esports', label: '游戏', group: groupLife, kind: AppIconKind.material, icon: Icons.sports_esports),
    AppIcon(key: 'material:movie', label: '影音', group: groupLife, kind: AppIconKind.material, icon: Icons.movie),
    AppIcon(key: 'material:music_note', label: '音乐', group: groupLife, kind: AppIconKind.material, icon: Icons.music_note),
    AppIcon(key: 'material:local_florist', label: '鲜花', group: groupLife, kind: AppIconKind.material, icon: Icons.local_florist),
    AppIcon(key: 'material:beach_access', label: '旅行', group: groupLife, kind: AppIconKind.material, icon: Icons.beach_access),
    AppIcon(key: 'material:photo_camera', label: '摄影', group: groupLife, kind: AppIconKind.material, icon: Icons.photo_camera),
    AppIcon(key: 'material:cake', label: '生日', group: groupLife, kind: AppIconKind.material, icon: Icons.cake),
    AppIcon(key: 'material:celebration', label: '庆典', group: groupLife, kind: AppIconKind.material, icon: Icons.celebration),
    AppIcon(key: 'material:local_laundry_service', label: '洗衣', group: groupLife, kind: AppIconKind.material, icon: Icons.local_laundry_service),
    AppIcon(key: 'material:volunteer_activism', label: '捐赠', group: groupLife, kind: AppIconKind.material, icon: Icons.volunteer_activism),
    AppIcon(key: 'material:handshake', label: '人情', group: groupLife, kind: AppIconKind.material, icon: Icons.handshake),
    AppIcon(key: 'material:gavel', label: '税费', group: groupLife, kind: AppIconKind.material, icon: Icons.gavel),
    AppIcon(key: 'material:redeem', label: '红包', group: groupLife, kind: AppIconKind.material, icon: Icons.redeem),
    AppIcon(key: 'material:card_giftcard', label: '礼物', group: groupLife, kind: AppIconKind.material, icon: Icons.card_giftcard),

    // —————— 金融（自绘）——————
    AppIcon(key: 'custom:card_bank', label: '银行卡', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/card_bank.svg', color: Color(0xFF3E7BFA)),
    AppIcon(key: 'custom:card_savings', label: '储蓄卡', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/card_savings.svg', color: Color(0xFF14B8A6)),
    AppIcon(key: 'custom:card_credit', label: '信用卡', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/card_credit.svg', color: Color(0xFF7C5CFF)),
    AppIcon(key: 'custom:card_debit', label: '借记卡', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/card_debit.svg', color: Color(0xFF2FA8C4)),
    AppIcon(key: 'custom:quick_pass', label: '闪付', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/quick_pass.svg', color: Color(0xFFF59E0B)),
    AppIcon(key: 'custom:bank', label: '银行', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/bank.svg', color: Color(0xFF4B6BFB)),
    AppIcon(key: 'custom:wallet', label: '钱包', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/wallet.svg', color: Color(0xFF8B5CF6)),
    AppIcon(key: 'custom:cash', label: '现金', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/cash.svg', color: Color(0xFF22A06B)),
    AppIcon(key: 'custom:credit_pay', label: '信用支付', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/credit_pay.svg', color: Color(0xFFE4572E)),
    AppIcon(key: 'custom:qr_pay', label: '扫码支付', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/qr_pay.svg', color: Color(0xFF0F766E)),
    AppIcon(key: 'custom:mobile_pay', label: '手机支付', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/mobile_pay.svg', color: Color(0xFF4F46E5)),
    AppIcon(key: 'custom:invest', label: '理财', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/invest.svg', color: Color(0xFF0EA5A5)),
    AppIcon(key: 'custom:fund', label: '基金', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/fund.svg', color: Color(0xFF6366F1)),
    AppIcon(key: 'custom:stock', label: '股票', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/stock.svg', color: Color(0xFFEF4444)),
    AppIcon(key: 'custom:gold', label: '黄金', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/gold.svg', color: Color(0xFFD4A017)),
    AppIcon(key: 'custom:insurance', label: '保险', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/insurance.svg', color: Color(0xFF2563EB)),
    AppIcon(key: 'custom:fund_provident', label: '公积金', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/fund_provident.svg', color: Color(0xFF0D9488)),
    AppIcon(key: 'custom:social_security', label: '社保卡', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/social_security.svg', color: Color(0xFFDC2626)),

    // —————— 品牌（内置 SVG，simple-icons，CC0）——————
    AppIcon(key: 'brand:wechat', label: '微信', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/wechat.svg', color: Color(0xFF07C160)),
    AppIcon(key: 'brand:alipay', label: '支付宝', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/alipay.svg', color: Color(0xFF1677FF)),
    AppIcon(key: 'brand:taobao', label: '淘宝', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/taobao.svg', color: Color(0xFFFF5000)),
    AppIcon(key: 'brand:xiaohongshu', label: '小红书', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/xiaohongshu.svg', color: Color(0xFFFF2442)),
    AppIcon(key: 'brand:bilibili', label: '哔哩哔哩', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/bilibili.svg', color: Color(0xFF00A1D6)),
    AppIcon(key: 'brand:meituan', label: '美团', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/meituan.svg', color: Color(0xFFFFC300)),
    AppIcon(key: 'brand:tiktok', label: '抖音', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/tiktok.svg', color: Color(0xFF010101)),
    AppIcon(key: 'brand:xiaomi', label: '小米', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/xiaomi.svg', color: Color(0xFFFF6900)),
    AppIcon(key: 'brand:huawei', label: '华为', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/huawei.svg', color: Color(0xFFCF0A2C)),
    AppIcon(key: 'brand:applepay', label: 'Apple Pay', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/applepay.svg', color: Color(0xFF111111)),
    AppIcon(key: 'brand:googlepay', label: 'Google Pay', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/googlepay.svg', color: Color(0xFF4285F4)),
    AppIcon(key: 'brand:paypal', label: 'PayPal', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/paypal.svg', color: Color(0xFF003087)),
    AppIcon(key: 'brand:visa', label: 'Visa', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/visa.svg', color: Color(0xFF1A1F71)),
    AppIcon(key: 'brand:mastercard', label: '万事达', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/mastercard.svg', color: Color(0xFFEB001B)),
    AppIcon(key: 'brand:jcb', label: 'JCB', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/jcb.svg', color: Color(0xFF0B4EA2)),
    AppIcon(key: 'brand:discover', label: 'Discover', group: groupBrand, kind: AppIconKind.brand, asset: 'assets/icons/brands/discover.svg', color: Color(0xFFFF6000)),
  ];

  /// 分组名称（按目录顺序去重）
  static List<String> get groups {
    final seen = <String>[];
    for (final i in all) {
      if (!seen.contains(i.group)) seen.add(i.group);
    }
    return seen;
  }

  static AppIcon? byKey(String? key) {
    if (key == null) return null;
    for (final i in all) {
      if (i.key == key) return i;
    }
    return null;
  }

  /// 默认图标（其他 / 银行卡）
  static const AppIcon fallbackCategory =
      AppIcon(key: 'material:category', label: '其他', group: groupGeneral, kind: AppIconKind.material, icon: Icons.category);
  static const AppIcon fallbackAccount =
      AppIcon(key: 'custom:card_bank', label: '银行卡', group: groupFinance, kind: AppIconKind.custom, asset: 'assets/icons/custom/card_bank.svg', color: Color(0xFF3E7BFA));

  /// 把数据库里存的值解析成内置图标：
  /// - 已是 key（含 : 前缀）→ 直接匹配
  /// - 旧版 emoji → 交给 [emojiToIconKey] 映射
  /// - 其他 → 返回 fallback
  static AppIcon resolve(String? stored, {AppIcon? fallback}) {
    final fb = fallback ?? fallbackCategory;
    if (stored == null || stored.isEmpty) return fb;
    final direct = byKey(stored);
    if (direct != null) return direct;
    final mapped = emojiToIconKey[stored];
    if (mapped != null) return byKey(mapped) ?? fb;
    return fb;
  }

  /// 存量 emoji → 内置图标 key（兼容旧数据，无需迁移数据库）
  static const Map<String, String> emojiToIconKey = <String, String>{
    '🍜': 'material:restaurant', '🍚': 'material:restaurant', '🍽️': 'material:restaurant',
    '🍔': 'material:lunch_dining', '🍟': 'material:lunch_dining',
    '☕': 'material:local_cafe', '🍺': 'material:local_bar', '🍷': 'material:local_bar',
    '🍎': 'material:icecream', '🧁': 'material:icecream', '🍰': 'material:icecream',
    '🛒': 'material:shopping_cart', '🛍️': 'material:shopping_bag', '👕': 'material:checkroom',
    '👗': 'material:checkroom', '👟': 'material:checkroom', '💻': 'material:devices',
    '📱': 'material:phone_iphone', '✏️': 'material:brush', '📚': 'material:menu_book',
    '🎓': 'material:school', '🏥': 'material:medical_services', '💊': 'material:medication',
    '🏠': 'material:home', '🏡': 'material:home', '💡': 'material:bolt', '⚡': 'material:bolt',
    '🔥': 'material:water_drop', '💧': 'material:water_drop', '📶': 'material:wifi',
    '🚌': 'material:directions_bus', '🚇': 'material:train', '🚄': 'material:train',
    '✈️': 'material:flight', '🚗': 'material:local_taxi', '🚕': 'material:local_taxi',
    '🚲': 'material:directions_bike', '⛽': 'material:local_gas_station', '🅿️': 'material:local_parking',
    '🔧': 'material:build', '🛠️': 'material:build', '🧾': 'material:receipt_long',
    '🐱': 'material:pets', '🐶': 'material:pets', '🐾': 'material:pets',
    '👶': 'material:child_care', '💅': 'material:spa', '💄': 'material:spa',
    '🏋️': 'material:fitness_center', '🎮': 'material:sports_esports', '🎬': 'material:movie',
    '🎵': 'material:music_note', '🎧': 'material:music_note', '💐': 'material:local_florist',
    '🌹': 'material:local_florist', '🏖️': 'material:beach_access', '📷': 'material:photo_camera',
    '🎂': 'material:cake', '🎉': 'material:celebration', '🎊': 'material:celebration',
    '🧺': 'material:local_laundry_service', '🤝': 'material:handshake', '🎁': 'material:card_giftcard',
    '🧧': 'material:redeem', '❤️': 'material:volunteer_activism', '💝': 'material:volunteer_activism',
    '⚖️': 'material:gavel', '💰': 'custom:cash', '💴': 'custom:cash', '💵': 'custom:cash',
    '💳': 'custom:card_bank', '💎': 'custom:gold', '🪙': 'custom:gold', '🥇': 'custom:gold',
    '👛': 'custom:wallet', '👝': 'custom:wallet', '🏦': 'custom:bank',
    '📈': 'custom:stock', '📉': 'custom:fund', '📊': 'custom:fund', '💹': 'custom:invest',
    '🛡️': 'custom:insurance', '🔐': 'custom:insurance',
    '💚': 'brand:wechat', '🐜': 'brand:alipay', '🅰️': 'brand:alipay',
    '🏢': 'custom:bank', '🗂️': 'material:category', '📦': 'material:category',
  };
}

/// 名称关键词 → 默认图标 key（按顺序判断，先命中先返回）。
///
/// 越具体的规则越靠前：如「公积金 / 社保」先于「黄金 / 金」，
/// 避免账户名「公积金」被宽泛的「金」抢先命中。
const List<(List<String>, String)> _defaultIconRules = <(List<String>, String)>[
  (['微信', 'wechat', 'vx'], 'brand:wechat'),
  (['支付宝', 'alipay'], 'brand:alipay'),
  (['淘宝'], 'brand:taobao'),
  (['美团'], 'brand:meituan'),
  (['抖音', '头条'], 'brand:tiktok'),
  (['花呗', '白条', '京东白条'], 'custom:credit_pay'),
  (['信用卡', 'credit'], 'custom:card_credit'),
  (['现金', '钱包里的钱'], 'custom:cash'),
  (['花销钱包', '钱包'], 'custom:wallet'),
  (['理财'], 'custom:invest'),
  (['基金'], 'custom:fund'),
  (['股票'], 'custom:stock'),
  (['公积金'], 'custom:fund_provident'),
  (['社保'], 'custom:social_security'),
  (['黄金', '金'], 'custom:gold'),
  ([
    '招商', '工商', '建设', '农业', '中国银行', '交通', '邮储', '民生', '中信', '浦发',
    '光大', '华夏', '广发', '平安', '银行', '储蓄', '借记', '银行卡',
  ], 'custom:card_bank'),
];

/// 按账户名称猜测默认图标 key（用户仍可手动更改）。
///
/// 命中关键词即返回对应图标；无命中返回银行卡图标。
String defaultIconForName(String name) {
  final text = name.toLowerCase();
  for (final (keywords, key) in _defaultIconRules) {
    for (final keyword in keywords) {
      if (text.contains(keyword.toLowerCase())) return key;
    }
  }
  return 'custom:card_bank';
}

/// 内置图标渲染组件：Material 图标或内置 SVG（按主色着色）。
class AppIconView extends StatelessWidget {
  const AppIconView({
    super.key,
    required this.icon,
    this.size = 20,
    this.color,
  });

  final AppIcon icon;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (!icon.isSvg) {
      return Icon(
        icon.icon,
        size: size,
        color: color ?? Theme.of(context).colorScheme.primary,
      );
    }
    final base = icon.color ?? color ?? Theme.of(context).colorScheme.primary;
    final tint = color ?? base;
    return SvgPicture.asset(
      icon.asset!,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
    );
  }
}

/// 便捷：按存储值直接渲染图标
class StoredIcon extends StatelessWidget {
  const StoredIcon(
    this.stored, {
    super.key,
    this.size = 20,
    this.color,
    this.fallback,
  });

  final String? stored;
  final double size;
  final Color? color;
  final AppIcon? fallback;

  @override
  Widget build(BuildContext context) {
    return AppIconView(
      icon: AppIcons.resolve(stored, fallback: fallback),
      size: size,
      color: color,
    );
  }
}
