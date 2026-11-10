import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/update_manifest.dart';
import 'package:mind_council/services/apk_bridge.dart';
import 'package:mind_council/services/update_service.dart';

import 'support/update_fixtures.dart';

void main() {
  late Directory tempDir;
  late FakeApkBridge bridge;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mc_update_test');
    bridge = FakeApkBridge();
  });

  tearDown(() async {
    await bridge.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  UpdateService service({
    http.Client? client,
    FakeApkBridge? withBridge,
    Duration? manifestTimeout,
    Duration? downloadTimeout,
  }) => UpdateService(
    client: client ?? buildClient(),
    bridge: withBridge ?? bridge,
    downloadDirectory: tempDir,
    manifestTimeout: manifestTimeout,
    downloadTimeout: downloadTimeout,
  );

  List<String> filesInTemp() => tempDir
      .listSync()
      .whereType<File>()
      .map((File f) => f.uri.pathSegments.last)
      .toList();

  group('检查更新', () {
    test('线上 versionCode 更大时报告有更新', () async {
      final UpdateCheckResult r = await service().checkForUpdate(
        currentVersionCode: 3,
        deviceSdkInt: 34,
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.hasUpdate, isTrue);
      expect(r.manifest!.versionCode, 4);
      expect(r.manifest!.versionName, '0.3.0');
    });

    test('线上与本机一致时报告已是最新', () async {
      final UpdateCheckResult r = await service().checkForUpdate(
        currentVersionCode: 4,
        deviceSdkInt: 34,
      );
      expect(r.status, UpdateCheckStatus.upToDate);
      expect(r.hasUpdate, isFalse);
    });

    test('本机比公开稳定版更新时不会被要求降级', () async {
      final UpdateCheckResult r = await service().checkForUpdate(
        currentVersionCode: 9,
        deviceSdkInt: 34,
      );
      expect(r.status, UpdateCheckStatus.newerThanChannel);
      expect(r.hasUpdate, isFalse);
    });

    test('设备 SDK 低于 minSdkVersion 时报告不兼容', () async {
      final UpdateCheckResult r = await service().checkForUpdate(
        currentVersionCode: 3,
        deviceSdkInt: 23,
      );
      expect(r.status, UpdateCheckStatus.deviceIncompatible);
      expect(r.message, contains('API 24'));
    });

    test('HTTP 非 200 时给出网络错误而不是当成没更新', () async {
      final UpdateCheckResult r = await service(
        client: buildClient(manifestStatus: 500),
      ).checkForUpdate(currentVersionCode: 3, deviceSdkInt: 34);
      expect(r.status, UpdateCheckStatus.networkError);
      expect(r.message, contains('500'));
    });

    test('连接异常时返回网络错误', () async {
      final UpdateCheckResult r = await service(
        client: buildClient(throwForManifest: const SocketException('offline')),
      ).checkForUpdate(currentVersionCode: 3, deviceSdkInt: 34);
      expect(r.status, UpdateCheckStatus.networkError);
    });

    test('清单请求超时单独报告超时', () async {
      final UpdateCheckResult r = await service(
        client: buildClient(delay: const Duration(milliseconds: 300)),
        manifestTimeout: const Duration(milliseconds: 30),
      ).checkForUpdate(currentVersionCode: 3, deviceSdkInt: 34);
      expect(r.status, UpdateCheckStatus.networkError);
      expect(r.message, UpdateFailureCode.timeout.userMessage);
    });

    test('HTTP 404（发行仓库还没有稳定版）按「暂无可用版本」处理，不报错', () async {
      final UpdateCheckResult r = await service(
        client: buildClient(manifestStatus: 404),
      ).checkForUpdate(currentVersionCode: 3, deviceSdkInt: 34);
      expect(r.status, UpdateCheckStatus.upToDate);
      expect(r.hasUpdate, isFalse);
      expect(r.message, contains('暂时没有可用的稳定版本'));
    });

    test('Draft 清单被拒绝，不会当成可更新版本', () async {
      final UpdateCheckResult r = await service(
        client: buildClient(manifest: manifestJson(draft: true)),
      ).checkForUpdate(currentVersionCode: 3, deviceSdkInt: 34);
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('Draft'));
    });

    test('稳定通道遇到 Pre-release 清单直接拒绝', () async {
      final UpdateCheckResult r = await service(
        client: buildClient(manifest: manifestJson(prerelease: true)),
      ).checkForUpdate(currentVersionCode: 3, deviceSdkInt: 34);
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('Pre-release'));
    });

    test('清单 JSON 坏掉时报告无效而不是崩溃', () async {
      final UpdateCheckResult r = await service(
        client: buildClient(manifest: <String, dynamic>{'schemaVersion': 'x'}),
      ).checkForUpdate(currentVersionCode: 3, deviceSdkInt: 34);
      expect(r.status, UpdateCheckStatus.invalidManifest);
    });
  });

  group('下载与校验', () {
    test('下载成功后落盘、SHA-256 一致、无残留 .part', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final List<DownloadProgress> progress = <DownloadProgress>[];
      final VerifiedApk apk = await service().downloadAndVerify(
        manifest: m,
        currentVersionCode: 3,
        installed: bridge.installed,
        onProgress: progress.add,
      );
      expect(apk.sha256, sha256Of(apkBytes()));
      expect(apk.signingCertificateSha256, certA);
      expect(File(apk.path).existsSync(), isTrue);
      expect(filesInTemp(), <String>['MindCouncil-v0.3.0.apk']);
      expect(progress, isNotEmpty);
      expect(progress.last.received, apkBytes().length);
      expect(progress.last.fraction, closeTo(1.0, 0.0001));
    });

    test('体积与清单不一致时立刻终止，不下载完才失败', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final UpdateService s = service(
        client: buildClient(
          apk: List<int>.generate(1024, (int i) => i % 251),
        ),
      );
      await expectLater(
        s.downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.downloadSizeMismatch,
          ),
        ),
      );
      expect(filesInTemp(), isEmpty);
    });

    test('下载被截断时按体积不符拒绝并清理半成品', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final UpdateService s = service(
        client: buildClient(dropContentLength: true, truncateBody: true),
      );
      await expectLater(
        s.downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.downloadSizeMismatch,
          ),
        ),
      );
      expect(filesInTemp(), isEmpty);
    });

    test('SHA-256 不匹配时拒绝安装', () async {
      final UpdateManifest m = UpdateManifest.parse(
        manifestJson(sha256Value: sha256Of(List<int>.filled(2048, 7))),
      );
      await expectLater(
        service().downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.checksumMismatch,
          ),
        ),
      );
      expect(filesInTemp(), isEmpty, reason: '校验失败必须删掉下载文件');
    });

    test('取消下载后回到可重试状态并清理文件', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final List<int> bytes = apkBytes();
      final UpdateCancelToken token = UpdateCancelToken();
      final UpdateService s = service(
        client: buildClient(
          apkChunks: <List<int>>[
            bytes.sublist(0, 1024),
            bytes.sublist(1024),
          ],
        ),
      );
      await expectLater(
        s.downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
          cancelToken: token,
          onProgress: (DownloadProgress p) => token.cancel(),
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.cancelled,
          ),
        ),
      );
      expect(filesInTemp(), isEmpty);
    });

    test('APK 包名与本 App 不一致时拒绝', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final FakeApkBridge bad = FakeApkBridge(
        inspection: const ApkInspection(
          packageName: 'com.evil.council',
          versionCode: 4,
          versionName: '0.3.0',
          signingCertificateSha256: certA,
        ),
      );
      await expectLater(
        service(withBridge: bad).downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.packageMismatch,
          ),
        ),
      );
      await bad.dispose();
    });

    test('APK 实际 versionCode 与清单不一致时拒绝', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final FakeApkBridge bad = FakeApkBridge(
        inspection: const ApkInspection(
          packageName: UpdateConfig.packageName,
          versionCode: 99,
          versionName: '9.9.9',
          signingCertificateSha256: certA,
        ),
      );
      await expectLater(
        service(withBridge: bad).downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.versionCodeMismatch,
          ),
        ),
      );
      await bad.dispose();
    });

    test('APK 签名与清单声明的指纹不一致时拒绝', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final FakeApkBridge bad = FakeApkBridge(
        inspection: const ApkInspection(
          packageName: UpdateConfig.packageName,
          versionCode: 4,
          versionName: '0.3.0',
          signingCertificateSha256: certB,
        ),
      );
      await expectLater(
        service(withBridge: bad).downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.signatureMismatch,
          ),
        ),
      );
      await bad.dispose();
    });

    test('APK 签名与本机已安装版本不一致时拒绝（装不上就别下）', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final FakeApkBridge other = FakeApkBridge(
        installed: fakeInstalled(cert: certB),
      );
      await expectLater(
        service(withBridge: other).downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: other.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.signatureMismatch,
          ),
        ),
      );
      await other.dispose();
    });

    test('本机是历史 debug 证书、目标是正式证书时，给出「需要迁移」而不是含糊的签名冲突', () async {
      // 这正是 v0.3.0/v0.4.0 用户升级到正式签名版时的真实情形：
      // Android 不允许跨签名覆盖安装，所以必须把话说明白，让用户先备份再卸载。
      final UpdateManifest m = UpdateManifest.parse(
        manifestJson(signingCert: certA),
      );
      final FakeApkBridge legacy = FakeApkBridge(
        installed: fakeInstalled(cert: legacyCert),
      );
      await expectLater(
        service(withBridge: legacy).downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: legacy.installed,
        ),
        throwsA(
          isA<UpdateException>()
              .having(
                (UpdateException e) => e.code,
                'code',
                UpdateFailureCode.signatureMigrationRequired,
              )
              .having(
                (UpdateException e) => e.userMessage,
                'message',
                allOf(
                  contains('导出加密备份'),
                  contains('卸载旧版'),
                  contains('API Key'),
                ),
              ),
        ),
      );
      await legacy.dispose();
    });

    test('迁移场景同样不会调用安装程序，也不会留下半成品', () async {
      final UpdateManifest m = UpdateManifest.parse(
        manifestJson(signingCert: certA),
      );
      final FakeApkBridge legacy = FakeApkBridge(
        installed: fakeInstalled(cert: legacyCert),
      );
      final UpdateService s = service(withBridge: legacy);
      await expectLater(
        s.downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: legacy.installed,
        ),
        throwsA(isA<UpdateException>()),
      );
      expect(legacy.installCalls, 0);
      expect(filesInTemp(), isEmpty, reason: '校验失败的文件必须删干净');
      await legacy.dispose();
    });

    test('历史 debug 证书升级到「另一张非正式证书」仍按普通签名冲突处理', () async {
      // 不能因为「本机是 debug 证书」就放松成「任何新证书都算迁移」。
      final UpdateManifest m = UpdateManifest.parse(
        manifestJson(signingCert: certB),
      );
      final FakeApkBridge legacy = FakeApkBridge(
        installed: fakeInstalled(cert: legacyCert),
      );
      await expectLater(
        service(withBridge: legacy).downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: legacy.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.signatureMismatch,
          ),
        ),
      );
      await legacy.dispose();
    });

    test('已装正式证书时，同证书的新版本可以正常通过', () async {
      final UpdateManifest m = UpdateManifest.parse(
        manifestJson(signingCert: certA),
      );
      final FakeApkBridge same = FakeApkBridge(
        installed: fakeInstalled(cert: certA),
      );
      final VerifiedApk apk = await service(withBridge: same).downloadAndVerify(
        manifest: m,
        currentVersionCode: 3,
        installed: same.installed,
      );
      expect(apk.signingCertificateSha256, certA);
      await same.dispose();
    });

    test('拒绝降级：清单版本不高于本机时直接失败', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      await expectLater(
        service().downloadAndVerify(
          manifest: m,
          currentVersionCode: 4,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.downgrade,
          ),
        ),
      );
      expect(filesInTemp(), isEmpty);
    });

    test('非白名单下载地址被拒绝（即使清单绕过了校验）', () async {
      final UpdateManifest m = UpdateManifest(
        schemaVersion: 1,
        appName: '主脑议会',
        packageName: UpdateConfig.packageName,
        versionName: '0.3.0',
        versionCode: 4,
        tagName: 'v0.3.0',
        releaseName: 'x',
        publishedAt: DateTime.utc(2026, 11, 20),
        apkAssetName: 'MindCouncil-v0.3.0.apk',
        apkDownloadUrl: 'https://evil.example.com/MindCouncil-v0.3.0.apk',
        apkSize: 2048,
        sha256: sha256Of(apkBytes()),
        signingCertificateSha256: certA,
        minSdkVersion: 24,
        releaseNotesUrl: 'https://example.com',
        releaseNotes: 'x',
        draft: false,
        prerelease: false,
      );
      await expectLater(
        service().downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.untrustedUrl,
          ),
        ),
      );
    });

    test('APK 下载返回 404 时报 HTTP 错误并清理', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      await expectLater(
        service(
          client: buildClient(apkStatus: 404, dropContentLength: true),
        ).downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.httpStatus,
          ),
        ),
      );
    });

    test('APK 无法被系统解析时报「安装包已损坏」', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      bridge.inspectError = ApkBridgeException('invalid_apk', '系统无法解析该安装包');
      await expectLater(
        service().downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: bridge.installed,
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.invalidApk,
          ),
        ),
      );
      expect(filesInTemp(), isEmpty);
    });
  });

  group('安装结果映射', () {
    test('安装事件能区分成功、取消与签名冲突', () async {
      final List<InstallEvent> events = <InstallEvent>[];
      final subscription = bridge.installEvents.listen(events.add);
      bridge.emitInstall(const InstallEvent(InstallStatus.started));
      bridge.emitInstall(const InstallEvent(InstallStatus.userAction));
      bridge.emitInstall(const InstallEvent(InstallStatus.installed));
      bridge.emitInstall(
        const InstallEvent(InstallStatus.conflict, message: '签名冲突'),
      );
      bridge.emitInstall(const InstallEvent(InstallStatus.aborted));
      await Future<void>.delayed(Duration.zero);
      await subscription.cancel();
      expect(events.map((InstallEvent e) => e.status), <InstallStatus>[
        InstallStatus.started,
        InstallStatus.userAction,
        InstallStatus.installed,
        InstallStatus.conflict,
        InstallStatus.aborted,
      ]);
      expect(events.last.isTerminal, isTrue);
      expect(events[1].isTerminal, isFalse);
    });
  });

  group('v0.4.0 签名身份常量', () {
    test('正式证书与历史 debug 证书是两张不同的证书', () {
      expect(
        UpdateConfig.releaseSigningCertificateSha256.length,
        64,
        reason: 'SHA-256 十六进制必须 64 位',
      );
      expect(
        UpdateConfig.legacyDebugSigningCertificates
            .contains(UpdateConfig.releaseSigningCertificateSha256),
        isFalse,
      );
      expect(UpdateConfig.isLegacyDebugCertificate(legacyCert), isTrue);
      expect(UpdateConfig.isReleaseCertificate(certA), isTrue);
    });

    test('钉扎指纹就是正式证书（不再留空）', () {
      expect(
        UpdateConfig.pinnedSigningCertificateSha256,
        UpdateConfig.releaseSigningCertificateSha256,
      );
    });

    test('只有「历史 debug → 正式」才算迁移', () {
      expect(
        UpdateConfig.requiresSignatureMigration(
          installedFingerprint: legacyCert,
          targetFingerprint: certA,
        ),
        isTrue,
      );
      // 反向、同证书、陌生证书都不算迁移。
      expect(
        UpdateConfig.requiresSignatureMigration(
          installedFingerprint: certA,
          targetFingerprint: legacyCert,
        ),
        isFalse,
      );
      expect(
        UpdateConfig.requiresSignatureMigration(
          installedFingerprint: certA,
          targetFingerprint: certA,
        ),
        isFalse,
      );
      expect(
        UpdateConfig.requiresSignatureMigration(
          installedFingerprint: legacyCert,
          targetFingerprint: certB,
        ),
        isFalse,
      );
      expect(
        UpdateConfig.requiresSignatureMigration(
          installedFingerprint: null,
          targetFingerprint: certA,
        ),
        isFalse,
      );
    });
  });
}
