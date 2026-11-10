import 'package:mind_council/core/update_config.dart';

/// 清单校验问题码。每个码对应一条可测试的具体规则，便于在 UI 上给出
/// 「为什么拒绝这次更新」，而不是笼统的「更新失败」。
enum UpdateManifestIssueCode {
  notAnObject('清单不是 JSON 对象'),
  schemaVersionInvalid('schemaVersion 缺失或类型错误'),
  schemaVersionUnsupported('schemaVersion 不受支持'),
  appNameInvalid('appName 缺失'),
  packageNameMismatch('packageName 与本 App 不一致'),
  versionNameInvalid('versionName 不是 x.y.z 形式'),
  versionCodeInvalid('versionCode 不是正整数'),
  tagNameInvalid('tagName 不是 vX.Y.Z 形式'),
  tagMismatch('tagName 与 versionName 不一致'),
  releaseNameInvalid('releaseName 缺失'),
  publishedAtInvalid('publishedAt 不是合法时间'),
  apkAssetNameInvalid('apkAssetName 命名不符合约定'),
  apkDownloadUrlNotHttps('apkDownloadUrl 不是 HTTPS'),
  apkDownloadUrlUntrustedHost('apkDownloadUrl 主机不在白名单'),
  apkDownloadUrlWrongRepo('apkDownloadUrl 不在本发行仓库'),
  apkDownloadUrlAssetMismatch('apkDownloadUrl 与 apkAssetName 不一致'),
  apkSizeInvalid('apkSize 超出合理范围'),
  sha256Invalid('sha256 不是 64 位十六进制'),
  signingCertificateInvalid('signingCertificateSha256 不是 64 位十六进制'),
  minSdkVersionInvalid('minSdkVersion 缺失或非法'),
  releaseNotesUrlInvalid('releaseNotesUrl 不在本发行仓库'),
  releaseNotesMissing('releaseNotes 缺失'),
  draftNotAllowed('清单标记为 Draft，拒绝使用'),
  prereleaseNotAllowed('清单标记为 Pre-release，稳定通道拒绝使用');

  const UpdateManifestIssueCode(this.message);

  final String message;
}

/// 一条具体的校验失败。
class UpdateManifestIssue {
  const UpdateManifestIssue(this.code, {this.field, this.detail});

  final UpdateManifestIssueCode code;
  final String? field;
  final String? detail;

  String get message => detail == null ? code.message : '${code.message}（$detail）';

  @override
  String toString() =>
      'UpdateManifestIssue(${code.name}${field == null ? '' : ', $field'})';
}

/// 清单不合法时抛出，携带全部问题而不是只报第一条。
class UpdateManifestException implements Exception {
  UpdateManifestException(this.issues);

  final List<UpdateManifestIssue> issues;

  String get summary => issues.map((UpdateManifestIssue i) => i.message).join('；');

  @override
  String toString() => 'UpdateManifestException: $summary';
}

final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');
final RegExp _versionName = RegExp(r'^\d+\.\d+\.\d+$');
final RegExp _tagName = RegExp(r'^v\d+\.\d+\.\d+$');
final RegExp _apkAssetName = RegExp(r'^MindCouncil-v\d+\.\d+\.\d+\.apk$');

/// 归一到「64 位小写十六进制」，兼容 `AA:BB:...` 与大小写混写。
String? normalizeSha256(String? raw) {
  if (raw == null) return null;
  final compact = raw.trim().replaceAll(':', '').replaceAll(' ', '').toLowerCase();
  if (!_hex64.hasMatch(compact)) return null;
  return compact;
}

/// `GitHub Release Asset API` 返回的 digest 形如 `sha256:abcd...`。
String? normalizeDigest(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.toLowerCase().startsWith('sha256:')) {
    value = value.substring('sha256:'.length);
  }
  return normalizeSha256(value);
}

/// 发行清单：`update-manifest.json` 的强类型表示。
///
/// 只有 [parse] 通过全部校验的实例才会被更新服务使用；任何一个字段可疑
/// 都直接拒绝整份清单，而不是「跳过校验继续装」。
class UpdateManifest {
  const UpdateManifest({
    required this.schemaVersion,
    required this.appName,
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.tagName,
    required this.releaseName,
    required this.publishedAt,
    required this.apkAssetName,
    required this.apkDownloadUrl,
    required this.apkSize,
    required this.sha256,
    required this.signingCertificateSha256,
    required this.minSdkVersion,
    required this.releaseNotesUrl,
    required this.releaseNotes,
    required this.draft,
    required this.prerelease,
  });

  final int schemaVersion;
  final String appName;
  final String packageName;
  final String versionName;
  final int versionCode;
  final String tagName;
  final String releaseName;
  final DateTime publishedAt;
  final String apkAssetName;
  final String apkDownloadUrl;
  final int apkSize;
  final String sha256;
  final String signingCertificateSha256;
  final int minSdkVersion;
  final String releaseNotesUrl;
  final String releaseNotes;
  final bool draft;
  final bool prerelease;

  /// 供 UI 显示的体积文案。
  String get apkSizeLabel {
    final double mb = apkSize / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  String get versionLabel => 'v$versionName ($versionCode)';

  /// 严格解析：任一字段不合法都抛 [UpdateManifestException]。
  ///
  /// [allowPrerelease] 为 false 时，清单里 `prerelease: true` 视为非法——
  /// 稳定通道不允许预发布混入。
  static UpdateManifest parse(
    Object? json, {
    bool allowPrerelease = false,
    String? expectedPackageName,
  }) {
    if (json is! Map) {
      throw UpdateManifestException(<UpdateManifestIssue>[
        const UpdateManifestIssue(UpdateManifestIssueCode.notAnObject),
      ]);
    }
    final Map<String, dynamic> map = Map<String, dynamic>.from(json);
    final List<UpdateManifestIssue> issues = <UpdateManifestIssue>[];

    void add(UpdateManifestIssueCode code, String field, [String? detail]) {
      issues.add(UpdateManifestIssue(code, field: field, detail: detail));
    }

    final int? schemaVersion = _asInt(map['schemaVersion']);
    if (schemaVersion == null) {
      add(UpdateManifestIssueCode.schemaVersionInvalid, 'schemaVersion');
    } else if (schemaVersion != UpdateConfig.supportedManifestSchemaVersion) {
      add(
        UpdateManifestIssueCode.schemaVersionUnsupported,
        'schemaVersion',
        '$schemaVersion',
      );
    }

    final String appName = _asString(map['appName']);
    if (appName.isEmpty) add(UpdateManifestIssueCode.appNameInvalid, 'appName');

    final String packageName = _asString(map['packageName']);
    final String expectedPackage =
        expectedPackageName ?? UpdateConfig.packageName;
    if (packageName != expectedPackage) {
      add(
        UpdateManifestIssueCode.packageNameMismatch,
        'packageName',
        packageName.isEmpty ? '缺失' : packageName,
      );
    }

    final String versionName = _asString(map['versionName']);
    if (!_versionName.hasMatch(versionName)) {
      add(UpdateManifestIssueCode.versionNameInvalid, 'versionName', versionName);
    }

    final int? versionCode = _asInt(map['versionCode']);
    if (versionCode == null || versionCode <= 0) {
      add(UpdateManifestIssueCode.versionCodeInvalid, 'versionCode');
    }

    final String tagName = _asString(map['tagName']);
    if (!_tagName.hasMatch(tagName)) {
      add(UpdateManifestIssueCode.tagNameInvalid, 'tagName', tagName);
    } else if (_versionName.hasMatch(versionName) && tagName != 'v$versionName') {
      // Tag 与版本号不一致会让用户下载到「名字对不上」的包，直接拒绝。
      add(
        UpdateManifestIssueCode.tagMismatch,
        'tagName',
        '$tagName != v$versionName',
      );
    }

    final String releaseName = _asString(map['releaseName']);
    if (releaseName.isEmpty) {
      add(UpdateManifestIssueCode.releaseNameInvalid, 'releaseName');
    }

    final DateTime? publishedAt = DateTime.tryParse(
      _asString(map['publishedAt']),
    );
    if (publishedAt == null) {
      add(UpdateManifestIssueCode.publishedAtInvalid, 'publishedAt');
    }

    final String apkAssetName = _asString(map['apkAssetName']);
    if (!_apkAssetName.hasMatch(apkAssetName)) {
      add(UpdateManifestIssueCode.apkAssetNameInvalid, 'apkAssetName', apkAssetName);
    } else if (_versionName.hasMatch(versionName) &&
        apkAssetName != 'MindCouncil-v$versionName.apk') {
      add(
        UpdateManifestIssueCode.apkAssetNameInvalid,
        'apkAssetName',
        '与 versionName 不一致',
      );
    }

    // 下载地址：必须 HTTPS、必须白名单主机、必须本仓库 Release 路径、
    // 且文件名必须等于 apkAssetName。四道都过才接受。
    final String apkDownloadUrl = _asString(map['apkDownloadUrl']);
    final Uri? apkUri = Uri.tryParse(apkDownloadUrl);
    if (apkUri == null || apkUri.scheme != 'https') {
      add(UpdateManifestIssueCode.apkDownloadUrlNotHttps, 'apkDownloadUrl');
    } else {
      if (!UpdateConfig.allowedApkHosts.contains(apkUri.host)) {
        add(
          UpdateManifestIssueCode.apkDownloadUrlUntrustedHost,
          'apkDownloadUrl',
          apkUri.host,
        );
      }
      if (!apkDownloadUrl.startsWith(UpdateConfig.apkUrlPrefix)) {
        add(UpdateManifestIssueCode.apkDownloadUrlWrongRepo, 'apkDownloadUrl');
      }
      if (apkAssetName.isNotEmpty && apkUri.pathSegments.isNotEmpty) {
        final String lastSegment = apkUri.pathSegments.last;
        if (lastSegment != apkAssetName) {
          add(
            UpdateManifestIssueCode.apkDownloadUrlAssetMismatch,
            'apkDownloadUrl',
            lastSegment,
          );
        }
      }
    }

    final int? apkSize = _asInt(map['apkSize']);
    if (apkSize == null ||
        apkSize <= 0 ||
        apkSize > UpdateConfig.maxApkBytes) {
      add(UpdateManifestIssueCode.apkSizeInvalid, 'apkSize');
    }

    final String? sha256 = normalizeSha256(_asString(map['sha256']));
    if (sha256 == null) add(UpdateManifestIssueCode.sha256Invalid, 'sha256');

    final String? cert = normalizeSha256(
      _asString(map['signingCertificateSha256']),
    );
    if (cert == null) {
      add(UpdateManifestIssueCode.signingCertificateInvalid, 'signingCertificateSha256');
    }

    final int? minSdkVersion = _asInt(map['minSdkVersion']);
    if (minSdkVersion == null || minSdkVersion <= 0) {
      add(UpdateManifestIssueCode.minSdkVersionInvalid, 'minSdkVersion');
    }

    final String releaseNotesUrl = _asString(map['releaseNotesUrl']);
    if (!releaseNotesUrl.startsWith(UpdateConfig.releaseNotesUrlPrefix)) {
      add(UpdateManifestIssueCode.releaseNotesUrlInvalid, 'releaseNotesUrl');
    }

    final String releaseNotes = _asString(map['releaseNotes']);
    if (releaseNotes.isEmpty) {
      add(UpdateManifestIssueCode.releaseNotesMissing, 'releaseNotes');
    }

    final bool draft = map['draft'] == true;
    if (draft) add(UpdateManifestIssueCode.draftNotAllowed, 'draft');

    final bool prerelease = map['prerelease'] == true;
    if (prerelease && !allowPrerelease) {
      add(UpdateManifestIssueCode.prereleaseNotAllowed, 'prerelease');
    }

    if (issues.isNotEmpty) throw UpdateManifestException(issues);

    return UpdateManifest(
      schemaVersion: schemaVersion!,
      appName: appName,
      packageName: packageName,
      versionName: versionName,
      versionCode: versionCode!,
      tagName: tagName,
      releaseName: releaseName,
      publishedAt: publishedAt!,
      apkAssetName: apkAssetName,
      apkDownloadUrl: apkDownloadUrl,
      apkSize: apkSize!,
      sha256: sha256!,
      signingCertificateSha256: cert!,
      minSdkVersion: minSdkVersion!,
      releaseNotesUrl: releaseNotesUrl,
      releaseNotes: releaseNotes,
      draft: draft,
      prerelease: prerelease,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    'appName': appName,
    'packageName': packageName,
    'versionName': versionName,
    'versionCode': versionCode,
    'tagName': tagName,
    'releaseName': releaseName,
    'publishedAt': publishedAt.toIso8601String(),
    'apkAssetName': apkAssetName,
    'apkDownloadUrl': apkDownloadUrl,
    'apkSize': apkSize,
    'sha256': sha256,
    'signingCertificateSha256': signingCertificateSha256,
    'minSdkVersion': minSdkVersion,
    'releaseNotesUrl': releaseNotesUrl,
    'releaseNotes': releaseNotes,
    'draft': draft,
    'prerelease': prerelease,
  };

  static String _asString(Object? value) => value is String ? value.trim() : '';

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is double && value == value.roundToDouble()) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }
}
