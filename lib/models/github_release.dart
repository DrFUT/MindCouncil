import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/update_manifest.dart' show normalizeDigest;

/// GitHub Release 元数据的校验问题码。
///
/// 这一层是「发行仓库身份」校验：即使 DNS / HTTPS 都正常，只要 API 返回的
/// 不是本发行仓库的正式稳定版 Release，就不能拿它去下载任何东西。
enum ReleaseIssueCode {
  notAnObject('Release 响应不是 JSON 对象'),
  wrongApiUrl('Release 的 API 地址不属于本发行仓库'),
  wrongHtmlUrl('Release 页面地址不属于本发行仓库'),
  invalidTag('tag_name 不是 vX.Y.Z 形式'),
  draftNotAllowed('Release 是 Draft，拒绝使用'),
  prereleaseNotAllowed('稳定通道遇到 Pre-release，拒绝使用'),
  assetsInvalid('assets 不是资产数组'),
  manifestAssetMissing('Release 缺少 update-manifest.json 资产'),
  manifestAssetDuplicated('Release 出现多个同名清单资产'),
  manifestAssetUrlNotHttps('清单资产地址不是 HTTPS'),
  manifestAssetUrlUntrustedHost('清单资产地址主机不在白名单'),
  manifestAssetUrlWrongRepo('清单资产地址不在本发行仓库'),
  manifestAssetUrlTagMismatch('清单资产地址与 Release Tag 不一致'),
  manifestAssetNotUploaded('清单资产尚未上传完成'),
  manifestAssetDigestInvalid('清单资产 digest 不是合法的 SHA-256'),
  apkAssetDigestInvalid('APK 资产 digest 不是合法的 SHA-256'),
  releaseListInvalid('预发布通道拿到的不是 Release 数组'),
  noPrereleaseRelease('没有可用的预发布 Release');

  const ReleaseIssueCode(this.message);

  final String message;
}

class ReleaseIssue {
  const ReleaseIssue(this.code, {this.field, this.detail});

  final ReleaseIssueCode code;
  final String? field;
  final String? detail;

  String get message =>
      detail == null ? code.message : '${code.message}（$detail）';

  @override
  String toString() => 'ReleaseIssue(${code.name}${field == null ? '' : ', $field'})';
}

/// Release 元数据不合法时抛出，携带全部问题。
class ReleaseException implements Exception {
  ReleaseException(this.issues);

  final List<ReleaseIssue> issues;

  String get summary => issues.map((ReleaseIssue i) => i.message).join('；');

  @override
  String toString() => 'ReleaseException: $summary';
}

final RegExp _releaseTag = RegExp(r'^v\d+\.\d+\.\d+$');

/// Release 里的一个资产。只保留更新器需要的字段，其余一律忽略。
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.browserDownloadUrl,
    this.digest,
    this.size,
    this.state,
  });

  final String name;
  final String browserDownloadUrl;
  final String? digest;
  final int? size;
  final String? state;

  static ReleaseAsset? tryParse(Object? json) {
    if (json is! Map) return null;
    final String name = _asString(json['name']);
    final String url = _asString(json['browser_download_url']);
    if (name.isEmpty || url.isEmpty) return null;
    return ReleaseAsset(
      name: name,
      browserDownloadUrl: url,
      digest: normalizeDigest(_asString(json['digest'])),
      size: _asInt(json['size']),
      state: _asString(json['state']).isEmpty ? null : _asString(json['state']),
    );
  }

  static String _asString(Object? value) => value is String ? value.trim() : '';

  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is double && value == value.roundToDouble()) return value.toInt();
    return null;
  }
}

/// 通过严格校验的 GitHub Release。
///
/// 校验链：JSON 结构 → API URL 归属 → 页面 URL 归属 → Tag 格式 →
/// Draft / 预发布过滤 → assets → 清单资产唯一性 → 清单资产地址白名单。
/// 只有全部通过的实例才会被 [UpdateService] 用来发起下载。
class GitHubRelease {
  const GitHubRelease({
    required this.apiUrl,
    required this.htmlUrl,
    required this.tagName,
    required this.draft,
    required this.prerelease,
    required this.publishedAt,
    required this.assets,
    required this.manifestAsset,
  });

  final String apiUrl;
  final String htmlUrl;
  final String tagName;
  final bool draft;
  final bool prerelease;
  final String publishedAt;
  final List<ReleaseAsset> assets;
  final ReleaseAsset manifestAsset;

  ReleaseAsset? assetNamed(String name) {
    for (final ReleaseAsset asset in assets) {
      if (asset.name == name) return asset;
    }
    return null;
  }

  /// 解析 `/releases/latest` 返回的单个 Release 对象。
  static GitHubRelease parse(
    Object? json, {
    bool allowPrerelease = false,
  }) {
    final Map<String, dynamic>? map = _asMap(json);
    if (map == null) {
      throw ReleaseException(<ReleaseIssue>[
        const ReleaseIssue(ReleaseIssueCode.notAnObject),
      ]);
    }
    final List<ReleaseIssue> issues = <ReleaseIssue>[];

    void add(ReleaseIssueCode code, String field, [String? detail]) {
      issues.add(ReleaseIssue(code, field: field, detail: detail));
    }

    final String apiUrl = _asString(map['url']);
    if (!apiUrl.startsWith('${UpdateConfig.repoApiPrefix}/releases/')) {
      add(ReleaseIssueCode.wrongApiUrl, 'url', apiUrl);
    }

    final String htmlUrl = _asString(map['html_url']);
    if (!htmlUrl.startsWith(UpdateConfig.releasesTagUrlPrefix)) {
      add(ReleaseIssueCode.wrongHtmlUrl, 'html_url', htmlUrl);
    }

    final String tagName = _asString(map['tag_name']);
    if (!_releaseTag.hasMatch(tagName)) {
      add(ReleaseIssueCode.invalidTag, 'tag_name', tagName);
    }

    final bool draft = map['draft'] == true;
    if (draft) add(ReleaseIssueCode.draftNotAllowed, 'draft');

    final bool prerelease = map['prerelease'] == true;
    if (prerelease && !allowPrerelease) {
      add(ReleaseIssueCode.prereleaseNotAllowed, 'prerelease');
    }

    final List<ReleaseAsset> assets = <ReleaseAsset>[];
    final Object? rawAssets = map['assets'];
    if (rawAssets is! List) {
      add(ReleaseIssueCode.assetsInvalid, 'assets');
    } else {
      for (final Object? item in rawAssets) {
        final ReleaseAsset? asset = ReleaseAsset.tryParse(item);
        if (asset != null) assets.add(asset);
      }
    }

    final List<ReleaseAsset> manifests = assets
        .where((ReleaseAsset a) => a.name == UpdateConfig.manifestAssetName)
        .toList(growable: false);
    if (manifests.isEmpty) {
      add(ReleaseIssueCode.manifestAssetMissing, 'assets');
    } else if (manifests.length > 1) {
      add(ReleaseIssueCode.manifestAssetDuplicated, 'assets');
    }

    ReleaseAsset? manifestAsset;
    if (manifests.length == 1) {
      manifestAsset = manifests.first;
      final Uri? uri = Uri.tryParse(manifestAsset.browserDownloadUrl);
      if (uri == null || uri.scheme != 'https') {
        add(
          ReleaseIssueCode.manifestAssetUrlNotHttps,
          'browser_download_url',
          manifestAsset.browserDownloadUrl,
        );
      } else {
        if (!UpdateConfig.allowedManifestHosts.contains(uri.host) ||
            uri.host != 'github.com') {
          add(
            ReleaseIssueCode.manifestAssetUrlUntrustedHost,
            'browser_download_url',
            uri.host,
          );
        }
        final String expectedUrl =
            '${UpdateConfig.releaseAssetUrlPrefix}$tagName/${UpdateConfig.manifestAssetName}';
        if (!manifestAsset.browserDownloadUrl.startsWith(
          UpdateConfig.releaseAssetUrlPrefix,
        )) {
          add(
            ReleaseIssueCode.manifestAssetUrlWrongRepo,
            'browser_download_url',
            manifestAsset.browserDownloadUrl,
          );
        } else if (manifestAsset.browserDownloadUrl != expectedUrl) {
          add(
            ReleaseIssueCode.manifestAssetUrlTagMismatch,
            'browser_download_url',
            '${manifestAsset.browserDownloadUrl} != $expectedUrl',
          );
        }
      }
      if (manifestAsset.state != null && manifestAsset.state != 'uploaded') {
        add(
          ReleaseIssueCode.manifestAssetNotUploaded,
          'state',
          manifestAsset.state,
        );
      }
      if (map['assets'] is List && _hasRawDigest(map['assets']) &&
          manifestAsset.digest == null) {
        add(ReleaseIssueCode.manifestAssetDigestInvalid, 'digest');
      }
    }

    if (issues.isNotEmpty) throw ReleaseException(issues);

    return GitHubRelease(
      apiUrl: apiUrl,
      htmlUrl: htmlUrl,
      tagName: tagName,
      draft: draft,
      prerelease: prerelease,
      publishedAt: _asString(map['published_at']),
      assets: assets,
      manifestAsset: manifestAsset!,
    );
  }

  /// 预发布通道：从 `/releases` 数组里挑最新的、非 Draft 的预发布版本。
  static GitHubRelease parseList(Object? json) {
    if (json is! List) {
      throw ReleaseException(<ReleaseIssue>[
        const ReleaseIssue(ReleaseIssueCode.releaseListInvalid),
      ]);
    }
    final List<Map<String, dynamic>> candidates = <Map<String, dynamic>>[];
    for (final Object? item in json) {
      final Map<String, dynamic>? map = _asMap(item);
      if (map == null) continue;
      if (map['draft'] == true || map['prerelease'] != true) continue;
      candidates.add(map);
    }
    candidates.sort((Map<String, dynamic> a, Map<String, dynamic> b) {
      final String at = _asString(b['published_at']).isEmpty
          ? _asString(b['created_at'])
          : _asString(b['published_at']);
      final String bt = _asString(a['published_at']).isEmpty
          ? _asString(a['created_at'])
          : _asString(a['published_at']);
      return at.compareTo(bt);
    });
    for (final Map<String, dynamic> candidate in candidates) {
      try {
        return parse(candidate, allowPrerelease: true);
      } on ReleaseException {
        // 单个预发布版本结构不合法就跳过，继续看下一个；
        // 全都不合法才报错，避免把一个坏 Release 拖垮整个通道。
      }
    }
    throw ReleaseException(<ReleaseIssue>[
      const ReleaseIssue(ReleaseIssueCode.noPrereleaseRelease),
    ]);
  }

  static Map<String, dynamic>? _asMap(Object? json) =>
      json is Map ? Map<String, dynamic>.from(json) : null;

  static String _asString(Object? value) => value is String ? value.trim() : '';

  /// digest 字段存在但归一化失败时才算问题；老接口不返回 digest 是允许的。
  static bool _hasRawDigest(Object? rawAssets) {
    if (rawAssets is! List) return false;
    for (final Object? item in rawAssets) {
      if (item is Map &&
          item['name'] == UpdateConfig.manifestAssetName &&
          item['digest'] != null &&
          normalizeDigest(item['digest'] is String ? item['digest'] as String : null) ==
              null) {
        return true;
      }
    }
    return false;
  }
}
