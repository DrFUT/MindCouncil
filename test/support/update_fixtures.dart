import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/services/apk_bridge.dart';

/// v0.4.0 起的正式 Release 证书指纹（2048/3072-bit RSA · SHA256withRSA）。
/// 用作「正常情况」的本机签名与清单声明签名。
const String certA = UpdateConfig.releaseSigningCertificateSha256;

/// 历史 debug 证书（v0.1.0–v0.3.0 四个 APK 共用）。
/// 只用于构造「跨签名迁移」场景。
const String legacyCert =
    '78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948';

/// 另一张证书：用于构造「签名不一致」的场景。
const String certB =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

/// 一份 2KB 的假 APK 内容；不需要是真 ZIP，因为元数据校验走的是
/// 可注入的 [ApkBridge]，不是真实解析。
List<int> apkBytes() => List<int>.generate(2048, (int i) => (i * 37) % 251);

String sha256Of(List<int> bytes) => sha256.convert(bytes).toString();

Map<String, dynamic> manifestJson({
  Object? versionCode = 4,
  String versionName = '0.3.0',
  String? sha256Value,
  int? apkSize,
  String? apkDownloadUrl,
  String? signingCert,
  bool draft = false,
  bool prerelease = false,
  int minSdkVersion = 24,
  String packageName = UpdateConfig.packageName,
  String? tagName,
  String? apkAssetName,
  String? releaseNotesUrl,
  String? releaseNotes,
  String? publishedAt,
  Object? schemaVersion = 1,
}) {
  final List<int> bytes = apkBytes();
  final String asset = apkAssetName ?? 'MindCouncil-v$versionName.apk';
  return <String, dynamic>{
    'schemaVersion': schemaVersion,
    'appName': '主脑议会',
    'packageName': packageName,
    'versionName': versionName,
    'versionCode': versionCode,
    'tagName': tagName ?? 'v$versionName',
    'releaseName': '主脑议会 v$versionName',
    'publishedAt': publishedAt ?? '2026-11-20T10:00:00Z',
    'apkAssetName': asset,
    'apkDownloadUrl':
        apkDownloadUrl ??
        '${UpdateConfig.apkUrlPrefix}${tagName ?? 'v$versionName'}/$asset',
    'apkSize': apkSize ?? bytes.length,
    'sha256': sha256Value ?? sha256Of(bytes),
    'signingCertificateSha256': signingCert ?? certA,
    'minSdkVersion': minSdkVersion,
    'releaseNotesUrl':
        releaseNotesUrl ??
        '${UpdateConfig.releaseNotesUrlPrefix}${tagName ?? 'v$versionName'}',
    'releaseNotes': releaseNotes ?? '· 新增应用内更新器\n· 修复表决卡折叠',
    'draft': draft,
    'prerelease': prerelease,
  };
}

InstalledAppInfo fakeInstalled({
  int versionCode = 3,
  String versionName = '0.2.1',
  int sdkInt = 34,
  String cert = certA,
}) => InstalledAppInfo(
  versionCode: versionCode,
  versionName: versionName,
  sdkInt: sdkInt,
  signingCertificateSha256: cert,
  canRequestPackageInstalls: true,
);

/// 按「清单 URL / APK URL」分流的假 HTTP 客户端。
http.Client buildClient({
  Map<String, dynamic>? manifest,
  List<int>? apk,
  int manifestStatus = 200,
  int apkStatus = 200,
  bool dropContentLength = false,
  bool truncateBody = false,
  Duration delay = Duration.zero,
  Object? throwForManifest,
  Object? throwForApk,
  List<List<int>>? apkChunks,
}) {
  return MockClient.streaming((
    http.BaseRequest request,
    http.ByteStream bodyStream,
  ) async {
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final bool isManifest = request.url.path.endsWith('.json');
    if (isManifest) {
      if (throwForManifest != null) throw throwForManifest;
      final List<int> body = utf8.encode(jsonEncode(manifest ?? manifestJson()));
      return http.StreamedResponse(
        Stream<List<int>>.value(body),
        manifestStatus,
        contentLength: body.length,
        request: request,
      );
    }
    if (throwForApk != null) throw throwForApk;
    final List<int> data = apk ?? apkBytes();
    if (apkChunks != null) {
      return http.StreamedResponse(
        Stream<List<int>>.fromIterable(apkChunks),
        apkStatus,
        contentLength: dropContentLength ? null : data.length,
        request: request,
      );
    }
    final List<int> sent = truncateBody ? data.sublist(0, data.length ~/ 2) : data;
    return http.StreamedResponse(
      Stream<List<int>>.value(sent),
      apkStatus,
      contentLength: dropContentLength ? null : data.length,
      request: request,
    );
  });
}

/// 可编程的原生桥接替身：不在真机上也能把每条校验分支跑到。
class FakeApkBridge implements ApkBridge {
  FakeApkBridge({
    InstalledAppInfo? installed,
    ApkInspection? inspection,
    this.permissionGranted = true,
  }) : installed = installed ?? fakeInstalled(),
       _inspection = inspection;

  InstalledAppInfo installed;
  ApkInspection? _inspection;
  bool permissionGranted;
  bool settingsOpened = false;
  int installCalls = 0;
  String? lastInstallPath;
  Object? inspectError;
  Object? installError;
  String updatesDir = '';

  final StreamController<InstallEvent> _events =
      StreamController<InstallEvent>.broadcast();

  void emitInstall(InstallEvent event) => _events.add(event);

  @override
  Stream<InstallEvent> get installEvents => _events.stream;

  @override
  Future<InstalledAppInfo> installedInfo() async => installed;

  @override
  Future<ApkInspection> inspectApk(String path) async {
    if (inspectError != null) throw inspectError!;
    return _inspection ??
        ApkInspection(
          packageName: UpdateConfig.packageName,
          versionCode: 4,
          versionName: '0.3.0',
          signingCertificateSha256: certA,
        );
  }

  @override
  Future<bool> canRequestPackageInstalls() async => permissionGranted;

  @override
  Future<void> openUnknownSourcesSettings() async => settingsOpened = true;

  @override
  Future<void> startInstall(String path) async {
    if (installError != null) throw installError!;
    installCalls += 1;
    lastInstallPath = path;
  }

  @override
  Future<String> updatesDirectory() async => updatesDir;

  Future<void> dispose() async {
    await _events.close();
  }
}
