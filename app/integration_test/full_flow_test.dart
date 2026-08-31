import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:bookkeeping_app/app.dart' as app;

/// 全链路集成测试（M4.4）：
/// 注册 → 默认账本 → 建账户 → 快捷记账 → 报表 → 搜索/管理/设置导航 → 登出。
/// 注：本 VM 无浏览器/模拟器，本文件为「可编译全链路」交付；
/// 真跑需 `flutter test integration_test -d chrome`（有浏览器环境）或 Android 真机。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('全链路：注册→记账→报表→管理→登出', (tester) async {
    await tester.pumpWidget(const app.App());
    await tester.pumpAndSettle();

    // 1) 注册（登录页默认登录模式：先切注册 → 输入用户名/密码 → 点注册 → 进入主页）
    await tester.tap(find.text('没有账号？去注册'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'it-user');
    await tester.enterText(find.byType(TextField).at(1), 'pw123456');
    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();
    // 主页出现：默认账本名 + 空态引导
    expect(find.textContaining('默认账本'), findsOneWidget);
    expect(find.textContaining('还没有账户'), findsOneWidget);

    // 2) 建账户（主页账户区「新建账户」入口 → 对话框输入名称 → 保存）
    await tester.tap(find.byIcon(Icons.add_circle_outline));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '现金');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('现金'), findsOneWidget);

    // 3) 快捷记账（FAB「记一笔」→ 金额/类型/账户/分类 → 确认）
    await tester.tap(find.text('记一笔'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '12.50');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    // 近期流水出现 + 总资产刷新（按真实金额断言：-¥12.50）
    expect(find.textContaining('12.50'), findsOneWidget);

    // 4) 报表（AppBar 报表入口 → 月度总览卡片）
    await tester.tap(find.byTooltip('报表'));
    await tester.pumpAndSettle();
    expect(find.text('月度收支总览'), findsOneWidget); // 按真实标题
    // 返回主页
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 5) 搜索/分类标签/账本/设置 导航可达（每处进入后校验标题再返回）
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('搜索流水'), findsOneWidget); // 按真实标题
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('分类/标签'));
    await tester.pumpAndSettle();
    expect(find.text('分类与标签'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.book));
    await tester.pumpAndSettle();
    expect(find.text('账本管理'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.text('自动备份'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 6) 登出（AppBar 登出 → 回到登录/注册页）
    await tester.tap(find.byTooltip('登出'));
    await tester.pumpAndSettle();
    expect(find.text('没有账号？去注册'), findsOneWidget);
  });
}