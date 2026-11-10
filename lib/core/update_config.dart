/// 更新通道的**唯一**可信来源。
///
/// 安全约束（v0.3.0）：
/// 1. 清单地址与 APK 下载地址都必须落在下面这几个常量里；服务层不接受
///    清单里出现的任意 URL，避免被中间人换成任意请求地址。
/// 2. APK 必须来自本仓库的 Release 资产，且文件名必须与清单声明一致。
/// 3. 只允许 HTTPS。
class UpdateConfig {
  const UpdateConfig._();

  /// 公开发行仓库（只放发行说明、元数据与 APK，不含源码）。
  static const String releasesRepoOwner = 'DrFUT';
  static const String releasesRepoName = 'MindCouncil-Releases';
  static const String releasesRepo = '$releasesRepoOwner/$releasesRepoName';

  /// 私有源码仓库（仅用于文档指引，App 不会访问它）。
  static const String sourceRepo = 'DrFUT/MindCouncil';

  static const String _rawBase =
      'https://raw.githubusercontent.com/$releasesRepo/main';

  /// 稳定通道：只有正式稳定版会写入这个文件。
  static const String stableManifestUrl = '$_rawBase/update-manifest.json';

  /// 预发布通道：预发布版本单独写这里，绝不污染稳定通道。
  static const String prereleaseManifestUrl =
      '$_rawBase/update-manifest-prerelease.json';

  /// 清单允许的主机（raw.githubusercontent.com 的 CDN 也可能出现，
  /// 但清单本身必须是 raw 直链，不接受重定向到其它主机）。
  static const Set<String> allowedManifestHosts = <String>{
    'raw.githubusercontent.com',
  };

  /// APK 允许的主机：GitHub Release 资产的下载会 302 到
  /// objects.githubusercontent.com，两者都必须显式放行。
  static const Set<String> allowedApkHosts = <String>{
    'github.com',
    'objects.githubusercontent.com',
    'raw.githubusercontent.com',
  };

  /// APK 资产的固定前缀：必须是本仓库的 Release 下载路径。
  static const String apkUrlPrefix =
      'https://github.com/$releasesRepo/releases/download/';

  /// 发行说明页的固定前缀。
  static const String releaseNotesUrlPrefix =
      'https://github.com/$releasesRepo/releases/tag/';

  /// 包名必须与 Android 侧一致，否则安装会被系统拒绝。
  static const String packageName = 'com.mindcouncil.mind_council';

  /// 本 App 能解析的清单结构版本。
  static const int supportedManifestSchemaVersion = 1;

  /// 单个 APK 的合理上限；超过即判定元数据异常，不下载。
  static const int maxApkBytes = 300 * 1024 * 1024;

  /// 清单与附件的网络超时。
  static const Duration manifestTimeout = Duration(seconds: 20);
  static const Duration downloadTimeout = Duration(seconds: 20);

  /// 启动时自动检查的最小间隔：避免每次冷启动都打一次网络。
  static const Duration autoCheckInterval = Duration(hours: 12);

  /// 固定签名证书指纹（SHA-256，小写十六进制、无冒号）。
  ///
  /// v0.4.0 起改为钉扎正式 Release 证书：清单声明的、下载到的 APK、以及这张
  /// 写在二进制里的指纹必须三者一致。清单本身来自 GitHub 仓库，如果只信任清单，
  /// 仓库一旦被换掉就等于没有签名校验；把指纹编译进 App 才能挡住这种替换。
  static const String pinnedSigningCertificateSha256 =
      releaseSigningCertificateSha256;

  /// ── v0.4.0 正式 Release 签名身份 ─────────────────────────
  ///
  /// 这张证书与 v0.1.0–v0.3.0 使用的历史 debug 证书**完全不同**。
  /// 记录来源：docs/migration/RELEASE_SIGNING_RECORD.md（只记指纹，不记口令）。
  static const String releaseSigningCertificateSha256 =
      'fa12d315895604ee9593a0d4d90ce159112f82b8b2511911a2a5682aca1c521f';

  /// 历史 debug 证书（v0.1.0–v0.3.0 四个 APK 共用）。
  ///
  /// 它只用于**识别迁移场景**：当「本机已装」是这张证书、而新版本是正式证书时，
  /// Android 一定装不上（签名不同无法覆盖安装），App 必须提前说清楚要卸载重装，
  /// 而不是让系统抛一个 INSTALL_FAILED_UPDATE_INCOMPATIBLE 了事。
  ///
  /// 注意：这里不做任何「放宽信任」的处理——不会因为它出现在白名单里
  /// 就允许安装一个 debug 签名的包。
  static const Set<String> legacyDebugSigningCertificates =
      <String>{
        '78428665a7d626e159c428717101757feb97e70995133e15e402b953c4f51948',
      };

  /// 该指纹是否为本机历史 debug 证书。
  static bool isLegacyDebugCertificate(String? fingerprint) {
    if (fingerprint == null || fingerprint.isEmpty) return false;
    return legacyDebugSigningCertificates.contains(fingerprint.toLowerCase());
  }

  /// 该指纹是否为本项目的正式 Release 证书。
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
