// 校验一份 update-manifest.json 是否满足 App 的强校验规则。
//
// 用法：
//   dart run tool/validate_manifest.dart <path-to-update-manifest.json> [--prerelease]
//
// 用途：把发布工作流生成的清单（或手工改过的清单）在本地过一遍解析器，
// 避免「CI 生成了清单，但 App 端拒收」这种发布后才发现的问题。
// 退出码 0 = 通过，1 = 不通过（并打印每一条具体问题）。
import 'dart:convert';
import 'dart:io';

import 'package:mind_council/models/update_manifest.dart';

void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln('用法：dart run tool/validate_manifest.dart <manifest.json> [--prerelease]');
    exit(2);
  }
  final bool allowPrerelease = args.contains('--prerelease');
  final String path = args.firstWhere((String a) => !a.startsWith('--'));
  final File file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('文件不存在：$path');
    exit(2);
  }

  Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } catch (e) {
    stderr.writeln('JSON 解析失败：$e');
    exit(1);
  }

  try {
    final UpdateManifest m = UpdateManifest.parse(
      decoded,
      allowPrerelease: allowPrerelease,
    );
    stdout.writeln('清单校验通过');
    stdout.writeln('  版本      : ${m.versionName} (versionCode ${m.versionCode})');
    stdout.writeln('  Tag       : ${m.tagName}');
    stdout.writeln('  资产      : ${m.apkAssetName} / ${m.apkSize} 字节');
    stdout.writeln('  发布时间  : ${m.publishedAt.toIso8601String()}');
    stdout.writeln('  SHA-256   : ${m.sha256}');
    stdout.writeln('  签名证书  : ${m.signingCertificateSha256}');
    stdout.writeln('  minSdk    : ${m.minSdkVersion}');
    stdout.writeln('  预发布    : ${m.prerelease}');
  } on UpdateManifestException catch (e) {
    stderr.writeln('清单校验失败，共 ${e.issues.length} 个问题：');
    for (final UpdateManifestIssue issue in e.issues) {
      stderr.writeln('  - [${issue.code.name}] ${issue.message}');
    }
    exit(1);
  }
}
