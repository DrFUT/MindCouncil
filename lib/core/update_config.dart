/// 更新通道的**唯一**可信来源。
///
/// 安全约束：
/// 1. App 只访问下面常量写死的主机与路径；清单里出现的任意 URL 不会被当作
///    请求目标，避免中间人把更新请求换到任意地址。
/// 2. APK 必须来自本发行仓库的 Release 资产，且文件名与清单声明一致。
/// 3. 只允许 HTTPS；匿名只读，App 内没有任何 Token / PAT。
///
/// v0.5.1 网络兼容性改造：**API-first**。
/// 旧实现把 `raw.githubusercontent.com` 当作唯一清单地址，而该域名在部分
/// 移动网络下完全不可达（用户手机裸连 GitHub 即如此），`api.github.com`
/// 却正常。现在主通道改走 GitHub REST API + 公开 Release 资产，Raw 只保留
/// 为主通道整体失败时的备用。详见 docs/UPDATER.md。
class UpdateConfig {
  const UpdateConfig._();

  /// 公开发行仓库（只放发行说明、元数据与 APK，不含源码）。
  static const String releasesRepoOwner = 'DrFUT';
  static const String releasesRepoName = 'MindCouncil-Releases';
  static const String releasesRepo = '$releasesRepoOwner/$releasesRepoName';

  /// 私有源码仓库（仅用于文档指引，App 不会访问它）。
  static const String sourceRepo = 'DrFUT/MindCouncil';

  // ── GitHub REST API（主通道） ────────────────────────────────
  static const String apiHost = 'api.github.com';
  static const String apiBase = 'https://$apiHost';
  static const String repoApiPrefix = '$apiBase/repos/$releasesRepo';

  /// 稳定通道主请求：GitHub 只会返回最新的非 Draft、非预发布 Release。
  static const String latestReleaseApiUrl = '$repoApiPrefix/releases/latest';

  /// 预发布通道主请求：列出 Release 后显式挑选最新的预发布版本。
  static const String releasesApiUrl = '$repoApiPrefix/releases?per_page=20';

  /// GitHub REST API 要求的请求头。不携带任何凭据。
  static const String userAgent =
      'MindCouncil-Updater/1.0 (+https://github.com/$releasesRepo)';
  static const String githubAccept = 'application/vnd.github+json';
  static const String githubApiVersion = '2022-11-28';

  /// Release 里清单资产的名字。稳定版与预发布版上传时都用这个名字，
  /// 区分通道靠的是 Release 的 `prerelease` 标记，不是文件名。
  static const String manifestAssetName = 'update-manifest.json';
  static const String prereleaseRawManifestName =
      'update-manifest-prerelease.json';

  /// 纯 API 兜底：`contents` 端点把仓库文件用 base64 直接返回，
  /// 全程不离开 api.github.com，不经过 raw / CDN 域名。
  static const String stableContentsApiUrl =
      '$repoApiPrefix/contents/$manifestAssetName?ref=main';
  static const String prereleaseContentsApiUrl =
      '$repoApiPrefix/contents/$prereleaseRawManifestName?ref=main';

  /// 允许的 API 主机（API 请求不允许被重定向到别的域名）。
  static const Set<String> allowedApiHosts = <String>{apiHost};

  // ── Raw 备用通道（旧实现，只在主通道整体失败时使用） ──────────
  static const String rawBase =
      'https://raw.githubusercontent.com/$releasesRepo/main';

  /// 稳定通道备用清单。
  static const String stableManifestUrl = '$rawBase/$manifestAssetName';

  /// 预发布通道备用清单：预发布单独写这里，绝不污染稳定通道。
  static const String prereleaseManifestUrl =
      '$rawBase/$prereleaseRawManifestName';

  /// 清单下载链（初始地址 + 每一跳 302）允许的主机。
  /// GitHub Release 资产会 302 到 `release-assets.githubusercontent.com`，
  /// 老版本也可能落到 `objects.githubusercontent.com`，两者必须显式放行。
  static const Set<String> allowedManifestHosts = <String>{
    'github.com',
    'api.github.com',
    'raw.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'objects.githubusercontent.com',
  };

  /// APK 下载链（初始地址 + 每一跳 302）允许的主机。
  static const Set<String> allowedApkHosts = <String>{
    'github.com',
    'release-assets.githubusercontent.com',
    'objects.githubusercontent.com',
    'raw.githubusercontent.com',
  };

  /// Release 资产的固定前缀：清单与 APK 都必须落在本仓库的下载路径上。
  static const String releaseAssetUrlPrefix =
      'https://github.com/$releasesRepo/releases/download/';

  /// APK 资产的固定前缀（保留旧名，供清单解析与下载器复用）。
  static const String apkUrlPrefix = releaseAssetUrlPrefix;

  /// 发行说明页 / Release 页面的固定前缀。
  static const String releaseNotesUrlPrefix =
      'https://github.com/$releasesRepo/releases/tag/';
  static const String releasesTagUrlPrefix = releaseNotesUrlPrefix;

  /// 包名必须与 Android 侧一致，否则安装会被系统拒绝。
  static const String packageName = 'com.mindcouncil.mind_council';

  /// 本 App 能解析的清单结构版本。
  static const int supportedManifestSchemaVersion = 1;

  /// 单个 APK 的合理上限；超过即判定元数据异常，不下载。
  static const int maxApkBytes = 300 * 1024 * 1024;

  /// 清单 / Release JSON 的体积上限，防止异常响应把内存吃满。
  static const int maxManifestBytes = 256 * 1024;

  /// 手动跟随重定向时的最大跳数：每一跳都要重新过白名单。
  static const int maxRedirects = 5;

  /// 连接超时由生产环境的 `HttpClient.connectionTimeout` 落实；
  /// 读取 / 整体超时由请求与响应流上的 `.timeout()` 落实。
  static const Duration connectTimeout = Duration(seconds: 12);
  static const Duration manifestTimeout = Duration(seconds: 20);
  static const Duration downloadTimeout = Duration(seconds: 20);

  /// 启动时自动检查的最小间隔：避免每次冷启动都打一次网络。
  static const Duration autoCheckInterval = Duration(hours: 12);

  /// 固定签名证书指纹（SHA-256，小写十六进制、无冒号）。
  ///
  /// 清单声明的、下载到的 APK、以及这张编译进二进制的指纹必须三者一致。
  /// SHA-256 只证明文件与清单一致，不能证明发布者身份。
  static const String pinnedSigningCertificateSha256 =
      releaseSigningCertificateSha256;

  /// ── 正式 Release 签名身份 ─────────────────────────
  ///
  /// 这张证书与 v0.1.0–v0.3.0 使用的历史 debug 证书**完全不同**。
  /// 记录来源：docs/migration/RELEASE_SIGNING_RECORD.md（只记指纹，不记口令）。
  static const String releaseSigningCertificateSha256 =
      'fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f';

  /// 历史 debug 证书（v0.1.0–v0.3.0 四个 APK 共用）。
  ///
  /// 它只用于**识别迁移场景**：当「本机已装」是这张证书、而新版本是正式证书时，
  /// Android 一定装不上（签名不同无法覆盖安装），App 必须提前说清楚要卸载重装。
  /// 这里不做任何「放宽信任」的处理。
  static const Set<String> legacyDebugSigningCertificates =
      <String>{
        '78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948',
      };

  static bool isLegacyDebugCertificate(String? fingerprint) {
    if (fingerprint == null || fingerprint.isEmpty) return false;
    return legacyDebugSigningCertificates.contains(fingerprint.toLowerCase());
  }

  static bool isReleaseCertificate(String? fingerprint) {
    if (fingerprint == null || fingerprint.isEmpty) return false;
    return fingerprint.toLowerCase() == releaseSigningCertificateSha256;
  }

  /// 是否需要走「卸载重装」的迁移路径：
  /// 本机是历史 debug 证书，而目标包是正式 Release 证书。
  static bool requiresSignatureMigration({
    required String? installedFingerprint,
    required String? targetFingerprint,
  }) =>
      isLegacyDebugCertificate(installedFingerprint) &&
      isReleaseCertificate(targetFingerprint);
}
