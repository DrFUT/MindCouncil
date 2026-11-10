import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/app/app.dart';
import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/features/council/session_detail_page.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/theme/app_theme.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

Future<CouncilController> boot() async {
  final controller = CouncilController();
  await controller.init();
  return controller;
}

Future<void> pumpApp(WidgetTester tester, CouncilController controller) async {
  await tester.pumpWidget(MindCouncilApp(controller: controller));
  // 首页含轻量呼吸动画，不使用 pumpAndSettle，避免无限动画导致超时。
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
}

Future<void> tapTab(WidgetTester tester, String label) async {
  final target = find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
  expect(target, findsOneWidget, reason: '底部导航缺少「$label」');
  await tester.tap(target);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 80));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('五个底部导航页面均可打开', (WidgetTester tester) async {
    final controller = await boot();
    await pumpApp(tester, controller);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('主脑议会'), findsWidgets);

    for (final label in <String>['首页', '议会', '提案', '议员', '档案']) {
      await tapTab(tester, label);
    }
    // 停在档案页，确认页面内容已渲染。
    expect(find.text('档案'), findsWidgets);
    expect(find.textContaining('只保存在本机'), findsOneWidget);
  });

  testWidgets('三种交互模式可以切换并立即反映到状态', (WidgetTester tester) async {
    final controller = await boot();
    await pumpApp(tester, controller);
    expect(controller.state.currentMode, InteractionMode.councilor);
    for (final mode in InteractionMode.values) {
      await tester.tap(find.text(mode.shortLabel).first);
      await tester.pump();
      expect(controller.state.currentMode, mode);
    }
  });

  testWidgets('首页展示像素角色、议会状态、模式与发起入口', (WidgetTester tester) async {
    final controller = await boot();
    await pumpApp(tester, controller);
    expect(find.byType(MindlingAvatar), findsWidgets);
    expect(find.text('发起新议题'), findsOneWidget);
    expect(find.text('当前交互模式'), findsOneWidget);
    expect(find.text('模拟议事'), findsWidgets);
    // v0.2.0 首页新增「议事引擎」入口卡片后内容变长，待办区位于首屏下方。
    // 逐段滚动（而非一次大位移），确保目标区块进入 ListView 的构建范围。
    for (var i = 0; i < 8 && find.text('需要你处理').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pump();
    }
    expect(find.text('需要你处理'), findsOneWidget);
    // 长页面可滚动：继续向下拖动后无异常，并可看到底部导航。
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pump();
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('创建议题页可打开、输入并提交，生成新会议', (WidgetTester tester) async {
    final controller = await boot();
    await pumpApp(tester, controller);
    await tester.tap(find.text('发起新议题'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('创建议题'), findsWidgets);
    expect(find.text('提交议题并召开会议'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '我应该购买哪台电脑？');
    await tester.pump();
    // 提交按钮位于长表单下方，先滚动到可见区域再点击。
    await tester.ensureVisible(find.text('提交议题并召开会议'));
    await tester.pump();
    await tester.tap(find.text('提交议题并召开会议'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    expect(controller.state.sessions.length, 4);
    expect(controller.state.sessions.first.question, '我应该购买哪台电脑？');
    expect(controller.state.sessions.first.speeches, isNotEmpty);
  });

  testWidgets('会议详情页可打开并显式标注模拟议事', (WidgetTester tester) async {
    final controller = await boot();
    final session = controller.pendingSessions.first;
    await tester.pumpWidget(
      CouncilScope(
        controller: controller,
        child: MaterialApp(
          theme: buildMindCouncilTheme(),
          home: SessionDetailPage(sessionId: session.id),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('会议详情'), findsOneWidget);
    expect(find.text(session.title), findsWidgets);
    expect(find.textContaining('模拟议事'), findsWidgets);
    // 议事记录、分歧与裁定入口都在同一可滚动长页面中，长文本可滚动。
    expect(find.byType(ListView), findsWidgets);
  });

  testWidgets('小屏设备下五个页面均可正常布局', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
    });
    final controller = await boot();
    await pumpApp(tester, controller);
    for (final label in <String>['首页', '议会', '提案', '议员', '档案']) {
      await tapTab(tester, label);
    }
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('档案页可以进入「关于主脑议会」', (WidgetTester tester) async {
    final controller = await boot();
    await pumpApp(tester, controller);
    await tapTab(tester, '档案');

    final entry = find.byKey(const Key('archive_about_entry'));
    await tester.scrollUntilVisible(entry, 240);
    // 档案页比一屏长，条目可能只「找到」但仍在底部导航栏后面；
    // ensureVisible 才会把它真正推进可点击区域。
    await tester.ensureVisible(entry);
    await tester.pump();
    await tester.tap(entry);
    // 这里不用 pumpAndSettle：档案页上有常驻动画，settle 永远等不到静止。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('关于主脑议会'), findsWidgets);
    expect(find.byKey(const Key('about_update_entry')), findsOneWidget);
  });

  testWidgets('档案页可以进入「数据备份」', (WidgetTester tester) async {
    final controller = await boot();
    await pumpApp(tester, controller);
    await tapTab(tester, '档案');

    final entry = find.byKey(const Key('archive_backup_entry'));
    await tester.scrollUntilVisible(entry, 240);
    await tester.ensureVisible(entry);
    await tester.pump();
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('数据备份'), findsWidgets);
    // 备份页必须展示「当前本机数据」与导出入口，而不是一个空壳页面。
    expect(find.byKey(const Key('backup_overview')), findsOneWidget);
    expect(find.byKey(const Key('backup_export_button')), findsOneWidget);
    expect(find.byKey(const Key('backup_pick_button')), findsOneWidget);
  });
}
