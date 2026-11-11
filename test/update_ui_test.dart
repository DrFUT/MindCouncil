import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/app/app.dart';
import 'package:mind_council/features/settings/about_page.dart';
import 'package:mind_council/features/settings/update_page.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/update_manifest.dart';
import 'package:mind_council/services/apk_bridge.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/update_cache.dart';
import 'package:mind_council/services/update_preferences.dart';
import 'package:mind_council/services/update_service.dart';
import 'package:mind_council/theme/app_theme.dart';

import 'support/update_fixtures.dart';

/// UI 测试专用的下载器替身。
///
/// 为什么不在这里跑真实下载：`testWidgets` 运行在 FakeAsync 时钟里，真实文件
/// I/O 的回调不会被推进，页面会一直停在「下载中」。真实的下载 + 五层校验由
/// `update_service_test.dart` 用真实临时目录覆盖，这里只验证 UI 的状态机与
/// 安装权限/安装结果的处理。
class StubDownloadService extends UpdateService {
  StubDownloadService({
    super.client,
    super.bridge,
    super.cache,
    this.error,
    this.autoComplete = false,
  }) : super(downloadDirectory: Directory.systemTemp);

  final Object? error;
  final bool autoComplete;
  final Completer<void> _gate = Completer<void>();

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<VerifiedApk> downloadAndVerify({
    required UpdateManifest manifest,
    required int currentVersionCode,
    required InstalledAppInfo installed,
    void Function(DownloadProgress progress)? onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    onProgress?.call(
      DownloadProgress(
        received: manifest.apkSize ~/ 2,
        total: manifest.apkSize,
      ),
    );
    if (autoComplete) release();
    await _gate.future;
    if (cancelToken != null && cancelToken.isCancelled) {
      throw UpdateException(UpdateFailureCode.cancelled);
    }
    if (error != null) throw error!;
    onProgress?.call(
      DownloadProgress(received: manifest.apkSize, total: manifest.apkSize),
    );
    return VerifiedApk(
      path: '/fake/MindCouncil-v${manifest.versionName}.apk',
      manifest: manifest,
      sha256: manifest.sha256,
      signingCertificateSha256: manifest.signingCertificateSha256,
    );
  }
}

/// 启动检查用的替身：只回放一个固定的检查结果，不发网络请求。
class StubCheckService extends UpdateService {
  StubCheckService({super.bridge, super.cache, required this.result});

  final UpdateCheckResult result;
  int checks = 0;

  @override
  Future<UpdateCheckResult> checkForUpdate({
    required int currentVersionCode,
    required int deviceSdkInt,
    bool prerelease = false,
    DateTime? now,
  }) async {
    checks += 1;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('mc_update_ui');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<FakeApkBridge> pumpPage(
    WidgetTester tester, {
    FakeApkBridge? bridge,
    InstalledAppInfo? installed,
    int manifestVersionCode = 4,
    http.Client? client,
    UpdateService? service,
  }) async {
    final FakeApkBridge b = bridge ?? FakeApkBridge();
    final UpdateService s =
        service ??
        UpdateService(
          client:
              client ??
              buildClient(
                manifest: manifestJson(versionCode: manifestVersionCode),
              ),
          bridge: b,
          downloadDirectory: tempDir,
          cache: InMemoryUpdateCacheStore(),
        );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildMindCouncilTheme(),
        home: UpdatePage(
          service: s,
          preferences: UpdatePreferences(),
          installedInfo: installed ?? b.installed,
          autoCheckOnOpen: true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    return b;
  }

  testWidgets('显示当前版本，并只把「检查更新」作为主动作', (WidgetTester tester) async {
    await pumpPage(tester);
    final Text versionText = tester.widget<Text>(
      find.byKey(const Key('update_current_version')),
    );
    expect(versionText.data, 'v${AppConstants.version}');
    expect(find.byKey(const Key('update_check_button')), findsOneWidget);
    expect(find.byKey(const Key('update_download_button')), findsNothing);
    expect(find.textContaining('公开发行仓库'), findsOneWidget);
  });

  testWidgets('检查到新版本后展示版本号、体积、更新日志与下载按钮', (
    WidgetTester tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('update_available_title')), findsOneWidget);
    expect(find.textContaining('发现新版本 v0.3.0'), findsOneWidget);
    expect(find.textContaining('新增应用内更新器'), findsOneWidget);
    expect(find.textContaining('MB'), findsWidgets);
    expect(find.byKey(const Key('update_download_button')), findsOneWidget);
    expect(find.textContaining('不会静默安装'), findsWidgets);
  });

  testWidgets('已是最新版本时明确提示没有更新', (WidgetTester tester) async {
    await pumpPage(
      tester,
      installed: fakeInstalled(versionCode: 4),
      manifestVersionCode: 4,
    );
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('update_up_to_date')), findsOneWidget);
    expect(find.text('已是最新稳定版'), findsOneWidget);
  });

  testWidgets('网络失败时给出可行动的提示与重试按钮', (WidgetTester tester) async {
    await pumpPage(tester, client: buildClient(manifestStatus: 503));
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('update_error')), findsOneWidget);
    expect(find.byKey(const Key('update_retry_button')), findsOneWidget);
    expect(find.textContaining('异常状态'), findsOneWidget);
    expect(find.text('连接更新服务失败'), findsOneWidget);
  });

  testWidgets('GitHub API 与备用通道都失败时展示逐通道诊断，且不误报已最新', (
    WidgetTester tester,
  ) async {
    await pumpPage(
      tester,
      client: buildClient(apiStatus: 503, rawStatus: 502),
    );
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();
    expect(find.text('连接更新服务失败'), findsOneWidget);
    expect(find.byKey(const Key('update_up_to_date')), findsNothing);
    expect(find.textContaining('诊断'), findsOneWidget);
    expect(find.textContaining('503'), findsOneWidget);
    expect(find.textContaining('502'), findsOneWidget);
  });

  testWidgets('没有安装权限时先引导去系统设置，不会直接开始下载', (
    WidgetTester tester,
  ) async {
    final FakeApkBridge b = await pumpPage(
      tester,
      bridge: FakeApkBridge(permissionGranted: false),
    );
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pumpAndSettle();

    expect(find.text('需要安装权限'), findsOneWidget);
    expect(find.textContaining('不会绕过系统的安装确认界面'), findsOneWidget);
    await tester.tap(find.text('去设置'));
    await tester.pumpAndSettle();
    expect(b.settingsOpened, isTrue);
    expect(b.installCalls, 0);
  });

  testWidgets('下载进度可见，校验通过后调用系统安装程序而不是静默安装', (
    WidgetTester tester,
  ) async {
    final FakeApkBridge b = FakeApkBridge();
    final StubDownloadService stub = StubDownloadService(
      client: buildClient(),
      bridge: b,
    );
    await pumpPage(tester, bridge: b, service: stub);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();

    stub.release();
    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pumpAndSettle();

    expect(b.installCalls, 1);
    expect(b.lastInstallPath, endsWith('MindCouncil-v0.3.0.apk'));
    expect(find.text('等待系统安装'), findsOneWidget);
    expect(find.textContaining('校验通过'), findsOneWidget);
  });

  testWidgets('下载中可以取消，取消后回到可重试状态', (WidgetTester tester) async {
    final FakeApkBridge b = FakeApkBridge();
    final StubDownloadService stub = StubDownloadService(
      client: buildClient(),
      bridge: b,
    );
    await pumpPage(tester, bridge: b, service: stub);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pump();
    expect(find.byKey(const Key('update_cancel_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('update_cancel_button')));
    await tester.pump();
    stub.release();
    await tester.pumpAndSettle();

    expect(find.textContaining('已取消下载'), findsOneWidget);
    expect(b.installCalls, 0);
    expect(find.byKey(const Key('update_download_button')), findsOneWidget);
  });

  testWidgets('下载校验失败时展示具体原因并允许重试', (WidgetTester tester) async {
    final FakeApkBridge b = FakeApkBridge();
    final StubDownloadService stub = StubDownloadService(
      client: buildClient(),
      bridge: b,
      error: UpdateException(UpdateFailureCode.checksumMismatch, detail: '实际 0000'),
    );
    await pumpPage(tester, bridge: b, service: stub);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();

    stub.release();
    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('update_error')), findsOneWidget);
    expect(find.text('安装包 SHA-256 校验失败'), findsOneWidget);
    expect(find.textContaining('SHA-256 不匹配'), findsOneWidget);
    expect(b.installCalls, 0, reason: '校验失败绝不能调用安装程序');
  });

  testWidgets('签名不匹配时标题明确区分于 SHA-256 失败', (
    WidgetTester tester,
  ) async {
    final FakeApkBridge b = FakeApkBridge();
    final StubDownloadService stub = StubDownloadService(
      client: buildClient(),
      bridge: b,
      cache: InMemoryUpdateCacheStore(),
      error: UpdateException(UpdateFailureCode.signatureMismatch),
    );
    await pumpPage(tester, bridge: b, service: stub);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();

    stub.release();
    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pumpAndSettle();

    expect(find.text('安装包签名校验失败'), findsOneWidget);
    expect(find.text('安装包 SHA-256 校验失败'), findsNothing);
    expect(b.installCalls, 0);
  });

  testWidgets('系统报告安装成功后提示重新打开应用', (WidgetTester tester) async {
    final FakeApkBridge b = FakeApkBridge();
    final StubDownloadService stub = StubDownloadService(
      client: buildClient(),
      bridge: b,
    );
    await pumpPage(tester, bridge: b, service: stub);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();
    stub.release();
    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pumpAndSettle();

    b.emitInstall(const InstallEvent(InstallStatus.installed));
    await tester.pumpAndSettle();
    expect(find.text('安装已完成'), findsOneWidget);
  });

  testWidgets('用户取消安装时保留当前版本与数据，不报成功', (
    WidgetTester tester,
  ) async {
    final FakeApkBridge b = FakeApkBridge();
    final StubDownloadService stub = StubDownloadService(
      client: buildClient(),
      bridge: b,
    );
    await pumpPage(tester, bridge: b, service: stub);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();
    stub.release();
    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pumpAndSettle();

    b.emitInstall(const InstallEvent(InstallStatus.aborted));
    await tester.pumpAndSettle();
    expect(find.textContaining('已取消安装'), findsOneWidget);
    expect(find.text('安装已完成'), findsNothing);
    expect(find.byKey(const Key('update_download_button')), findsOneWidget);
  });

  testWidgets('签名冲突时明确拒绝并给出原因', (WidgetTester tester) async {
    final FakeApkBridge b = FakeApkBridge();
    final StubDownloadService stub = StubDownloadService(
      client: buildClient(),
      bridge: b,
    );
    await pumpPage(tester, bridge: b, service: stub);
    await tester.tap(find.byKey(const Key('update_check_button')));
    await tester.pumpAndSettle();
    stub.release();
    await tester.tap(find.byKey(const Key('update_download_button')));
    await tester.pumpAndSettle();

    b.emitInstall(
      const InstallEvent(InstallStatus.conflict, message: '安装包与已安装版本签名冲突'),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('update_error')), findsOneWidget);
    expect(find.textContaining('签名冲突'), findsOneWidget);
  });

  testWidgets('关于页提供软件更新入口与版本号', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildMindCouncilTheme(), home: const AboutPage()),
    );
    await tester.pump();
    expect(find.byKey(const Key('about_update_entry')), findsOneWidget);
    expect(find.text('软件更新'), findsOneWidget);
    expect(find.text('v${AppConstants.version}'), findsWidgets);
    expect(find.textContaining('只写入本机存储'), findsOneWidget);
  });

  group('启动时检查更新', () {
    Future<StubCheckService> pumpApp(
      WidgetTester tester, {
      required UpdateCheckResult result,
    }) async {
      final CouncilController controller = CouncilController();
      await controller.init();
      final StubCheckService stub = StubCheckService(
        bridge: FakeApkBridge(),
        result: result,
      );
      await tester.pumpWidget(
        MindCouncilApp(controller: controller, updateService: stub),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 300));
      return stub;
    }

    testWidgets('发现新版本时用非阻塞提示告知，不自动下载', (WidgetTester tester) async {
      final StubCheckService stub = await pumpApp(
        tester,
        result: UpdateCheckResult(
          status: UpdateCheckStatus.updateAvailable,
          checkedAt: DateTime.now(),
          manifest: UpdateManifest.parse(manifestJson()),
        ),
      );
      expect(stub.checks, 1);
      expect(find.textContaining('发现新版本 v0.3.0'), findsOneWidget);
      expect(find.text('查看'), findsOneWidget);
      // 只是提示：不会自己进入下载，也不会出现下载按钮。
      expect(find.byKey(const Key('update_download_button')), findsNothing);
    });

    testWidgets('已是最新版本时不打扰用户', (WidgetTester tester) async {
      final StubCheckService stub = await pumpApp(
        tester,
        result: UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          checkedAt: DateTime.now(),
        ),
      );
      expect(stub.checks, 1);
      expect(find.textContaining('发现新版本'), findsNothing);
    });

    testWidgets('关掉「启动时检查更新」后不发请求', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        UpdatePreferences.autoCheckKey: false,
      });
      final StubCheckService stub = await pumpApp(
        tester,
        result: UpdateCheckResult(
          status: UpdateCheckStatus.updateAvailable,
          checkedAt: DateTime.now(),
          manifest: UpdateManifest.parse(manifestJson()),
        ),
      );
      expect(stub.checks, 0);
      expect(find.textContaining('发现新版本'), findsNothing);
    });

    testWidgets('12 小时内已经检查过就不重复请求', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        UpdatePreferences.lastCheckKey: DateTime.now().toIso8601String(),
      });
      final StubCheckService stub = await pumpApp(
        tester,
        result: UpdateCheckResult(
          status: UpdateCheckStatus.updateAvailable,
          checkedAt: DateTime.now(),
          manifest: UpdateManifest.parse(manifestJson()),
        ),
      );
      expect(stub.checks, 0);
    });
  });
}
