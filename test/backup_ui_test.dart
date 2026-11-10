import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/features/settings/backup_page.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/services/backup_file_gateway.dart';
import 'package:mind_council/services/backup_import_service.dart';
import 'package:mind_council/services/backup_service.dart';
import 'package:mind_council/services/storage_service.dart';

import 'support/backup_fixtures.dart';

Widget _wrap(Widget child) => MaterialApp(home: child);

/// 点一下并等待**真实**异步完成。
///
/// 为什么不用 pumpAndSettle：加解密走真实 PBKDF2，`DartPbkdf2` 内部用
/// `Future.delayed` 分片让出事件循环；而 `testWidgets` 默认跑在 FakeAsync 里，
/// 真实定时器不会自行推进，直接 await 会永远等下去（实测 90 秒超时）。
/// `runAsync` 让这段代码回到真实时间轴上执行，之后 pump 一帧把新状态画出来。
Future<void> _tapAndWait(
  WidgetTester tester,
  Finder finder, {
  Duration wait = const Duration(milliseconds: 600),
}) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(wait);
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
}

/// 等待一段真实异步（用于「按钮之外」触发的加解密，例如直接在测试里调用服务）。
Future<T> _real<T>(WidgetTester tester, Future<T> Function() action) async {
  late T value;
  await tester.runAsync(() async {
    value = await action();
  });
  return value;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BackupService service;
  late InMemoryBackupFileGateway gateway;
  late StorageService storage;
  late AppState state;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    service = BackupService(crypto: fastCrypto());
    gateway = InMemoryBackupFileGateway();
    storage = StorageService();
    state = sampleState();
  });

  Widget page() => _wrap(
    BackupPage(
      service: service,
      importService: BackupImportService(storage: storage),
      fileGateway: gateway,
      state: state,
    ),
  );

  Future<void> pumpPage(WidgetTester tester) async {
    // 这个页面比较长，用一块「高屏」避免测试因为按钮在屏幕外而点不到
    // （点不到时 flutter_test 只会警告 warnIfMissed，行为静默且难查）。
    tester.view.physicalSize = const Size(900, 3600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(page());
    await tester.pump();
  }

  Future<void> fillPassword(WidgetTester tester) async {
    await tester.enterText(find.byKey(const Key('backup_password')), testPassword);
    await tester.enterText(
      find.byKey(const Key('backup_password_confirm')),
      testPassword,
    );
  }

  group('导出', () {
    testWidgets('页面展示当前数据的真实条数', (WidgetTester tester) async {
      await pumpPage(tester);

      expect(find.byKey(const Key('backup_overview')), findsOneWidget);
      expect(find.textContaining('2 场会议'), findsWidgets);
      expect(find.textContaining('4 条发言'), findsWidgets);
      expect(find.textContaining('3 份表决'), findsWidgets);
    });

    testWidgets('空口令直接拦下，不产生任何文件', (WidgetTester tester) async {
      await pumpPage(tester);

      await tester.tap(find.byKey(const Key('backup_export_button')));
      await tester.pump();

      expect(find.textContaining('请先设置备份口令'), findsOneWidget);
      expect(gateway.lastSavedBytes, isNull);
      expect(find.byKey(const Key('backup_export_result')), findsNothing);
    });

    testWidgets('口令过短被拒', (WidgetTester tester) async {
      await pumpPage(tester);

      await tester.enterText(find.byKey(const Key('backup_password')), '123');
      await tester.enterText(
        find.byKey(const Key('backup_password_confirm')),
        '123',
      );
      await tester.tap(find.byKey(const Key('backup_export_button')));
      await tester.pump();

      expect(find.text('备份口令至少 8 位。'), findsOneWidget);
      expect(gateway.lastSavedBytes, isNull);
    });

    testWidgets('两次口令不一致被拒', (WidgetTester tester) async {
      await pumpPage(tester);

      await tester.enterText(
        find.byKey(const Key('backup_password')),
        testPassword,
      );
      await tester.enterText(
        find.byKey(const Key('backup_password_confirm')),
        'something-else-2026',
      );
      await tester.tap(find.byKey(const Key('backup_export_button')));
      await tester.pump();

      expect(find.textContaining('两次输入的口令不一致'), findsOneWidget);
      expect(gateway.lastSavedBytes, isNull);
    });

    testWidgets('导出成功展示文件名、大小与完整性说明', (WidgetTester tester) async {
      await pumpPage(tester);
      await fillPassword(tester);
      await _tapAndWait(tester, find.byKey(const Key('backup_export_button')));

      expect(find.byKey(const Key('backup_export_result')), findsOneWidget);
      expect(find.textContaining('回读校验通过'), findsOneWidget);
      expect(find.textContaining('AES-256-GCM'), findsWidgets);
      expect(gateway.lastSavedBytes, isNotNull);

      // 独立再开一次：确认写出去的文件真的是可解密的合法备份。
      final BackupOpenResult reopened = await _real(
        tester,
        () => service.open(
          bytes: Uint8List.fromList(gateway.lastSavedBytes!),
          password: testPassword,
        ),
      );
      expect(reopened.isValid, isTrue);
      expect(reopened.counts.sessions, 2);
    });

    testWidgets('用户取消保存位置时如实显示「已取消」', (WidgetTester tester) async {
      gateway.cancelled = true;
      await pumpPage(tester);
      await fillPassword(tester);
      await _tapAndWait(tester, find.byKey(const Key('backup_export_button')));

      expect(find.byKey(const Key('backup_notice')), findsOneWidget);
      expect(find.textContaining('已取消保存'), findsOneWidget);
      expect(find.byKey(const Key('backup_export_result')), findsNothing);
    });
  });

  group('导入', () {
    Future<void> provideBackup(WidgetTester tester) async {
      final BackupExportResult exported = await _real(
        tester,
        () => service.export(state: sampleState(), password: testPassword),
      );
      gateway.providePickedFile(
        'MindCouncil-20260214-1530.mcbak',
        exported.bytes,
      );
      await pumpPage(tester);
    }

    Future<void> pickAndDecrypt(WidgetTester tester) async {
      await _tapAndWait(tester, find.byKey(const Key('backup_pick_button')));
      await tester.enterText(
        find.byKey(const Key('backup_import_password')),
        testPassword,
      );
      await _tapAndWait(tester, find.byKey(const Key('backup_preview_button')));
    }

    testWidgets('选中文件后先显示来源，不要求立刻输入口令', (WidgetTester tester) async {
      await provideBackup(tester);

      await _tapAndWait(tester, find.byKey(const Key('backup_pick_button')));

      expect(find.byKey(const Key('backup_file_info')), findsOneWidget);
      expect(
        find.textContaining('MindCouncil-20260214-1530.mcbak'),
        findsWidgets,
      );
      expect(find.byKey(const Key('backup_apply_button')), findsNothing);
    });

    testWidgets('选了不是备份的文件会明确报错', (WidgetTester tester) async {
      gateway.providePickedFile(
        'photo.jpg',
        Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
      );
      await pumpPage(tester);

      await _tapAndWait(tester, find.byKey(const Key('backup_pick_button')));

      expect(find.byKey(const Key('backup_error')), findsOneWidget);
      expect(find.textContaining('不是可用的备份'), findsOneWidget);
    });

    testWidgets('错误口令给出统一提示，不区分「口令错」与「被篡改」', (
      WidgetTester tester,
    ) async {
      await provideBackup(tester);
      await _tapAndWait(tester, find.byKey(const Key('backup_pick_button')));

      await tester.enterText(
        find.byKey(const Key('backup_import_password')),
        'wrong-password-here',
      );
      await _tapAndWait(tester, find.byKey(const Key('backup_preview_button')));

      expect(find.textContaining('口令错误，或备份文件已被修改'), findsOneWidget);
      expect(find.byKey(const Key('backup_preview')), findsNothing);
    });

    testWidgets('正确口令后展示条数、模型配置与「API Key 不在备份中」', (
      WidgetTester tester,
    ) async {
      await provideBackup(tester);
      await pickAndDecrypt(tester);

      expect(find.byKey(const Key('backup_preview')), findsOneWidget);
      expect(find.textContaining('可以导入'), findsOneWidget);
      expect(find.textContaining('不在备份中，导入后需重新填写'), findsOneWidget);
      expect(find.byKey(const Key('backup_apply_button')), findsOneWidget);
    });

    testWidgets('覆盖确认对话框里写明将被覆盖的条数；取消则不写盘', (
      WidgetTester tester,
    ) async {
      await storage.save(sampleState());
      await provideBackup(tester);
      await pickAndDecrypt(tester);

      await tester.tap(find.byKey(const Key('backup_apply_button')));
      await tester.pump();

      expect(find.byKey(const Key('backup_confirm_dialog')), findsOneWidget);
      expect(find.textContaining('无法撤销'), findsOneWidget);
      expect(find.textContaining('将被覆盖'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      expect(find.byKey(const Key('backup_import_report')), findsNothing);
      expect(await storage.load(), isNotNull);
    });

    testWidgets('确认后真正写入存储并显示导入报告', (WidgetTester tester) async {
      await storage.save(
        AppState(
          currentMode: state.currentMode,
          members: state.members,
          experts: state.experts,
          committees: state.committees,
          sessions: <CouncilSession>[state.sessions.last],
          proposals: <Proposal>[],
          decisions: <Decision>[],
          lastUpdated: state.lastUpdated,
          seeded: true,
        ),
      );
      await provideBackup(tester);
      await pickAndDecrypt(tester);

      await tester.tap(find.byKey(const Key('backup_apply_button')));
      await tester.pump();
      await _tapAndWait(tester, find.byKey(const Key('backup_confirm_button')));

      expect(find.byKey(const Key('backup_import_report')), findsOneWidget);
      expect(find.textContaining('导入完成'), findsWidgets);
      expect(find.textContaining('2 场会议'), findsWidgets);

      final AppState? stored = await storage.load();
      expect(stored!.sessions.length, 2);
      expect(stored.seeded, isTrue);
    });
  });
}
