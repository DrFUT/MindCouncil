import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/update_manifest.dart';
import 'package:mind_council/services/apk_bridge.dart';

/// 更新流程的失败原因。每个原因都有明确的用户可读文案，
/// 不存在「更新失败」这种无法行动的笼统提示。
enum UpdateFailureCode {
  network('网络不可用，无法连接更新服务器。'),
  timeout('连接更新服务器超时。'),
  httpStatus('更新服务器返回了异常状态。'),
  malformedManifest('更新清单格式不正确。'),
  untrustedUrl('更新地址不在受信任的范围内，已拒绝。'),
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

  /// 清单不合法：字段缺失、地址不可信、Draft、预发布混入稳定通道等。
  invalidManifest,

  /// 网络失败，不影响 App 现有功能。
  networkError,

  /// 设备的 Android 版本低于新版本要求。
  deviceIncompatible,

  /// 本机版本比公开稳定版更新（例如本地构建或预发布用户）。
  newerThanChannel,
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.status,
    required this.checkedAt,
    this.manifest,
    this.message = '',
  });

  final UpdateCheckStatus status;
  final DateTime checkedAt;
  final UpdateManifest? manifest;
  final String message;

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

/// 更新服务：检查清单 → 下载 → 逐层校验 → 交给安装桥接。
///
/// 校验顺序是刻意的：网络层 → 清单字段 → 体积 → SHA-256 → APK 元数据
/// → 签名指纹。任何一层失败都直接终止，绝不在校验未完成时继续安装。
class UpdateService {
  UpdateService({
    http.Client? client,
    ApkBridge? bridge,
    Directory? downloadDirectory,
    Duration? manifestTimeout,
    Duration? downloadTimeout,
  }) : _client = client ?? http.Client(),
       _bridge = bridge ?? MethodChannelApkBridge(),
       _downloadDirectory = downloadDirectory,
       _manifestTimeout = manifestTimeout ?? UpdateConfig.manifestTimeout,
       _downloadTimeout = downloadTimeout ?? UpdateConfig.downloadTimeout;

  final http.Client _client;
  final ApkBridge _bridge;
  final Directory? _downloadDirectory;
  final Duration _manifestTimeout;
  final Duration _downloadTimeout;

  ApkBridge get bridge => _bridge;

  void dispose() => _client.close();

  /// 检查更新。只认配置里的固定清单地址，不接受外部传入任意 URL。
  Future<UpdateCheckResult> checkForUpdate({
    required int currentVersionCode,
    required int deviceSdkInt,
    bool prerelease = false,
    DateTime? now,
  }) async {
    final DateTime checkedAt = now ?? DateTime.now();
    final Uri uri = Uri.parse(
      prerelease
          ? UpdateConfig.prereleaseManifestUrl
          : UpdateConfig.stableManifestUrl,
    );
    if (!_isTrustedManifestUri(uri)) {
      // 配置本身写错就属于代码问题，明确拒绝而不是静默请求。
      return UpdateCheckResult(
        status: UpdateCheckStatus.invalidManifest,
        checkedAt: checkedAt,
        message: UpdateFailureCode.untrustedUrl.userMessage,
      );
    }

    http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(_manifestTimeout);
    } on TimeoutException {
      return UpdateCheckResult(
        status: UpdateCheckStatus.networkError,
        checkedAt: checkedAt,
        message: UpdateFailureCode.timeout.userMessage,
      );
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.networkError,
        checkedAt: checkedAt,
        message: UpdateFailureCode.network.userMessage,
      );
    }

    if (response.statusCode == 404) {
      // 发行仓库还没有任何正式稳定版（例如刚建仓、或只有预发布）。
      // 这不是故障，不该在用户面前报错，按「暂无可用版本」处理。
      return UpdateCheckResult(
        status: UpdateCheckStatus.upToDate,
        checkedAt: checkedAt,
        message: '公开发行仓库暂时没有可用的稳定版本。',
      );
    }

    if (response.statusCode != 200) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.networkError,
        checkedAt: checkedAt,
        message: '${UpdateFailureCode.httpStatus.userMessage}（HTTP ${response.statusCode}）',
      );
    }

    UpdateManifest manifest;
    try {
      final Object? decoded = jsonDecode(utf8.decode(response.bodyBytes));
      manifest = UpdateManifest.parse(decoded, allowPrerelease: prerelease);
    } on UpdateManifestException catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.invalidManifest,
        checkedAt: checkedAt,
        message: e.summary,
      );
    } catch (e) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.invalidManifest,
        checkedAt: checkedAt,
        message: UpdateFailureCode.malformedManifest.userMessage,
      );
    }

    if (deviceSdkInt > 0 && manifest.minSdkVersion > deviceSdkInt) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.deviceIncompatible,
        checkedAt: checkedAt,
        manifest: manifest,
        message:
            '该版本要求 Android API ${manifest.minSdkVersion} 及以上，当前设备为 API $deviceSdkInt。',
      );
    }

    if (manifest.versionCode > currentVersionCode) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.updateAvailable,
        checkedAt: checkedAt,
        manifest: manifest,
      );
    }
    if (manifest.versionCode == currentVersionCode) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.upToDate,
        checkedAt: checkedAt,
        manifest: manifest,
      );
    }
    return UpdateCheckResult(
      status: UpdateCheckStatus.newerThanChannel,
      checkedAt: checkedAt,
      manifest: manifest,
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
      response = await _client
          .send(http.Request('GET', uri))
          .timeout(_downloadTimeout);
    } on TimeoutException {
      throw UpdateException(UpdateFailureCode.timeout);
    } on SocketException {
      throw UpdateException(UpdateFailureCode.network);
    } on http.ClientException {
      throw UpdateException(UpdateFailureCode.network);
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
      throw UpdateException(UpdateFailureCode.timeout);
    } on SocketException {
      await _abort(sink, partFile);
      throw UpdateException(UpdateFailureCode.network);
    } on http.ClientException {
      await _abort(sink, partFile);
      throw UpdateException(UpdateFailureCode.network);
    } catch (e) {
      await _abort(sink, partFile);
      if (e is UpdateException) rethrow;
      throw UpdateException(UpdateFailureCode.network, detail: '$e');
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

  static bool _isTrustedManifestUri(Uri uri) =>
      uri.scheme == 'https' &&
      UpdateConfig.allowedManifestHosts.contains(uri.host) &&
      uri.toString().startsWith('https://raw.githubusercontent.com/');
}

/// 把 `Hash.startChunkedConversion` 的最后一块 digest 收集回来。
class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
