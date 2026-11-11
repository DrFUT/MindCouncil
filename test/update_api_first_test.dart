import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/update_manifest.dart';
import 'package:mind_council/services/update_cache.dart';
import 'package:mind_council/services/update_service.dart';

import 'support/update_fixtures.dart';

/// v0.5.1 网络兼容性改造的回归测试。
///
/// 背景：手机裸连 GitHub 时 `raw.githubusercontent.com` 不可达，而
/// `api.github.com` 与 GitHub 网页正常。旧实现只请求 Raw 清单，
/// App 内「检查更新」必然失败。这里逐条验证 API-first 主通道、
/// 备用通道的触发条件、以及所有安全约束没有被网络改造削弱。
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mc_api_first');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  UpdateService service({
    required http.Client client,
    UpdateCacheStore? cache,
    Duration? manifestTimeout,
  }) => UpdateService(
    client: client,
    bridge: FakeApkBridge(),
    downloadDirectory: tempDir,
    cache: cache ?? InMemoryUpdateCacheStore(),
    manifestTimeout: manifestTimeout,
  );

  Future<UpdateCheckResult> check(
    http.Client client, {
    int currentVersionCode = 3,
    UpdateCacheStore? cache,
    bool prerelease = false,
    Duration? manifestTimeout,
  }) => service(
    client: client,
    cache: cache,
    manifestTimeout: manifestTimeout,
  ).checkForUpdate(
    currentVersionCode: currentVersionCode,
    deviceSdkInt: 34,
    prerelease: prerelease,
  );

  group('API-first 主通道', () {
    test('1. 请求顺序是 Release API → 清单资产，且成功时完全不碰 Raw', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(buildClient(log: log));

      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.releaseAsset);
      expect(r.releaseTag, 'v0.3.0');
      expect(log.paths.first, UpdateConfig.latestReleaseApiUrl);
      expect(log.paths[1],
          '${UpdateConfig.releaseAssetUrlPrefix}v0.3.0/${UpdateConfig.manifestAssetName}');
      expect(log.touchedRaw, isFalse, reason: 'API 成功就不该再走备用通道');
      expect(log.touchedApi, isTrue);
    });

    test('2. 请求头带 User-Agent / GitHub Accept / API 版本，且不带任何凭据', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      await check(buildClient(log: log));

      final Map<String, String> h = log.headersOf(0);
      expect(h['user-agent'], UpdateConfig.userAgent);
      expect(h['accept'], UpdateConfig.githubAccept);
      expect(h['x-github-api-version'], UpdateConfig.githubApiVersion);
      expect(log.hasAuthorization, isFalse, reason: 'App 内绝不允许出现 Token');
    });

    test('3. 常量写死固定发行仓库，Raw 只保留为备用', () {
      expect(
        UpdateConfig.latestReleaseApiUrl,
        'https://api.github.com/repos/DrFUT/MindCouncil-Releases/releases/latest',
      );
      expect(
        UpdateConfig.stableManifestUrl,
        'https://raw.githubusercontent.com/DrFUT/MindCouncil-Releases/main/update-manifest.json',
      );
      expect(UpdateConfig.allowedApiHosts, <String>{'api.github.com'});
      expect(
        UpdateConfig.allowedManifestHosts
            .contains('release-assets.githubusercontent.com'),
        isTrue,
        reason: 'Release 资产 302 的真实 CDN 主机必须放行',
      );
      expect(UpdateConfig.allowedManifestHosts.contains('evil.example.com'),
          isFalse);
    });

    test('4. Release 标记为 Draft 时拒绝，且不下载任何资产', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, release: releaseJson(draft: true)),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.failureCode, UpdateFailureCode.releaseMetadataInvalid);
      expect(r.message, contains('Draft'));
      expect(log.paths.length, 1, reason: '元数据不合法就不该继续下载');
    });

    test('5. 稳定通道遇到 Pre-release Release 直接拒绝', () async {
      final UpdateCheckResult r = await check(
        buildClient(release: releaseJson(prerelease: true)),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('Pre-release'));
    });

    test('6. Release 的 API 地址指向别的仓库时拒绝', () async {
      final UpdateCheckResult r = await check(
        buildClient(
          release: releaseJson(
            apiUrl:
                'https://api.github.com/repos/someone-else/Fake/releases/1',
          ),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('API 地址不属于本发行仓库'));
    });

    test('7. Release 的页面地址指向别的仓库时拒绝', () async {
      final UpdateCheckResult r = await check(
        buildClient(
          release: releaseJson(
            htmlUrl:
                'https://github.com/someone-else/Fake/releases/tag/v0.3.0',
          ),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('页面地址不属于本发行仓库'));
    });

    test('8. tag_name 不是 vX.Y.Z 时拒绝', () async {
      final UpdateCheckResult r = await check(
        buildClient(release: releaseJson(tagName: 'latest')),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('tag_name'));
    });

    test('9. Release 缺少 update-manifest.json 资产时拒绝（不偷偷换通道）', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          release: releaseJson(includeManifestAsset: false),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('缺少 update-manifest.json 资产'));
      expect(log.touchedRaw, isFalse);
    });

    test('10. 出现两个同名清单资产时拒绝', () async {
      final Map<String, dynamic> m = manifestJson();
      final Map<String, dynamic> base = releaseJson(manifest: m);
      final List<Object> doubled = <Object>[
        ...(base['assets'] as List<Object>),
        (base['assets'] as List<Object>).last,
      ];
      final UpdateCheckResult r = await check(
        buildClient(release: <String, dynamic>{...base, 'assets': doubled}),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('多个同名清单资产'));
    });

    test('11. assets 里清单地址指向第三方域名时拒绝，且不请求该域名', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          release: releaseJson(
            manifestBrowserDownloadUrl:
                'https://evil.example.com/update-manifest.json',
          ),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.failureCode, UpdateFailureCode.releaseMetadataInvalid);
      expect(log.countOf('evil.example.com'), 0);
    });

    test('12. 清单资产地址与 Release Tag 不一致时拒绝', () async {
      final UpdateCheckResult r = await check(
        buildClient(
          release: releaseJson(
            manifestBrowserDownloadUrl:
                '${UpdateConfig.releaseAssetUrlPrefix}v9.9.9/update-manifest.json',
          ),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('Tag 不一致'));
    });

    test('13. 302 到官方资产 CDN 可以正常跟随并成功', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          assetRedirectTo:
              'https://release-assets.githubusercontent.com/fake/update-manifest.json',
        ),
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.releaseAsset);
      expect(log.touchedAssetCdn, isTrue);
      expect(log.touchedRaw, isFalse);
    });

    test('14. 302 到第三方域名时硬拒绝，绝不请求它，也不换通道掩盖', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          assetRedirectTo: 'https://evil.example.com/update-manifest.json',
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.failureCode, UpdateFailureCode.untrustedUrl);
      expect(log.countOf('evil.example.com'), 0);
      expect(log.touchedRaw, isFalse);
    });

    test('15. 重定向次数超过上限时记录诊断，不会无限跳转', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          assetRedirectTo:
              '${UpdateConfig.releaseAssetUrlPrefix}v0.3.0/${UpdateConfig.manifestAssetName}',
          redirectHops: 99,
          contentsStatus: 500,
          rawStatus: 500,
        ),
      );
      expect(r.status, UpdateCheckStatus.networkError);
      expect(r.failureCode, UpdateFailureCode.manifestDownloadFailed);
      expect(r.diagnostics.join('\n'), contains('重定向'));
      expect(log.paths.length, lessThanOrEqualTo(12));
    });

    test('16. 清单资产 digest 与内容不一致时拒绝（防止清单被换）', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, assetBody: '{"schemaVersion":9}'),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.failureCode, UpdateFailureCode.manifestDigestMismatch);
      expect(log.touchedRaw, isFalse);
    });

    test('17. Release 里 APK 资产 digest 与清单 sha256 不一致时拒绝', () async {
      final UpdateCheckResult r = await check(
        buildClient(
          release: releaseJson(
            apkDigest: 'sha256:${'0' * 64}',
          ),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.failureCode, UpdateFailureCode.releaseAssetMismatch);
      expect(r.message, contains('摘要'));
    });

    test('18. 清单 tagName 与 Release Tag 不一致时拒绝（旧清单配新 APK）', () async {
      final Map<String, dynamic> m = manifestJson();
      final UpdateCheckResult r = await check(
        buildClient(
          manifest: m,
          release: releaseJson(manifest: m, tagName: 'v0.4.0'),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.message, contains('tagName'));
    });

    test('19. 清单签名证书不等于钉扎指纹时拒绝', () async {
      final UpdateCheckResult r = await check(
        buildClient(manifest: manifestJson(signingCert: certB)),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(
        r.failureCode,
        UpdateFailureCode.manifestSigningCertificateMismatch,
      );
    });

    test('20. 清单格式错误时报告格式问题，且不让备用通道覆盖', () async {
      const String broken = 'not-json';
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          assetBody: broken,
          release: releaseJson(
            manifestDigest: 'sha256:${sha256Of(utf8.encode(broken))}',
            manifestSize: broken.length,
          ),
        ),
      );
      expect(r.status, UpdateCheckStatus.invalidManifest);
      expect(r.failureCode, UpdateFailureCode.malformedManifest);
      expect(log.touchedRaw, isFalse);
    });
  });

  group('备用通道与失败诊断', () {
    test('21. API 请求失败但 Raw 备用成功：照样拿到更新并记录诊断', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, apiStatus: 503),
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.rawFallback);
      expect(log.touchedRaw, isTrue);
      expect(r.diagnostics.join('\n'), contains('GitHub API'));
      expect(r.diagnostics.join('\n'), contains('备用 Raw 清单通道'));
    });

    test('22. 资产直链失败但 API contents 兜底成功：不碰 Raw', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, assetStatus: 500),
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.apiContents);
      expect(log.touchedRaw, isFalse);
      expect(
        log.paths.any((String p) => p.contains('/contents/')),
        isTrue,
      );
    });

    test('23. 资产与 contents 都失败时才回退 Raw', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, assetStatus: 500, contentsStatus: 500),
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.rawFallback);
      expect(log.touchedRaw, isTrue);
      expect(r.diagnostics.length, greaterThanOrEqualTo(2));
    });

    test('24. API 与 Raw 双失败时明确报网络错误，绝不误报「已是最新」', () async {
      final UpdateCheckResult r = await check(
        buildClient(apiStatus: 503, rawStatus: 502),
      );
      expect(r.status, UpdateCheckStatus.networkError);
      expect(r.status, isNot(UpdateCheckStatus.upToDate));
      expect(r.failureCode, UpdateFailureCode.githubApiFailed);
      expect(r.diagnostics.length, greaterThanOrEqualTo(2));
      expect(r.message, contains('503'));
      expect(r.message, contains('502'));
    });

    test('25. 只有 API 与 Raw 都 404 才按「暂无可用版本」处理', () async {
      final UpdateCheckResult r = await check(
        buildClient(apiStatus: 404, rawStatus: 404),
      );
      expect(r.status, UpdateCheckStatus.upToDate);
      expect(r.message, contains('暂时没有可用的稳定版本'));
    });

    test('26. 429 限流给出明确诊断与限流失败码', () async {
      final UpdateCheckResult r = await check(
        buildClient(apiStatus: 429, rawStatus: 500),
      );
      expect(r.status, UpdateCheckStatus.networkError);
      expect(r.failureCode, UpdateFailureCode.githubApiRateLimited);
      expect(r.diagnostics.join('\n'), contains('429'));
    });

    test('26a. GitHub 匿名限流返回 403 时，Raw 备用可达仍应拿到更新', () async {
      // GitHub 匿名 API 用尽配额时返回的是 403（不是 429），且响应体是
      // rate limit exceeded。此时主通道失败，允许回退 Raw；绝不能因为
      // 403 就把它当成「没有新版本」。
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, apiStatus: 403),
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.status, isNot(UpdateCheckStatus.upToDate));
      expect(r.source, UpdateManifestSource.rawFallback);
      expect(log.touchedRaw, isTrue);
      expect(r.diagnostics.join('\n'), contains('403'));
    });

    test('26b. 403 限流且 Raw 也失败时给出限流失败码，不误报已最新', () async {
      final UpdateCheckResult r = await check(
        buildClient(apiStatus: 403, rawStatus: 502),
      );
      expect(r.status, UpdateCheckStatus.networkError);
      expect(r.status, isNot(UpdateCheckStatus.upToDate));
      expect(r.failureCode, UpdateFailureCode.githubApiRateLimited);
      expect(r.diagnostics.join('\n'), contains('403'));
      expect(r.diagnostics.join('\n'), contains('502'));
    });

    test('27. API 成功时即使 Raw 会失败也不会被调用', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, rawStatus: 500),
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(log.touchedRaw, isFalse);
      expect(r.diagnostics, isEmpty);
    });

    test('28. 预发布通道走 /releases 列表并挑最新预发布', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final Map<String, dynamic> m = manifestJson(
        versionName: '0.6.0',
        versionCode: 7,
        prerelease: true,
      );
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          manifest: m,
          releaseList: <Object>[
            releaseJson(manifest: m, prerelease: true),
          ],
        ),
        prerelease: true,
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.manifest!.versionName, '0.6.0');
      expect(r.source, UpdateManifestSource.releaseAsset);
      expect(log.paths.first, UpdateConfig.releasesApiUrl);
      expect(log.touchedRaw, isFalse);
    });
  });

  group('ETag / If-None-Match / 304', () {
    test('29. 第二次请求带 If-None-Match，304 时复用已校验缓存', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final InMemoryUpdateCacheStore cache = InMemoryUpdateCacheStore();
      int apiCalls = 0;
      final http.Client client = buildClient(
        log: log,
        customHandler: (http.BaseRequest request, http.ByteStream body) {
          if (request.url.host == UpdateConfig.apiHost &&
              request.url.path.endsWith('/releases/latest')) {
            apiCalls += 1;
            if (apiCalls >= 2 &&
                request.headers.containsKey('if-none-match')) {
              return Future<http.StreamedResponse>.value(
                http.StreamedResponse(
                  Stream<List<int>>.value(const <int>[]),
                  304,
                  contentLength: 0,
                  request: request,
                ),
              );
            }
          }
          return null;
        },
      );

      final UpdateService s = service(client: client, cache: cache);
      final UpdateCheckResult first = await s.checkForUpdate(
        currentVersionCode: 3,
        deviceSdkInt: 34,
      );
      expect(first.status, UpdateCheckStatus.updateAvailable);
      expect(cache.value, isNotNull);
      expect(cache.value!.etag, sampleETag);

      final UpdateCheckResult second = await s.checkForUpdate(
        currentVersionCode: 3,
        deviceSdkInt: 34,
      );
      expect(second.status, UpdateCheckStatus.updateAvailable);
      expect(second.source, UpdateManifestSource.notModified);
      expect(second.releaseTag, 'v0.3.0');
      expect(log.requests.last.headers['if-none-match'], sampleETag);
      expect(second.diagnostics.join('\n'), contains('304'));
    });

    test('30. 收到 304 但本机没有缓存时，去掉条件头重发一次并成功', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      int apiCalls = 0;
      final http.Client client = buildClient(
        log: log,
        customHandler: (http.BaseRequest request, http.ByteStream body) {
          if (request.url.host == UpdateConfig.apiHost &&
              request.url.path.endsWith('/releases/latest')) {
            apiCalls += 1;
            if (apiCalls == 1) {
              return Future<http.StreamedResponse>.value(
                http.StreamedResponse(
                  Stream<List<int>>.value(const <int>[]),
                  304,
                  contentLength: 0,
                  request: request,
                ),
              );
            }
          }
          return null;
        },
      );
      final UpdateCheckResult r = await check(client, cache: InMemoryUpdateCacheStore());
      expect(apiCalls, 2);
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.releaseAsset);
      expect(r.diagnostics.join('\n'), contains('没有可用缓存'));
    });
  });

  group('下载阶段的失败区分', () {
    test('31. APK 下载连接失败时给出「安装包下载失败」而不是笼统网络错误', () async {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final UpdateService s = service(
        client: buildClient(throwForApk: const SocketException('offline')),
      );
      await expectLater(
        s.downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: fakeInstalled(),
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.apkDownloadFailed,
          ),
        ),
      );
      expect(tempDir.listSync().whereType<File>(), isEmpty);
    });

    test('32. APK 下载被重定向到第三方域名时拒绝，且不请求该域名', () async {
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      final UpdateService s = service(
        client: buildClient(
          log: log,
          apkRedirectTo: 'https://evil.example.com/MindCouncil-v0.3.0.apk',
        ),
      );
      await expectLater(
        s.downloadAndVerify(
          manifest: m,
          currentVersionCode: 3,
          installed: fakeInstalled(),
        ),
        throwsA(
          isA<UpdateException>().having(
            (UpdateException e) => e.code,
            'code',
            UpdateFailureCode.untrustedUrl,
          ),
        ),
      );
      expect(log.countOf('evil.example.com'), 0);
    });
  });

  group('真实线上清单兼容性', () {
    test('35. 线上 v0.5.0 清单原文 + 真实结构 Release JSON 能走通 API-first 全链路', () async {
      // 这不是构造出来的理想数据：用的是 v0.5.0 正式发布时归档下来的
      // 清单原文（与线上 Raw / Release 资产逐字节一致），用来防止新增的
      // Release 元数据交叉校验把真实发行数据误判成「不一致」。
      final File published = File(
        'docs/migration/evidence/v0.5.0-release-20261111/update-manifest.published.json',
      );
      final List<int> liveBytes = await published.readAsBytes();
      final Map<String, dynamic> liveManifest =
          jsonDecode(utf8.decode(liveBytes)) as Map<String, dynamic>;

      const String liveManifestDigest =
          'sha256:9cb2c22e6ce8ca546aecbd87e42471cd9fcc46ffa42591e6ec24be95f18c7198';
      const String liveApkDigest =
          'sha256:a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767';

      final Map<String, dynamic> liveRelease = <String, dynamic>{
        'url': '${UpdateConfig.repoApiPrefix}/releases/261150001',
        'html_url': '${UpdateConfig.releasesTagUrlPrefix}v0.5.0',
        'tag_name': 'v0.5.0',
        'draft': false,
        'prerelease': false,
        'published_at': '2026-11-11T04:53:43Z',
        'assets': <Object>[
          <String, dynamic>{
            'name': 'MindCouncil-v0.5.0.apk',
            'browser_download_url':
                '${UpdateConfig.releaseAssetUrlPrefix}v0.5.0/MindCouncil-v0.5.0.apk',
            'size': 55414984,
            'digest': liveApkDigest,
            'state': 'uploaded',
          },
          <String, dynamic>{
            'name': UpdateConfig.manifestAssetName,
            'browser_download_url':
                '${UpdateConfig.releaseAssetUrlPrefix}v0.5.0/${UpdateConfig.manifestAssetName}',
            'size': liveBytes.length,
            'digest': liveManifestDigest,
            'state': 'uploaded',
          },
          <String, dynamic>{
            'name': 'SHA256SUMS.txt',
            'browser_download_url':
                '${UpdateConfig.releaseAssetUrlPrefix}v0.5.0/SHA256SUMS.txt',
            'size': 200,
            'state': 'uploaded',
          },
        ],
      };

      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(
          log: log,
          manifest: liveManifest,
          apiBody: jsonEncode(liveRelease),
          assetBody: liveBytes,
        ),
      );

      expect(r.failureCode, isNull);
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.releaseAsset);
      expect(r.releaseTag, 'v0.5.0');
      expect(r.manifest, isNotNull);
      expect(r.manifest!.versionName, '0.5.0');
      expect(r.manifest!.versionCode, 6);
      expect(r.manifest!.sha256,
          'a787287ef6b0a72e4a9e7a97bf3f8222fb2fa851a32195be24c964d3a8165767');
      expect(r.manifest!.signingCertificateSha256,
          UpdateConfig.pinnedSigningCertificateSha256);
      expect(log.touchedRaw, isFalse);
      expect(log.paths.first, UpdateConfig.latestReleaseApiUrl);
    });
  });

  group('v0.5.1 发布版本回归', () {
    Map<String, dynamic> v051Manifest() => manifestJson(
          versionName: '0.5.1',
          versionCode: 7,
          tagName: 'v0.5.1',
          signingCert: UpdateConfig.pinnedSigningCertificateSha256,
        );

    test('36. API 整体失败时，旧更新器的 Raw 路径仍能取到 v0.5.1 清单', () async {
      // 手机上的 v0.5.0 用的还是「只读 Raw」的旧更新器。上线后发行仓库
      // main 上的 update-manifest.json 会被 CI 换成 v0.5.1，这条用例保证
      // 旧通道依然能解析出新版本，从而完成覆盖升级。
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, manifest: v051Manifest(), apiStatus: 503),
        currentVersionCode: 6,
      );
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.rawFallback);
      expect(log.touchedRaw, isTrue);
      expect(r.manifest!.versionName, '0.5.1');
      expect(r.manifest!.versionCode, 7);
      expect(r.manifest!.tagName, 'v0.5.1');
      expect(r.manifest!.apkDownloadUrl,
          '${UpdateConfig.apkUrlPrefix}v0.5.1/MindCouncil-v0.5.1.apk');
    });

    test('37. v0.5.1 清单走完整 API-first 链路，且地址白名单未被削弱', () async {
      final Map<String, dynamic> m = v051Manifest();
      final UpdateNetworkLog log = UpdateNetworkLog();
      final UpdateCheckResult r = await check(
        buildClient(log: log, manifest: m, release: releaseJson(manifest: m)),
        currentVersionCode: 6,
      );
      expect(r.failureCode, isNull);
      expect(r.status, UpdateCheckStatus.updateAvailable);
      expect(r.source, UpdateManifestSource.releaseAsset);
      expect(r.releaseTag, 'v0.5.1');
      expect(r.manifest!.versionCode, 7);
      expect(r.manifest!.signingCertificateSha256,
          UpdateConfig.pinnedSigningCertificateSha256);
      expect(r.manifest!.releaseNotesUrl,
          '${UpdateConfig.releaseNotesUrlPrefix}v0.5.1');
      expect(log.touchedRaw, isFalse);
      expect(r.diagnostics, isEmpty);

      // 把同一份清单的 APK 地址换成第三方域名，必须仍然被拒绝：
      // 网络通道改造不许以放宽地址白名单为代价。
      final Map<String, dynamic> tampered = Map<String, dynamic>.from(m)
        ..['apkDownloadUrl'] =
            'https://evil.example.com/MindCouncil-v0.5.1.apk';
      final UpdateCheckResult bad = await check(
        buildClient(
          manifest: tampered,
          release: releaseJson(manifest: tampered),
        ),
        currentVersionCode: 6,
      );
      expect(bad.status, isNot(UpdateCheckStatus.updateAvailable));
      expect(bad.failureCode, isNotNull);
    });
  });
}
