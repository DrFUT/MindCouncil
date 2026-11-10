import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/update_manifest.dart';

import 'support/update_fixtures.dart';

List<UpdateManifestIssueCode> codesOf(
  Object? json, {
  bool allowPrerelease = false,
}) {
  try {
    UpdateManifest.parse(json, allowPrerelease: allowPrerelease);
  } on UpdateManifestException catch (e) {
    return e.issues
        .map((UpdateManifestIssue i) => i.code)
        .toList(growable: false);
  }
  return const <UpdateManifestIssueCode>[];
}

void main() {
  group('update-manifest 字段校验', () {
    test('合法清单可完整解析出 16 个约定字段', () {
      final UpdateManifest m = UpdateManifest.parse(manifestJson());
      expect(m.schemaVersion, 1);
      expect(m.appName, '主脑议会');
      expect(m.packageName, UpdateConfig.packageName);
      expect(m.versionName, '0.3.0');
      expect(m.versionCode, 4);
      expect(m.tagName, 'v0.3.0');
      expect(m.releaseName, isNotEmpty);
      expect(m.publishedAt.isUtc, isTrue);
      expect(m.apkAssetName, 'MindCouncil-v0.3.0.apk');
      expect(m.apkDownloadUrl, startsWith(UpdateConfig.apkUrlPrefix));
      expect(m.apkSize, greaterThan(0));
      expect(m.sha256.length, 64);
      expect(m.signingCertificateSha256, certA);
      expect(m.minSdkVersion, 24);
      expect(m.releaseNotesUrl, startsWith(UpdateConfig.releaseNotesUrlPrefix));
      expect(m.releaseNotes, isNotEmpty);
      expect(m.draft, isFalse);
      expect(m.prerelease, isFalse);
    });

    test('清单不是对象时直接拒绝', () {
      expect(codesOf(<int>[1, 2, 3]), contains(UpdateManifestIssueCode.notAnObject));
      expect(codesOf('null'), contains(UpdateManifestIssueCode.notAnObject));
    });

    test('schemaVersion 缺失或不受支持时拒绝', () {
      expect(
        codesOf(manifestJson(schemaVersion: null)),
        contains(UpdateManifestIssueCode.schemaVersionInvalid),
      );
      expect(
        codesOf(manifestJson(schemaVersion: 2)),
        contains(UpdateManifestIssueCode.schemaVersionUnsupported),
      );
    });

    test('包名不一致时拒绝（防止装成别的 App）', () {
      expect(
        codesOf(manifestJson(packageName: 'com.evil.council')),
        contains(UpdateManifestIssueCode.packageNameMismatch),
      );
    });

    test('版本号格式错误时拒绝', () {
      for (final String bad in <String>['0.3', 'v0.3.0', '0.3.0-beta', '']) {
        expect(
          codesOf(manifestJson(versionName: bad)),
          contains(UpdateManifestIssueCode.versionNameInvalid),
          reason: 'versionName=$bad',
        );
      }
    });

    test('versionCode 必须为正整数', () {
      for (final Object? bad in <Object?>[0, -1, 'abc', null, 3.5]) {
        expect(
          codesOf(manifestJson(versionCode: bad)),
          contains(UpdateManifestIssueCode.versionCodeInvalid),
          reason: 'versionCode=$bad',
        );
      }
    });

    test('tagName 与 versionName 必须一致', () {
      expect(
        codesOf(manifestJson(tagName: 'v0.1.0')),
        contains(UpdateManifestIssueCode.tagMismatch),
      );
      expect(
        codesOf(manifestJson(tagName: '0.3.0')),
        contains(UpdateManifestIssueCode.tagNameInvalid),
      );
    });

    test('apkAssetName 命名与版本必须对得上', () {
      expect(
        codesOf(manifestJson(apkAssetName: 'MindCouncil-v9.9.9.apk')),
        contains(UpdateManifestIssueCode.apkAssetNameInvalid),
      );
      expect(
        codesOf(manifestJson(apkAssetName: 'app-release.apk')),
        contains(UpdateManifestIssueCode.apkAssetNameInvalid),
      );
    });

    test('下载地址非 HTTPS 时拒绝', () {
      expect(
        codesOf(
          manifestJson(
            apkDownloadUrl:
                'http://github.com/DrFUT/MindCouncil-Releases/releases/download/v0.3.0/MindCouncil-v0.3.0.apk',
          ),
        ),
        contains(UpdateManifestIssueCode.apkDownloadUrlNotHttps),
      );
    });

    test('下载地址主机不在白名单时拒绝', () {
      expect(
        codesOf(
          manifestJson(
            apkDownloadUrl:
                'https://evil.example.com/DrFUT/MindCouncil-Releases/releases/download/v0.3.0/MindCouncil-v0.3.0.apk',
          ),
        ),
        contains(UpdateManifestIssueCode.apkDownloadUrlUntrustedHost),
      );
    });

    test('下载地址指向别的仓库时拒绝', () {
      expect(
        codesOf(
          manifestJson(
            apkDownloadUrl:
                'https://github.com/attacker/repo/releases/download/v0.3.0/MindCouncil-v0.3.0.apk',
          ),
        ),
        contains(UpdateManifestIssueCode.apkDownloadUrlWrongRepo),
      );
    });

    test('下载地址里的文件名必须等于 apkAssetName', () {
      expect(
        codesOf(
          manifestJson(
            apkDownloadUrl:
                '${UpdateConfig.apkUrlPrefix}v0.3.0/MindCouncil-v0.2.0.apk',
          ),
        ),
        contains(UpdateManifestIssueCode.apkDownloadUrlAssetMismatch),
      );
    });

    test('apkSize 超出合理范围时拒绝', () {
      expect(
        codesOf(manifestJson(apkSize: 0)),
        contains(UpdateManifestIssueCode.apkSizeInvalid),
      );
      expect(
        codesOf(manifestJson(apkSize: UpdateConfig.maxApkBytes + 1)),
        contains(UpdateManifestIssueCode.apkSizeInvalid),
      );
    });

    test('sha256 与签名指纹必须是 64 位十六进制', () {
      expect(
        codesOf(manifestJson(sha256Value: 'xyz')),
        contains(UpdateManifestIssueCode.sha256Invalid),
      );
      expect(
        codesOf(manifestJson(signingCert: 'abcd')),
        contains(UpdateManifestIssueCode.signingCertificateInvalid),
      );
    });

    test('minSdkVersion 必须存在且为正', () {
      expect(
        codesOf(manifestJson(minSdkVersion: 0)),
        contains(UpdateManifestIssueCode.minSdkVersionInvalid),
      );
    });

    test('发行说明地址必须指向本发行仓库', () {
      expect(
        codesOf(manifestJson(releaseNotesUrl: 'https://evil.example.com/notes')),
        contains(UpdateManifestIssueCode.releaseNotesUrlInvalid),
      );
    });

    test('发行说明为空时拒绝', () {
      expect(
        codesOf(manifestJson(releaseNotes: '')),
        contains(UpdateManifestIssueCode.releaseNotesMissing),
      );
    });

    test('Draft 一律拒绝', () {
      expect(
        codesOf(manifestJson(draft: true)),
        contains(UpdateManifestIssueCode.draftNotAllowed),
      );
    });

    test('稳定通道拒绝 Pre-release，预发布通道允许', () {
      expect(
        codesOf(manifestJson(prerelease: true)),
        contains(UpdateManifestIssueCode.prereleaseNotAllowed),
      );
      expect(
        codesOf(manifestJson(prerelease: true), allowPrerelease: true),
        isEmpty,
      );
    });

    test('多个问题一次性全部报出来，而不是只报第一条', () {
      final List<UpdateManifestIssueCode> codes = codesOf(<String, dynamic>{
        'schemaVersion': 1,
        'packageName': 'com.evil.council',
        'versionName': 'bad',
        'versionCode': 0,
        'sha256': 'nope',
      });
      expect(codes.length, greaterThanOrEqualTo(4));
      expect(codes, contains(UpdateManifestIssueCode.packageNameMismatch));
      expect(codes, contains(UpdateManifestIssueCode.versionNameInvalid));
      expect(codes, contains(UpdateManifestIssueCode.versionCodeInvalid));
      expect(codes, contains(UpdateManifestIssueCode.sha256Invalid));
    });
  });

  group('指纹归一化', () {
    test('归一化兼容大小写与冒号分隔', () {
      final String colonized = certA
          .toUpperCase()
          .replaceAllMapped(
            RegExp(r'.{2}'),
            (Match m) => '${m.group(0)}:',
          )
          .replaceFirst(RegExp(r':$'), '');
      expect(normalizeSha256(colonized), certA);
      expect(normalizeSha256(certA.toUpperCase()), certA);
      expect(normalizeSha256('  $certA  '), certA);
      expect(normalizeSha256('short'), isNull);
      expect(normalizeSha256(''), isNull);
    });

    test('GitHub 的 sha256: 前缀 digest 也能解析', () {
      expect(normalizeDigest('sha256:$certA'), certA);
      expect(normalizeDigest('SHA256:${certA.toUpperCase()}'), certA);
      expect(normalizeDigest(null), isNull);
    });
  });

  test('toJson 往返不丢字段', () {
    final UpdateManifest original = UpdateManifest.parse(manifestJson());
    final UpdateManifest round = UpdateManifest.parse(original.toJson());
    expect(round.versionCode, original.versionCode);
    expect(round.sha256, original.sha256);
    expect(round.signingCertificateSha256, original.signingCertificateSha256);
    expect(round.apkDownloadUrl, original.apkDownloadUrl);
    expect(round.publishedAt, original.publishedAt);
    expect(round.apkSizeLabel, '0.0 MB');
  });
}
