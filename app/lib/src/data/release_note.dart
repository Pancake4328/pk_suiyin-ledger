/// 单条版本更新记录（三渠道日志共用结构，二十五期 F6）。
///
/// 三份渠道源文件 `changelog_<channel>.dart` 与生效文件 `changelog.dart`
/// 均从这里取 [ReleaseNote]，保证结构一致。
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
