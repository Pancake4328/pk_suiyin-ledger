import 'package:drift/drift.dart';

/// Web 平台：测试构造不可用（web 测试用 drift 的 web 方案；本构造仅 VM 用）。
QueryExecutor testingConnection() {
  throw UnsupportedError('AppDatabase.forTesting() 仅用于 VM 测试环境');
}