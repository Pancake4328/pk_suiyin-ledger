import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// VM/桌面测试用：内存数据库（每实例隔离）。
QueryExecutor testingConnection() => NativeDatabase.memory();