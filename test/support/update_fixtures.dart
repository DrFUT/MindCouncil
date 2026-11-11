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

/// 线上 `releases/latest` 返回的弱 ETag 形式。
const String sampleETag =
    'W/"871b9c51766266c63ea238e805667c73303cdbdf9c989e415a7cebc92d0e1486"';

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

/// GitHub `GET /repos/<repo>/releases/latest` 的响应体。
/// 用清单里的字段反向构造一份「自洽」的 Release 元数据，便于测试把
/// 其中一个字段单独改坏，验证服务端身份校验确实生效。
Map<String, dynamic> releaseJson({
  Map<String, dynamic>? manifest,
  String? tagName,
  bool? draft,
  bool? prerelease,
  String? apiUrl,
  String? htmlUrl,
  Object? assets,
  String? manifestBrowserDownloadUrl,
  String? manifestDigest,
  int? manifestSize,
  String? manifestState,
  bool includeManifestAsset = true,
  bool includeApkAsset = true,
  String? apkDigest,
  int? apkSize,
  String? apkBrowserDownloadUrl,
  String? apkAssetName,
}) {
  final Map<String, dynamic> m = manifest ?? manifestJson();
  final String tag = tagName ?? _str(m['tagName'], 'v0.3.0');
  final String apkName =
      apkAssetName ?? _str(m['apkAssetName'], 'MindCouncil-v0.3.0.apk');
  final String apkUrl =
      apkBrowserDownloadUrl ??
      _str(
        m['apkDownloadUrl'],
        '${UpdateConfig.releaseAssetUrlPrefix}$tag/$apkName',
      );
  final String manifestBody = jsonEncode(m);
  final int mSize = manifestSize ?? utf8.encode(manifestBody).length;
  final String mDigest =
      manifestDigest ?? 'sha256:${sha256Of(utf8.encode(manifestBody))}';
  final List<Object> list = <Object>[];
  if (includeApkAsset) {
    list.add(<String, dynamic>{
      'name': apkName,
      'browser_download_url': apkUrl,
      'size': apkSize ?? _int(m['apkSize'], apkBytes().length),
      'digest': apkDigest ?? 'sha256:${_str(m['sha256'], sha256Of(apkBytes()))}',
      'state': 'uploaded',
      'id': 1,
    });
  }
  if (includeManifestAsset) {
    list.add(<String, dynamic>{
      'name': UpdateConfig.manifestAssetName,
      'browser_download_url':
          manifestBrowserDownloadUrl ??
          '${UpdateConfig.releaseAssetUrlPrefix}$tag/${UpdateConfig.manifestAssetName}',
      'size': mSize,
      'digest': mDigest,
      'state': manifestState ?? 'uploaded',
      'id': 2,
    });
  }
  return <String, dynamic>{
    'url': apiUrl ?? '${UpdateConfig.repoApiPrefix}/releases/441254051',
    'html_url': htmlUrl ?? '${UpdateConfig.releasesTagUrlPrefix}$tag',
    'tag_name': tag,
    'draft': draft ?? (m['draft'] == true),
    'prerelease': prerelease ?? (m['prerelease'] == true),
    'published_at': _str(m['publishedAt'], '2026-11-20T10:00:00Z'),
    'created_at': _str(m['publishedAt'], '2026-11-20T10:00:00Z'),
    'assets': assets ?? list,
  };
}

/// GitHub `GET /repos/<repo>/contents/<file>` 的响应体（base64 内容）。
Map<String, dynamic> contentsJson({
  Map<String, dynamic>? manifest,
  String? name,
  String? content,
  String? url,
  String? encoding,
  String? type,
}) {
  final String fileName = name ?? UpdateConfig.manifestAssetName;
  final String body = content ?? jsonEncode(manifest ?? manifestJson());
  return <String, dynamic>{
    'name': fileName,
    'path': fileName,
    'type': type ?? 'file',
    'encoding': encoding ?? 'base64',
    'size': utf8.encode(body).length,
    'sha': 'fake-git-blob-sha',
    'content': base64.encode(utf8.encode(body)),
    'url': url ?? '${UpdateConfig.repoApiPrefix}/contents/$fileName?ref=main',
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

/// 记录每次请求，供测试断言：走了哪条通道、请求头是什么、
/// 有没有在 API 成功时误碰 Raw、有没有携带任何 Token。
class UpdateNetworkLog {
  final List<http.BaseRequest> requests = <http.BaseRequest>[];

  List<Uri> get urls =>
      requests.map((http.BaseRequest r) => r.url).toList(growable: false);

  List<String> get paths =>
      urls.map((Uri u) => u.toString()).toList(growable: false);

  bool get touchedRaw =>
      urls.any((Uri u) => u.host == 'raw.githubusercontent.com');

  bool get touchedApi => urls.any((Uri u) => u.host == UpdateConfig.apiHost);

  bool get touchedAssetCdn => urls.any(
    (Uri u) =>
        u.host == 'release-assets.githubusercontent.com' ||
        u.host == 'objects.githubusercontent.com',
  );

  bool get hasAuthorization => requests.any(
    (http.BaseRequest r) => r.headers.containsKey('authorization'),
  );

  int countOf(String host) =>
      urls.where((Uri u) => u.host == host).length;

  Map<String, String> headersOf(int index) => requests[index].headers;
}

/// 可编程的假 HTTP 客户端。
///
/// 按主机 + 路径把请求分流到：Release API / contents API / Release 清单
/// 资产 / 资产 CDN 重定向目标 / Raw 备用清单 / APK 资产。
/// 所有旧参数（manifestStatus、throwForManifest、apk* 等）保持兼容。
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
  // ── v0.5.1 API-first 新增 ──────────────────────────────
  Map<String, dynamic>? release,
  Object? releaseList,
  Map<String, dynamic>? contents,
  int? apiStatus,
  int? assetStatus,
  int? contentsStatus,
  int? rawStatus,
  Object? throwForApi,
  Object? throwForAsset,
  Object? throwForContents,
  Object? throwForRaw,
  String? apiBody,
  Object? assetBody,
  String? contentsBody,
  String? rawBody,
  String? assetRedirectTo,
  String? apkRedirectTo,
  int redirectHops = 1,
  String? etag,
  UpdateNetworkLog? log,
  Future<http.StreamedResponse>? Function(
    http.BaseRequest request,
    http.ByteStream bodyStream,
  )? customHandler,
}) {
  int redirectsServed = 0;

  http.StreamedResponse apkResponse(http.BaseRequest request) {
    _throwIf(throwForApk);
    final List<int> data = apk ?? apkBytes();
    if (apkChunks != null) {
      return http.StreamedResponse(
        Stream<List<int>>.fromIterable(apkChunks),
        apkStatus,
        contentLength: dropContentLength ? null : data.length,
        request: request,
      );
    }
    final List<int> sent =
        truncateBody ? data.sublist(0, data.length ~/ 2) : data;
    return http.StreamedResponse(
      Stream<List<int>>.value(sent),
      apkStatus,
      contentLength: dropContentLength ? null : data.length,
      request: request,
    );
  }

  return MockClient.streaming((
    http.BaseRequest request,
    http.ByteStream bodyStream,
  ) async {
    log?.requests.add(request);
    final Future<http.StreamedResponse>? custom =
        customHandler == null ? null : customHandler(request, bodyStream);
    if (custom != null) return custom;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final Uri url = request.url;
    final String path = url.path;
    final Map<String, dynamic> m = manifest ?? manifestJson();
    final String tag = _str(m['tagName'], 'v0.3.0');
    final String manifestText = jsonEncode(m);

    // 1) Release API：/releases/latest 或 /releases?per_page=
    if (url.host == UpdateConfig.apiHost &&
        (path.endsWith('/releases/latest') || path.endsWith('/releases'))) {
      _throwIf(throwForApi ?? throwForManifest);
      final int status = apiStatus ?? manifestStatus;
      if (status != 200) {
        return _response(request, status, utf8.encode('{}'));
      }
      final String body =
          apiBody ??
          jsonEncode(
            releaseList ??
                (release ??
                    releaseJson(
                      manifest: m,
                      tagName: tag,
                    )),
          );
      return _response(
        request,
        200,
        utf8.encode(body),
        headers: <String, String>{'etag': etag ?? sampleETag},
      );
    }

    // 2) contents API：纯 api.github.com 的清单兜底
    if (url.host == UpdateConfig.apiHost && path.contains('/contents/')) {
      _throwIf(throwForContents ?? throwForManifest);
      final int status = contentsStatus ?? manifestStatus;
      if (status != 200) return _response(request, status, utf8.encode('{}'));
      final String body =
          contentsBody ?? jsonEncode(contents ?? contentsJson(manifest: m));
      return _response(request, 200, utf8.encode(body));
    }

    // 3) Release 清单资产（github.com 直链，可模拟 302 到 CDN 或第三方）
    if (url.host == 'github.com' &&
        path.contains('/releases/download/') &&
        path.endsWith('/${UpdateConfig.manifestAssetName}')) {
      _throwIf(throwForAsset ?? throwForManifest);
      if (assetRedirectTo != null && redirectsServed < redirectHops) {
        redirectsServed += 1;
        return _response(
          request,
          302,
          const <int>[],
          headers: <String, String>{'location': assetRedirectTo},
          contentLength: 0,
        );
      }
      final int status = assetStatus ?? manifestStatus;
      if (status != 200) return _response(request, status, utf8.encode('{}'));
      return _response(request, 200, _encodeBody(assetBody ?? manifestText));
    }

    // 3b) 资产 CDN（GitHub 真实 302 目标）
    if (url.host == 'release-assets.githubusercontent.com' ||
        url.host == 'objects.githubusercontent.com') {
      if (path.endsWith('.apk')) return apkResponse(request);
      return _response(request, 200, _encodeBody(assetBody ?? manifestText));
    }

    // 4) Raw 备用通道
    if (url.host == 'raw.githubusercontent.com') {
      _throwIf(throwForRaw ?? throwForManifest);
      final int status = rawStatus ?? manifestStatus;
      if (status != 200) return _response(request, status, utf8.encode('{}'));
      return _response(request, 200, utf8.encode(rawBody ?? manifestText));
    }

    // 5) APK 资产
    if (url.host == 'github.com' &&
        path.contains('/releases/download/') &&
        path.endsWith('.apk')) {
      if (apkRedirectTo != null && redirectsServed < redirectHops) {
        redirectsServed += 1;
        return _response(
          request,
          302,
          const <int>[],
          headers: <String, String>{'location': apkRedirectTo},
          contentLength: 0,
        );
      }
      return apkResponse(request);
    }

    // 6) 其他域名（例如被篡改的重定向目标）：不应该被请求到
    return _response(request, 404, utf8.encode('{}'));
  });
}

http.StreamedResponse _response(
  http.BaseRequest request,
  int status,
  List<int> body, {
  Map<String, String> headers = const <String, String>{},
  int? contentLength,
}) => http.StreamedResponse(
  Stream<List<int>>.value(body),
  status,
  contentLength: contentLength ?? body.length,
  request: request,
  headers: headers,
);

List<int> _encodeBody(Object? body) {
  if (body is List<int>) return body;
  if (body is String) return utf8.encode(body);
  return utf8.encode(jsonEncode(body));
}

void _throwIf(Object? error) {
  if (error != null) throw error;
}

String _str(Object? value, String fallback) =>
    value is String && value.isNotEmpty ? value : fallback;

int _int(Object? value, int fallback) => value is int ? value : fallback;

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
