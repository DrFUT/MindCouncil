import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;

import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/github_release.dart';
import 'package:mind_council/models/update_manifest.dart';
import 'package:mind_council/services/apk_bridge.dart';
import 'package:mind_council/services/update_cache.dart';

/// 更新流程的失败原因。每个原因都有明确的用户可读文案，
/// 不存在「更新失败」这种无法行动的笼统提示。
///
/// v0.5.1 起把「GitHub API 失败」「清单下载失败」「清单格式错误」
/// 「APK 下载失败」「SHA-256 不匹配」「签名不匹配」分开，方便 UI 与
/// 诊断信息给出可行动的提示。
enum UpdateFailureCode {
  network('网络不可用，无法连接更新服务器。'),
  timeout('连接更新服务器超时。'),
  httpStatus('更新服务器返回了异常状态。'),
  githubApiFailed('无法连接 GitHub 更新接口，请检查网络后重试。'),
  githubApiRateLimited('GitHub 更新接口暂时限流，请稍后再试。'),
  releaseMetadataInvalid('GitHub Release 信息不符合预期，已拒绝本次更新。'),
  manifestDownloadFailed('更新清单下载失败，请检查网络后重试。'),
  manifestDigestMismatch('更新清单与 Release 资产摘要不一致，已拒绝。'),
  manifestSigningCertificateMismatch(
    '更新清单里的签名证书指纹与本应用钉扎值不一致，已拒绝。',
  ),
  releaseAssetMismatch('Release 里的 APK 资产与清单不一致，已拒绝。'),
  malformedManifest('更新清单格式不正确。'),
  untrustedUrl('更新地址不在受信任的范围内，已拒绝。'),
  apkDownloadFailed('安装包下载失败，请检查网络后重试。'),
  downloadSizeMismatch('下载文件大小与清单不一致，已拒绝安装。'),
  checksumMismatch('安装包校验失败（SHA-256 不匹配），已拒绝安装。'),
  cancelled('已取消下载。'),
  invalidApk('安装包已损坏，系统无法解析。'),
  packageMismatch('安装包的应用标识与本 App 不一致，已拒绝安装。'),
  versionCodeMismatch('安装包版本与清单声明不一致，已拒绝安装。'),
  signatureMismatch('安装包签名与当前应用不一致，无法覆盖安装。'),
  signatureMigrationRequired(
    '这个版本换用了正式签名证书，Android 不允许跨签名覆盖安装。'
    '请先在「档案 → 数据备份」导出加密备份，然后卸载旧版、安装新版，'
    '再用同一个口令把备份导入回来；API Key 需要在导入后重新填写。',
  ),
  downgrade('该版本不比当前版本更新，已拒绝降级安装。'),
  storage('设备存储空间不足或写入失败。'),
  installPermission('尚未允许本应用安装应用，请在系统设置中开启。'),
  installFailed('系统安装程序未能完成安装。'),
  unsupported('当前平台不支持应用内更新。');

  const UpdateFailureCode(this.userMessage);

  final String userMessage;
}

class UpdateException implements Exception {
  UpdateException(this.code, {this.detail});

  final UpdateFailureCode code;
  final String? detail;

  String get userMessage =>
      detail == null ? code.userMessage : '${code.userMessage}（$detail）';

  @override
  String toString() => 'UpdateException(${code.name}): $detail';
}

/// 取消下载的令牌：UI 的「取消」按钮把它置位，下载循环在下一块数据处退出
/// 并删除半成品文件。
class UpdateCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

enum UpdateCheckStatus {
  /// 有可安装的新版本。
  updateAvailable,

  /// 已是最新稳定版。
  upToDate,

  /// 清单或 Release 元数据不合法：字段缺失、地址不可信、Draft、
  /// 预发布混入稳定通道等。
  invalidManifest,

  /// 网络失败（API 主通道与 Raw 备用通道都失败），不影响 App 现有功能。
  /// 绝不是「当前已是最新版本」。
  networkError,

  /// 设备的 Android 版本低于新版本要求。
  deviceIncompatible,

  /// 本机版本比公开稳定版更新（例如本地构建或预发布用户）。
  newerThanChannel,
}

/// 本次清单是从哪条通道拿到的，用于 UI 展示与真机验收取证。
enum UpdateManifestSource {
  releaseAsset('GitHub API · Release 资产'),
  apiContents('GitHub API · 仓库文件兜底'),
  rawFallback('备用通道 · Raw 清单'),
  notModified('本地缓存 · 304 未变更'),
  none('未取得清单');

  const UpdateManifestSource(this.label);

  final String label;
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    required this.checkedAt,
    this.manifest,
    this.message = '',
    this.failureCode,
    this.source = UpdateManifestSource.none,
    this.diagnostics = const <String>[],
    this.releaseTag,
  });

  final UpdateCheckStatus status;
  final DateTime checkedAt;
  final UpdateManifest? manifest;
  final String message;

  /// 失败时的精确原因；成功时为 null。
  final UpdateFailureCode? failureCode;

  final UpdateManifestSource source;

  /// 网络失败诊断信息：记录每一条通道、每一步的失败原因，供用户与
  /// 开发者判断「到底是哪一段网络不通」。不含任何凭据。
  final List<String> diagnostics;

  final String? releaseTag;

  bool get hasUpdate => status == UpdateCheckStatus.updateAvailable;
}

/// 校验通过的安装包，包含落盘路径与全部已核验过的指纹。
class VerifiedApk {
  const VerifiedApk({
    required this.path,
    required this.manifest,
    required this.sha256,
    required this.signingCertificateSha256,
  });

  final String path;
  final UpdateManifest manifest;
  final String sha256;
  final String signingCertificateSha256;
}

/// 下载进度（0～1 在 [fraction] 里算，除法收在此处避免 UI 重复处理 0 分母）。
class DownloadProgress {
  const DownloadProgress({required this.received, required this.total});

  final int received;
  final int total;

  double get fraction => total <= 0 ? 0 : (received / total).clamp(0.0, 1.0);
}

/// 一条通道的传输级失败。安全/协议违规不走这里，而是直接 [hardReject]。
class _ChannelFailure {
  const _ChannelFailure(this.stage, this.code, this.message);

  final String stage;
  final UpdateFailureCode code;
  final String message;

  bool get isTimeout => code == UpdateFailureCode.timeout;
  bool get isConnection => code == UpdateFailureCode.network;
}

class _StageException implements Exception {
  const _StageException(this.failure);

  final _ChannelFailure failure;
}

/// 安全/格式违规：立即终止整次检查，不允许再换通道试一遍来「冲掉」错误。
class _RejectException implements Exception {
  const _RejectException(this.status, this.code, this.message);

  final UpdateCheckStatus status;
  final UpdateFailureCode code;
  final String message;
}

/// 更新服务：检查清单 → 下载 → 逐层校验 → 交给安装桥接。
///
/// 校验顺序是刻意的：网络层 → Release 身份 → 清单字段 → 体积 → SHA-256
/// → APK 元数据 → 签名指纹。任何一层失败都直接终止，绝不在校验未完成时
/// 继续安装。
///
/// v0.5.1 网络架构（API-first）：
/// ```
/// A1 GET api.github.com/repos/<固定仓库>/releases/latest   （+ ETag/304）
///      ↓ 解析 Release JSON：排除 Draft/Pre-release，确认固定仓库，
///        从 assets 精确找 update-manifest.json
/// A2 GET assets[].browser_download_url                    （手动跟随 302）
///      ↓ 失败才走
/// A3 GET api.github.com/repos/<固定仓库>/contents/...     （纯 API，无 CDN）
///      ↓ A1 或 A2/A3 都失败才走
/// B  GET raw.githubusercontent.com/.../update-manifest.json  （旧备用通道）
/// ```
/// API 成功时**绝不**再请求 Raw；Raw 失败也不会覆盖 API 的成功结果。
class UpdateService {
  UpdateService({
    http.Client? client,
    ApkBridge? bridge,
    Directory? downloadDirectory,
    Duration? manifestTimeout,
    Duration? downloadTimeout,
    UpdateCacheStore? cache,
  }) : _client = client ?? _defaultClient(),
       _bridge = bridge ?? MethodChannelApkBridge(),
       _downloadDirectory = downloadDirectory,
       _manifestTimeout = manifestTimeout ?? UpdateConfig.manifestTimeout,
       _downloadTimeout = downloadTimeout ?? UpdateConfig.downloadTimeout,
       _cache = cache ?? SharedPreferencesUpdateCacheStore();

  /// 生产环境的默认客户端：显式设置 TCP 连接超时；读取超时由每个请求
  /// 与响应流上的 `.timeout()` 落实。测试用 MockClient 注入，不走这里。
  static http.Client _defaultClient() {
    final HttpClient io = HttpClient()
      ..connectionTimeout = UpdateConfig.connectTimeout;
    return IOClient(io);
  }

  final http.Client _client;
  final ApkBridge _bridge;
  final Directory? _downloadDirectory;
  final Duration _manifestTimeout;
  final Duration _downloadTimeout;
  final UpdateCacheStore _cache;

  ApkBridge get bridge => _bridge;

  void dispose() => _client.close();

  /// 检查更新。只认配置里写死的固定地址，不接受外部传入任意 URL。
  Future<UpdateCheckResult> checkForUpdate({
    required int currentVersionCode,
    required int deviceSdkInt,
    bool prerelease = false,
    DateTime? now,
  }) async {
    final DateTime checkedAt = now ?? DateTime.now();
    final List<String> diagnostics = <String>[];
    try {
      return await _checkFlow(
        currentVersionCode: currentVersionCode,
        deviceSdkInt: deviceSdkInt,
        prerelease: prerelease,
        checkedAt: checkedAt,
        diagnostics: diagnostics,
      );
    } on _RejectException catch (e) {
      return UpdateCheckResult(
        status: e.status,
        checkedAt: checkedAt,
        message: e.message,
        failureCode: e.code,
        diagnostics: diagnostics,
      );
    }
  }

  Future<UpdateCheckResult> _checkFlow({
    required int currentVersionCode,
    required int deviceSdkInt,
    required bool prerelease,
    required DateTime checkedAt,
    required List<String> diagnostics,
  }) async {
    final String channel = prerelease ? 'prerelease' : 'stable';
    final CachedReleaseCheck? cached = await _readCache();
    final CachedReleaseCheck? usableCache =
        (cached != null && cached.channel == channel && cached.isUsable)
            ? cached
            : null;

    // ── A1：GitHub Release 元数据 ──────────────────────────────
    final Uri apiUri = Uri.parse(
      prerelease
          ? UpdateConfig.releasesApiUrl
          : UpdateConfig.latestReleaseApiUrl,
    );
    if (!_isTrusted(apiUri, UpdateConfig.allowedApiHosts) ||
        !apiUri.toString().startsWith(UpdateConfig.repoApiPrefix)) {
      throw const _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.untrustedUrl,
        '更新地址不在受信任的范围内，已拒绝。',
      );
    }

    GitHubRelease? release;
    String? rawReleaseJson;
    String? etag;
    bool fromCache = false;
    _ChannelFailure? apiFailure;
    bool apiNotFound = false;

    bool conditional =
        !prerelease && usableCache != null && usableCache.etag.isNotEmpty;
    for (int attempt = 0; attempt < 2; attempt++) {
      final Map<String, String> headers = _apiHeaders();
      if (conditional) headers['If-None-Match'] = usableCache!.etag;
      late http.Response response;
      try {
        response = await _getBytes(
          apiUri,
          headers: headers,
          allowedHosts: UpdateConfig.allowedApiHosts,
          maxBytes: UpdateConfig.maxManifestBytes,
          timeout: _manifestTimeout,
          stage: 'GitHub API',
        );
      } on _StageException catch (e) {
        _hardRejectIfUntrusted(e.failure);
        apiFailure = e.failure;
        break;
      }

      if (response.statusCode == 304 && !prerelease) {
        if (conditional && usableCache != null) {
          try {
            final Object? decoded = jsonDecode(usableCache.releaseJson);
            release = GitHubRelease.parse(decoded);
            rawReleaseJson = usableCache.releaseJson;
            etag = usableCache.etag;
            fromCache = true;
            diagnostics.add(
              'GitHub API 返回 304 Not Modified，复用上次已校验通过的 Release 元数据与清单。',
            );
            break;
          } catch (_) {
            // 缓存损坏：清掉并强制无条件重取，绝不拿坏缓存当成功。
            await _clearCache();
            conditional = false;
            diagnostics.add('304 缓存不可用，已清除并重新请求。');
            continue;
          }
        }
        conditional = false;
        diagnostics.add('收到 304 但本机没有可用缓存，去掉 If-None-Match 重发一次。');
        continue;
      }

      if (response.statusCode == 404) {
        apiNotFound = true;
        apiFailure = _ChannelFailure(
          'GitHub API',
          UpdateFailureCode.httpStatus,
          _httpMessage('GitHub API', 404),
        );
        break;
      }
      if (response.statusCode != 200) {
        apiFailure = _ChannelFailure(
          'GitHub API',
          _codeForStatus(response.statusCode),
          _httpMessage('GitHub API', response.statusCode),
        );
        break;
      }

      final String body;
      try {
        body = utf8.decode(response.bodyBytes);
      } catch (_) {
        throw const _RejectException(
          UpdateCheckStatus.invalidManifest,
          UpdateFailureCode.releaseMetadataInvalid,
          'GitHub Release 信息不符合预期，已拒绝本次更新。（响应不是 UTF-8）',
        );
      }
      try {
        final Object? decoded = jsonDecode(body);
        release = prerelease
            ? GitHubRelease.parseList(decoded)
            : GitHubRelease.parse(decoded);
        rawReleaseJson = body;
        etag = response.headers['etag'];
      } on ReleaseException catch (e) {
        throw _RejectException(
          UpdateCheckStatus.invalidManifest,
          UpdateFailureCode.releaseMetadataInvalid,
          '${UpdateFailureCode.releaseMetadataInvalid.userMessage} ${e.summary}',
        );
      } on FormatException catch (_) {
        throw const _RejectException(
          UpdateCheckStatus.invalidManifest,
          UpdateFailureCode.releaseMetadataInvalid,
          'GitHub Release 信息不符合预期，已拒绝本次更新。（JSON 无法解析）',
        );
      }
      break;
    }

    if (apiFailure != null) {
      diagnostics.add(apiFailure.message);
    }

    // ── A2 / A3：从 Release 资产拿清单原文 ─────────────────────
    List<int>? manifestBytes;
    UpdateManifestSource source = UpdateManifestSource.none;
    final List<_ChannelFailure> manifestFailures = <_ChannelFailure>[];

    if (fromCache && usableCache != null && release != null) {
      // 304：清单原文就在缓存里，不必再打一次网络。
      final List<int> bytes = utf8.encode(usableCache.manifestJson);
      _verifyAssetDigest(release, bytes);
      manifestBytes = bytes;
      source = UpdateManifestSource.notModified;
    } else if (release != null) {
      // A2：browser_download_url（GitHub 会 302 到资产 CDN）。
      final String assetUrl = release.manifestAsset.browserDownloadUrl;
      final Uri? assetUri = Uri.tryParse(assetUrl);
      if (assetUri == null ||
          !_isTrusted(assetUri, UpdateConfig.allowedManifestHosts) ||
          assetUri.host != 'github.com' ||
          !assetUrl.startsWith(UpdateConfig.releaseAssetUrlPrefix)) {
        throw const _RejectException(
          UpdateCheckStatus.invalidManifest,
          UpdateFailureCode.untrustedUrl,
          '更新地址不在受信任的范围内，已拒绝。',
        );
      }
      try {
        final http.Response response = await _getBytes(
          assetUri,
          headers: _assetHeaders(),
          allowedHosts: UpdateConfig.allowedManifestHosts,
          maxBytes: UpdateConfig.maxManifestBytes,
          timeout: _manifestTimeout,
          stage: '清单资产',
        );
        if (response.statusCode != 200) {
          manifestFailures.add(
            _ChannelFailure(
              '清单资产',
              _codeForStatus(response.statusCode),
              _httpMessage('清单资产', response.statusCode),
            ),
          );
        } else {
          _verifyAssetDigest(release, response.bodyBytes);
          manifestBytes = response.bodyBytes;
          source = UpdateManifestSource.releaseAsset;
        }
      } on _StageException catch (e) {
        _hardRejectIfUntrusted(e.failure);
        manifestFailures.add(e.failure);
      }

      // A3：纯 API 兜底。github.com 资产直链在部分网络下会被拦，
      // 但 api.github.com 通；contents 端点直接返回 base64 文件，
      // 不经过 raw / CDN 域名。仍然受 A1 的 Release 元数据校验约束。
      if (manifestBytes == null) {
        final Uri contentsUri = Uri.parse(
          prerelease
              ? UpdateConfig.prereleaseContentsApiUrl
              : UpdateConfig.stableContentsApiUrl,
        );
        final String expectedName = prerelease
            ? UpdateConfig.prereleaseRawManifestName
            : UpdateConfig.manifestAssetName;
        try {
          final http.Response response = await _getBytes(
            contentsUri,
            headers: _apiHeaders(),
            allowedHosts: UpdateConfig.allowedApiHosts,
            maxBytes: UpdateConfig.maxManifestBytes,
            timeout: _manifestTimeout,
            stage: 'API 清单兜底',
          );
          if (response.statusCode != 200) {
            manifestFailures.add(
              _ChannelFailure(
                'API 清单兜底',
                _codeForStatus(response.statusCode),
                _httpMessage('API 清单兜底', response.statusCode),
              ),
            );
          } else {
            final List<int> bytes = _decodeContents(
              utf8.decode(response.bodyBytes),
              expectedName: expectedName,
            );
            if (_assetDigestMismatch(release, bytes)) {
              // 兜底通道内容对不上 Release 摘要：只当作这一路失败，
              // 让备用 Raw 通道还有机会，不会误判成「已经成功」。
              manifestFailures.add(
                const _ChannelFailure(
                  'API 清单兜底',
                  UpdateFailureCode.manifestDigestMismatch,
                  '更新清单与 Release 资产摘要不一致，已拒绝。',
                ),
              );
            } else {
              manifestBytes = bytes;
              source = UpdateManifestSource.apiContents;
            }
          }
        } on FormatException catch (_) {
          manifestFailures.add(
            const _ChannelFailure(
              'API 清单兜底',
              UpdateFailureCode.malformedManifest,
              'API 清单兜底返回的内容无法解析。',
            ),
          );
        } on _StageException catch (e) {
          _hardRejectIfUntrusted(e.failure);
          manifestFailures.add(e.failure);
        }
      }
    }

    // ── B：Raw 备用通道（只在 API 主通道没拿到清单时才用） ──────
    _ChannelFailure? rawFailure;
    bool rawNotFound = false;
    if (manifestBytes == null) {
      final Uri rawUri = Uri.parse(
        prerelease
            ? UpdateConfig.prereleaseManifestUrl
            : UpdateConfig.stableManifestUrl,
      );
      if (!_isTrusted(rawUri, UpdateConfig.allowedManifestHosts) ||
          rawUri.host != 'raw.githubusercontent.com') {
        throw const _RejectException(
          UpdateCheckStatus.invalidManifest,
          UpdateFailureCode.untrustedUrl,
          '更新地址不在受信任的范围内，已拒绝。',
        );
      }
      try {
        final http.Response response = await _getBytes(
          rawUri,
          headers: _assetHeaders(),
          allowedHosts: UpdateConfig.allowedManifestHosts,
          maxBytes: UpdateConfig.maxManifestBytes,
          timeout: _manifestTimeout,
          stage: '备用 Raw 清单',
        );
        if (response.statusCode == 404) {
          rawNotFound = true;
          rawFailure = _ChannelFailure(
            '备用 Raw 清单',
            UpdateFailureCode.httpStatus,
            _httpMessage('备用 Raw 清单', 404),
          );
        } else if (response.statusCode != 200) {
          rawFailure = _ChannelFailure(
            '备用 Raw 清单',
            _codeForStatus(response.statusCode),
            _httpMessage('备用 Raw 清单', response.statusCode),
          );
        } else {
          manifestBytes = response.bodyBytes;
          source = UpdateManifestSource.rawFallback;
          diagnostics.add('GitHub API 主通道不可用，已切换到备用 Raw 清单通道。');
        }
      } on _StageException catch (e) {
        _hardRejectIfUntrusted(e.failure);
        rawFailure = e.failure;
      }
    }

    for (final _ChannelFailure failure in manifestFailures) {
      diagnostics.add(failure.message);
    }
    if (rawFailure != null) diagnostics.add(rawFailure.message);

    // 两边都明确返回 404：仓库确实还没有任何正式稳定版，
    // 这不是网络故障，按「暂无可用版本」处理。其它失败一律报网络错误，
    // 绝不把网络失败误报成「当前已是最新版本」。
    if (manifestBytes == null) {
      if (apiNotFound && rawNotFound) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          checkedAt: checkedAt,
          message: '公开发行仓库暂时没有可用的稳定版本。',
          diagnostics: diagnostics,
        );
      }
      return _doubleFailure(
        checkedAt: checkedAt,
        apiFailure: apiFailure,
        manifestFailures: manifestFailures,
        rawFailure: rawFailure,
        diagnostics: diagnostics,
      );
    }

    // ── 清单格式 ────────────────────────────────────────────
    final UpdateManifest manifest;
    try {
      final Object? decoded = jsonDecode(utf8.decode(manifestBytes));
      manifest = UpdateManifest.parse(decoded, allowPrerelease: prerelease);
    } on UpdateManifestException catch (e) {
      throw _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.malformedManifest,
        e.summary,
      );
    } catch (_) {
      throw const _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.malformedManifest,
        '更新清单格式不正确。',
      );
    }

    // ── 清单与 Release 元数据交叉校验 ─────────────────────────
    if (release != null) _crossCheck(release, manifest);

    // ── 缓存（仅稳定通道、ETag 存在时） ───────────────────────
    if (!prerelease &&
        !fromCache &&
        etag != null &&
        etag.isNotEmpty &&
        rawReleaseJson != null &&
        source != UpdateManifestSource.rawFallback) {
      await _writeCache(
        CachedReleaseCheck(
          etag: etag,
          channel: channel,
          tagName: release!.tagName,
          releaseJson: rawReleaseJson,
          manifestJson: utf8.decode(manifestBytes),
        ),
      );
    }

    // ── 设备与版本判定 ──────────────────────────────────────
    if (deviceSdkInt > 0 && manifest.minSdkVersion > deviceSdkInt) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.deviceIncompatible,
        checkedAt: checkedAt,
        manifest: manifest,
        message:
            '该版本要求 Android API ${manifest.minSdkVersion} 及以上，当前设备为 API $deviceSdkInt。',
        source: source,
        diagnostics: diagnostics,
        releaseTag: release?.tagName,
      );
    }
    if (manifest.versionCode > currentVersionCode) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.updateAvailable,
        checkedAt: checkedAt,
        manifest: manifest,
        source: source,
        diagnostics: diagnostics,
        releaseTag: release?.tagName,
      );
    }
    if (manifest.versionCode == currentVersionCode) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.upToDate,
        checkedAt: checkedAt,
        manifest: manifest,
        source: source,
        diagnostics: diagnostics,
        releaseTag: release?.tagName,
      );
    }
    return UpdateCheckResult(
      status: UpdateCheckStatus.newerThanChannel,
      checkedAt: checkedAt,
      manifest: manifest,
      source: source,
      diagnostics: diagnostics,
      releaseTag: release?.tagName,
    );
  }

  /// 下载并校验安装包。返回的 [VerifiedApk] 已经过体积、SHA-256、包名、
  /// versionCode 与签名指纹五项校验，可以直接交给安装程序。
  Future<VerifiedApk> downloadAndVerify({
    required UpdateManifest manifest,
    required int currentVersionCode,
    required InstalledAppInfo installed,
    void Function(DownloadProgress progress)? onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    if (manifest.versionCode <= currentVersionCode) {
      throw UpdateException(
        UpdateFailureCode.downgrade,
        detail: '清单 ${manifest.versionCode} ≤ 本机 $currentVersionCode',
      );
    }
    final Uri? uri = Uri.tryParse(manifest.apkDownloadUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        !UpdateConfig.allowedApkHosts.contains(uri.host) ||
        !manifest.apkDownloadUrl.startsWith(UpdateConfig.apkUrlPrefix)) {
      throw UpdateException(UpdateFailureCode.untrustedUrl);
    }
    // 清单声明的证书必须先等于 App 钉扎的正式证书；
    // 不等于就不必浪费 50MB 流量下载一个注定装不上的包。
    if (manifest.signingCertificateSha256 !=
        UpdateConfig.pinnedSigningCertificateSha256) {
      throw UpdateException(
        UpdateFailureCode.signatureMismatch,
        detail: '清单声明的证书与 App 钉扎值不一致',
      );
    }

    final Directory dir = await _resolveDownloadDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final String finalPath = '${dir.path}/${manifest.apkAssetName}';
    final File partFile = File('$finalPath.part');
    await _cleanup(partFile);
    await _cleanup(File(finalPath));

    http.StreamedResponse response;
    try {
      response = await _openTrusted(
        uri,
        headers: const <String, String>{
          'User-Agent': UpdateConfig.userAgent,
          'Accept': 'application/octet-stream',
        },
        allowedHosts: UpdateConfig.allowedApkHosts,
        timeout: _downloadTimeout,
        stage: 'APK 下载',
      );
    } on _StageException catch (e) {
      if (e.failure.code == UpdateFailureCode.untrustedUrl) {
        throw UpdateException(UpdateFailureCode.untrustedUrl,
            detail: e.failure.message);
      }
      throw UpdateException(
        UpdateFailureCode.apkDownloadFailed,
        detail: '${e.failure.stage}: ${e.failure.message}',
      );
    }

    if (response.statusCode != 200) {
      throw UpdateException(
        UpdateFailureCode.httpStatus,
        detail: 'HTTP ${response.statusCode}',
      );
    }
    // GitHub 的 Release 资产会返回准确的 content-length；与清单不一致
    // 就不必浪费带宽下载完再失败。
    final int? declaredLength = response.contentLength;
    if (declaredLength != null && declaredLength != manifest.apkSize) {
      throw UpdateException(
        UpdateFailureCode.downloadSizeMismatch,
        detail: '服务器 $declaredLength 字节，清单 ${manifest.apkSize} 字节',
      );
    }

    final _DigestSink digestSink = _DigestSink();
    final ByteConversionSink hasher = sha256.startChunkedConversion(digestSink);
    final IOSink sink = partFile.openWrite();
    int received = 0;
    bool cancelled = false;
    try {
      await for (final List<int> chunk in response.stream.timeout(
        _downloadTimeout,
      )) {
        if (cancelToken != null && cancelToken.isCancelled) {
          cancelled = true;
          break;
        }
        received += chunk.length;
        if (received > manifest.apkSize) {
          // 服务器给的数据比清单声明还多：立即中断，避免写爆磁盘。
          throw UpdateException(
            UpdateFailureCode.downloadSizeMismatch,
            detail: '已收到 $received 字节，超过清单 ${manifest.apkSize} 字节',
          );
        }
        hasher.add(chunk);
        sink.add(chunk);
        onProgress?.call(
          DownloadProgress(received: received, total: manifest.apkSize),
        );
      }
    } on TimeoutException {
      await _abort(sink, partFile);
      throw UpdateException(UpdateFailureCode.apkDownloadFailed,
          detail: UpdateFailureCode.timeout.userMessage);
    } on SocketException {
      await _abort(sink, partFile);
      throw UpdateException(UpdateFailureCode.apkDownloadFailed,
          detail: UpdateFailureCode.network.userMessage);
    } on http.ClientException {
      await _abort(sink, partFile);
      throw UpdateException(UpdateFailureCode.apkDownloadFailed);
    } catch (e) {
      await _abort(sink, partFile);
      if (e is UpdateException) rethrow;
      throw UpdateException(UpdateFailureCode.apkDownloadFailed, detail: '$e');
    }

    try {
      await sink.flush();
      await sink.close();
    } on FileSystemException catch (e) {
      await _cleanup(partFile);
      throw UpdateException(UpdateFailureCode.storage, detail: e.message);
    }

    if (cancelled) {
      await _cleanup(partFile);
      throw UpdateException(UpdateFailureCode.cancelled);
    }

    if (received != manifest.apkSize) {
      await _cleanup(partFile);
      throw UpdateException(
        UpdateFailureCode.downloadSizeMismatch,
        detail: '收到 $received 字节，清单 ${manifest.apkSize} 字节',
      );
    }

    hasher.close();
    final String actualSha = digestSink.value?.toString() ?? '';
    if (actualSha != manifest.sha256) {
      await _cleanup(partFile);
      throw UpdateException(
        UpdateFailureCode.checksumMismatch,
        detail: '实际 $actualSha',
      );
    }

    // SHA-256 只证明「文件与清单一致」，不证明「是谁发布的」。
    // 发布者身份必须由签名证书独立校验，因此这里强制走系统解析器。
    final ApkInspection inspection;
    try {
      inspection = await _inspect(partFile.path);
    } on UpdateException {
      // 解析失败同样要把半成品删掉，否则坏包会一直占着缓存目录。
      await _cleanup(partFile);
      rethrow;
    }
    if (inspection.packageName != UpdateConfig.packageName) {
      await _cleanup(partFile);
      throw UpdateException(
        UpdateFailureCode.packageMismatch,
        detail: inspection.packageName,
      );
    }
    if (inspection.versionCode != manifest.versionCode) {
      await _cleanup(partFile);
      throw UpdateException(
        UpdateFailureCode.versionCodeMismatch,
        detail: 'APK ${inspection.versionCode}，清单 ${manifest.versionCode}',
      );
    }
    if (inspection.signingCertificateSha256 !=
        manifest.signingCertificateSha256) {
      await _cleanup(partFile);
      throw UpdateException(
        UpdateFailureCode.signatureMismatch,
        detail: 'APK 签名与清单声明不一致',
      );
    }
    // 与「本机已安装应用」的签名比较：不一样就必然装不上（Android 会
    // 报 INSTALL_FAILED_UPDATE_INCOMPATIBLE），提早在下载后拒绝更清楚。
    final String installedCert = installed.signingCertificateSha256;
    if (installedCert.isNotEmpty &&
        inspection.signingCertificateSha256 != installedCert) {
      // 先判断是不是「历史 debug 证书 → 正式证书」的迁移场景：
      // 这种情况不是出错，而是必须换一条路走，所以给专门的提示。
      if (UpdateConfig.requiresSignatureMigration(
        installedFingerprint: installedCert,
        targetFingerprint: inspection.signingCertificateSha256,
      )) {
        await _cleanup(partFile);
        throw UpdateException(UpdateFailureCode.signatureMigrationRequired);
      }
      await _cleanup(partFile);
      throw UpdateException(
        UpdateFailureCode.signatureMismatch,
        detail: '与当前安装版本签名不同，无法覆盖安装',
      );
    }
    const String pinned = UpdateConfig.pinnedSigningCertificateSha256;
    if (pinned.isNotEmpty && inspection.signingCertificateSha256 != pinned) {
      await _cleanup(partFile);
      throw UpdateException(
        UpdateFailureCode.signatureMismatch,
        detail: '与固定证书指纹不一致',
      );
    }

    final File done = await partFile.rename(finalPath);
    return VerifiedApk(
      path: done.path,
      manifest: manifest,
      sha256: actualSha,
      signingCertificateSha256: inspection.signingCertificateSha256,
    );
  }

  // ── 网络层 ────────────────────────────────────────────────

  // 必须是可变 map：ETag 命中时还要追加 If-None-Match。
  Map<String, String> _apiHeaders() => <String, String>{
    'User-Agent': UpdateConfig.userAgent,
    'Accept': UpdateConfig.githubAccept,
    'X-GitHub-Api-Version': UpdateConfig.githubApiVersion,
  };

  Map<String, String> _assetHeaders() => <String, String>{
    'User-Agent': UpdateConfig.userAgent,
    'Accept': 'application/json',
    'Cache-Control': 'no-cache',
  };

  /// 手动跟随重定向：每一跳都重新校验 HTTPS + 主机白名单。
  /// 不依赖 http 包的自动跟随（自动跟随会把最终地址藏起来，
  /// 无法证明没有跳到第三方域名）。
  Future<http.StreamedResponse> _openTrusted(
    Uri uri, {
    required Map<String, String> headers,
    required Set<String> allowedHosts,
    required Duration timeout,
    required String stage,
  }) async {
    Uri current = uri;
    for (int hop = 0; hop <= UpdateConfig.maxRedirects; hop++) {
      if (!_isTrusted(current, allowedHosts)) {
        throw _StageException(
          _ChannelFailure(
            stage,
            UpdateFailureCode.untrustedUrl,
            '${UpdateFailureCode.untrustedUrl.userMessage}（$current）',
          ),
        );
      }
      final http.Request request = http.Request('GET', current)
        ..followRedirects = false
        ..maxRedirects = 0
        ..headers.addAll(headers);
      late http.StreamedResponse streamed;
      try {
        streamed = await _client.send(request).timeout(timeout);
      } on TimeoutException {
        throw _StageException(
          _ChannelFailure(stage, UpdateFailureCode.timeout,
              UpdateFailureCode.timeout.userMessage),
        );
      } on SocketException {
        throw _StageException(
          _ChannelFailure(stage, UpdateFailureCode.network,
              UpdateFailureCode.network.userMessage),
        );
      } on http.ClientException catch (e) {
        throw _StageException(
          _ChannelFailure(stage, UpdateFailureCode.network,
              '${UpdateFailureCode.network.userMessage}（$e）'),
        );
      } catch (e) {
        throw _StageException(
          _ChannelFailure(stage, UpdateFailureCode.network,
              '${UpdateFailureCode.network.userMessage}（$e）'),
        );
      }

      if (_isRedirectStatus(streamed.statusCode)) {
        final String? location = streamed.headers['location'];
        try {
          await streamed.stream.drain<void>();
        } catch (_) {
          // 重定向响应体读不动不影响继续，连接会由客户端回收。
        }
        if (location == null ||
            location.isEmpty ||
            hop == UpdateConfig.maxRedirects) {
          throw _StageException(
            _ChannelFailure(
              stage,
              UpdateFailureCode.httpStatus,
              '${UpdateFailureCode.httpStatus.userMessage}'
              '（HTTP ${streamed.statusCode} 重定向无法处理）',
            ),
          );
        }
        final Uri? next = Uri.tryParse(location);
        if (next == null) {
          throw _StageException(
            _ChannelFailure(
              stage,
              UpdateFailureCode.httpStatus,
              '${UpdateFailureCode.httpStatus.userMessage}（Location 无法解析）',
            ),
          );
        }
        current = current.resolveUri(next);
        continue;
      }
      return streamed;
    }
    throw _StageException(
      _ChannelFailure(
        stage,
        UpdateFailureCode.httpStatus,
        '${UpdateFailureCode.httpStatus.userMessage}（重定向次数过多）',
      ),
    );
  }

  /// 取一份小响应（Release JSON / 清单 JSON），带体积上限与读取超时。
  Future<http.Response> _getBytes(
    Uri uri, {
    required Map<String, String> headers,
    required Set<String> allowedHosts,
    required int maxBytes,
    required Duration timeout,
    required String stage,
  }) async {
    final http.StreamedResponse streamed = await _openTrusted(
      uri,
      headers: headers,
      allowedHosts: allowedHosts,
      timeout: timeout,
      stage: stage,
    );
    try {
      // 只在这里对「整份小响应」做一次 Future 超时：与旧实现一致，
      // 也避免在 testWidgets 的 FakeAsync 里给每个流事件挂定时器。
      // 清单 / Release JSON 都是几 KB，读进内存是安全的。
      final http.Response response =
          await http.Response.fromStream(streamed).timeout(timeout);
      if (response.bodyBytes.length > maxBytes) {
        throw _StageException(
          _ChannelFailure(
            stage,
            UpdateFailureCode.httpStatus,
            '${UpdateFailureCode.httpStatus.userMessage}'
            '（响应超过 $maxBytes 字节）',
          ),
        );
      }
      return response;
    } on _StageException {
      rethrow;
    } on TimeoutException {
      throw _StageException(
        _ChannelFailure(stage, UpdateFailureCode.timeout,
            UpdateFailureCode.timeout.userMessage),
      );
    } on SocketException {
      throw _StageException(
        _ChannelFailure(stage, UpdateFailureCode.network,
            UpdateFailureCode.network.userMessage),
      );
    } on http.ClientException catch (e) {
      throw _StageException(
        _ChannelFailure(stage, UpdateFailureCode.network,
            '${UpdateFailureCode.network.userMessage}（$e）'),
      );
    } catch (e) {
      throw _StageException(
        _ChannelFailure(stage, UpdateFailureCode.network,
            '${UpdateFailureCode.network.userMessage}（$e）'),
      );
    }
  }

  // ── 校验辅助 ──────────────────────────────────────────────

  /// contents 端点返回 `{content: base64, encoding: "base64", ...}`。
  List<int> _decodeContents(
    String body, {
    required String expectedName,
  }) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map) throw const FormatException('not an object');
    final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
    if (map['encoding'] != 'base64' ||
        map['type'] != 'file' ||
        map['name'] != expectedName ||
        map['path'] != expectedName ||
        map['content'] is! String ||
        !_asString(map['url']).startsWith(
          '${UpdateConfig.repoApiPrefix}/contents/',
        )) {
      throw const FormatException('unexpected contents payload');
    }
    final String compact = (map['content'] as String)
        .replaceAll(RegExp(r'\s'), '');
    return base64.decode(compact);
  }

  /// Release 资产自带的 `sha256:<digest>` 是 GitHub 对上传文件算的摘要。
  /// 用它校验清单原文，能挡住「资产被换掉但 Release 元数据还是旧的」。
  bool _assetDigestMismatch(GitHubRelease release, List<int> bytes) {
    final String? expected = release.manifestAsset.digest;
    if (expected == null) return false;
    final String? expectedSize = release.manifestAsset.size == null
        ? null
        : '${release.manifestAsset.size}';
    if (expectedSize != null && int.tryParse(expectedSize) != bytes.length) {
      return true;
    }
    return sha256.convert(bytes).toString() != expected;
  }

  void _verifyAssetDigest(GitHubRelease release, List<int> bytes) {
    if (_assetDigestMismatch(release, bytes)) {
      throw const _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.manifestDigestMismatch,
        '更新清单与 Release 资产摘要不一致，已拒绝。',
      );
    }
  }

  /// 清单与 Release 必须逐项对得上，防止「旧清单配新 APK」或
  /// 「清单里的下载地址指向同一仓库的另一个 Tag」。
  void _crossCheck(GitHubRelease release, UpdateManifest manifest) {
    UpdateFailureCode code = UpdateFailureCode.releaseMetadataInvalid;
    String? detail;

    if (manifest.tagName != release.tagName) {
      detail = '清单 tagName ${manifest.tagName} != Release ${release.tagName}';
    } else if ('v${manifest.versionName}' != release.tagName) {
      detail = 'versionName 与 Release Tag 不一致';
    } else if (manifest.draft) {
      detail = '清单标记为 Draft';
    } else if (manifest.prerelease != release.prerelease) {
      detail = '清单与 Release 的预发布标记不一致';
    } else if (manifest.signingCertificateSha256 !=
        UpdateConfig.pinnedSigningCertificateSha256) {
      code = UpdateFailureCode.manifestSigningCertificateMismatch;
      detail = '清单签名证书与 App 钉扎值不一致';
    } else {
      final String expectedApkUrl =
          '${UpdateConfig.releaseAssetUrlPrefix}${release.tagName}/${manifest.apkAssetName}';
      if (manifest.apkDownloadUrl != expectedApkUrl) {
        detail = 'apkDownloadUrl 与 Release Tag 不一致';
      } else if (manifest.releaseNotesUrl !=
          '${UpdateConfig.releaseNotesUrlPrefix}${release.tagName}') {
        detail = 'releaseNotesUrl 与 Release Tag 不一致';
      }
    }
    if (detail != null) {
      throw _RejectException(
        UpdateCheckStatus.invalidManifest,
        code,
        '${code.userMessage}（$detail）',
      );
    }

    final ReleaseAsset? apkAsset = release.assetNamed(manifest.apkAssetName);
    if (apkAsset == null ||
        apkAsset.browserDownloadUrl != manifest.apkDownloadUrl ||
        (apkAsset.state != null && apkAsset.state != 'uploaded')) {
      throw const _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.releaseAssetMismatch,
        'Release 里的 APK 资产与清单不一致，已拒绝。',
      );
    }
    if (apkAsset.digest != null && apkAsset.digest != manifest.sha256) {
      throw const _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.releaseAssetMismatch,
        'Release 里的 APK 资产摘要与清单 sha256 不一致，已拒绝。',
      );
    }
    if (apkAsset.size != null && apkAsset.size != manifest.apkSize) {
      throw const _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.releaseAssetMismatch,
        'Release 里的 APK 资产体积与清单 apkSize 不一致，已拒绝。',
      );
    }
  }

  UpdateCheckResult _doubleFailure({
    required DateTime checkedAt,
    required _ChannelFailure? apiFailure,
    required List<_ChannelFailure> manifestFailures,
    required _ChannelFailure? rawFailure,
    required List<String> diagnostics,
  }) {
    final List<_ChannelFailure> all = <_ChannelFailure>[
      if (apiFailure != null) apiFailure,
      ...manifestFailures,
      if (rawFailure != null) rawFailure,
    ];
    final String message;
    if (all.isNotEmpty && all.every((_ChannelFailure f) => f.isTimeout)) {
      message = UpdateFailureCode.timeout.userMessage;
    } else if (all.isNotEmpty &&
        all.every((_ChannelFailure f) => f.isConnection)) {
      message = UpdateFailureCode.network.userMessage;
    } else {
      message = all.map((_ChannelFailure f) => f.message).join('；');
    }
    final UpdateFailureCode code = apiFailure != null
        ? (apiFailure.code == UpdateFailureCode.githubApiRateLimited
            ? UpdateFailureCode.githubApiRateLimited
            : UpdateFailureCode.githubApiFailed)
        : UpdateFailureCode.manifestDownloadFailed;
    return UpdateCheckResult(
      status: UpdateCheckStatus.networkError,
      checkedAt: checkedAt,
      message: message,
      failureCode: code,
      diagnostics: diagnostics,
    );
  }

  /// 地址/重定向越界属于安全违规，绝不允许「换一条通道再试一次」把错误冲掉。
  static void _hardRejectIfUntrusted(_ChannelFailure failure) {
    if (failure.code == UpdateFailureCode.untrustedUrl) {
      throw _RejectException(
        UpdateCheckStatus.invalidManifest,
        UpdateFailureCode.untrustedUrl,
        failure.message,
      );
    }
  }

  String _httpMessage(String stage, int status) =>
      '$stage 请求失败：${UpdateFailureCode.httpStatus.userMessage}（HTTP $status）';

  UpdateFailureCode _codeForStatus(int status) =>
      status == 403 || status == 429
          ? UpdateFailureCode.githubApiRateLimited
          : UpdateFailureCode.httpStatus;

  Future<CachedReleaseCheck?> _readCache() async {
    try {
      return await _cache.read();
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(CachedReleaseCheck value) async {
    try {
      await _cache.write(value);
    } catch (_) {
      // 缓存失败不影响检查结果。
    }
  }

  Future<void> _clearCache() async {
    try {
      await _cache.clear();
    } catch (_) {
      // 同上。
    }
  }

  static bool _isTrusted(Uri uri, Set<String> hosts) =>
      uri.scheme == 'https' && hosts.contains(uri.host);

  static bool _isRedirectStatus(int code) =>
      code == 301 || code == 302 || code == 303 || code == 307 || code == 308;

  static String _asString(Object? value) => value is String ? value.trim() : '';

  Future<ApkInspection> _inspect(String path) async {
    try {
      return await _bridge.inspectApk(path);
    } on ApkBridgeException catch (e) {
      throw UpdateException(
        e.code == 'unsupported'
            ? UpdateFailureCode.unsupported
            : UpdateFailureCode.invalidApk,
        detail: e.message,
      );
    }
  }

  Future<Directory> _resolveDownloadDirectory() async {
    if (_downloadDirectory != null) return _downloadDirectory;
    final String fromNative = await _bridge.updatesDirectory();
    if (fromNative.isNotEmpty) return Directory(fromNative);
    return Directory.systemTemp.createTemp('mind_council_update_');
  }

  Future<void> _abort(IOSink sink, File partFile) async {
    try {
      await sink.close();
    } catch (_) {
      // 关闭失败不影响后续删除。
    }
    await _cleanup(partFile);
  }

  Future<void> _cleanup(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 清理失败不应该覆盖真正的错误原因。
    }
  }
}

/// 把 `Hash.startChunkedConversion` 的最后一块 digest 收集回来。
class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
