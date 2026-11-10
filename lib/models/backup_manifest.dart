import 'dart:convert';

import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/core/constants.dart';

/// 备份容器校验问题码。每个码对应一条可测试的具体规则，
/// 便于导入时告诉用户「这个文件到底哪里不能用」。
enum BackupIssueCode {
  magicMismatch('不是主脑议会备份文件'),
  headerMissing('备份头缺失'),
  headerNotBase64('备份头不是合法 Base64'),
  headerNotJson('备份头不是 JSON 对象'),
  formatVersionInvalid('formatVersion 缺失或类型错误'),
  formatVersionUnsupported('备份格式版本不受支持'),
  appNameInvalid('appName 缺失'),
  packageNameMismatch('备份来自其它应用'),
  sourceVersionInvalid('sourceVersion 缺失'),
  dataSchemaVersionInvalid('dataSchemaVersion 缺失或非法'),
  dataSchemaVersionTooNew('备份来自更高版本的数据结构'),
  exportedAtInvalid('exportedAt 不是合法时间'),
  scopeUnsupported('备份范围不受支持'),
  notEncrypted('拒绝导入未加密的备份'),
  encryptionAlgorithmUnsupported('加密算法不受支持'),
  kdfAlgorithmUnsupported('密钥派生算法不受支持'),
  kdfIterationsOutOfRange('密钥派生迭代次数超出允许范围'),
  saltInvalid('salt 缺失或长度非法'),
  nonceInvalid('nonce 缺失或长度非法'),
  cipherLengthInvalid('密文长度非法'),
  cipherSha256Invalid('密文摘要不是 64 位十六进制'),
  countsInvalid('记录条数统计缺失或非法'),
  countsNegative('记录条数统计为负数'),
  fileTooLarge('备份文件超出体积上限'),
  fileEmpty('备份文件为空');

  const BackupIssueCode(this.message);

  final String message;
}

/// 一条具体的校验失败。
class BackupIssue {
  const BackupIssue(this.code, {this.field, this.detail});

  final BackupIssueCode code;
  final String? field;
  final String? detail;

  String get message =>
      detail == null ? code.message : '${code.message}（$detail）';

  @override
  String toString() =>
      'BackupIssue(${code.name}${field == null ? '' : ', $field'})';
}

/// 备份不合法时抛出，携带全部问题而不是只报第一条。
class BackupFormatException implements Exception {
  BackupFormatException(this.issues);

  final List<BackupIssue> issues;

  String get summary =>
      issues.map((BackupIssue i) => i.message).join('；');

  @override
  String toString() => 'BackupFormatException: $summary';
}

/// 备份内各容器的记录条数。用于导出报告、导入预览与「导完再比一次」。
class BackupCounts {
  const BackupCounts({
    this.members = 0,
    this.experts = 0,
    this.committees = 0,
    this.sessions = 0,
    this.speeches = 0,
    this.votes = 0,
    this.proposals = 0,
    this.decisions = 0,
  });

  final int members;
  final int experts;
  final int committees;
  final int sessions;
  final int speeches;
  final int votes;
  final int proposals;
  final int decisions;

  int get total =>
      members +
      experts +
      committees +
      sessions +
      speeches +
      votes +
      proposals +
      decisions;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'members': members,
    'experts': experts,
    'committees': committees,
    'sessions': sessions,
    'speeches': speeches,
    'votes': votes,
    'proposals': proposals,
    'decisions': decisions,
  };

  /// 从运行中的状态统计，供导出时写入备份头。
  static BackupCounts fromJson(Map<String, dynamic> json) => BackupCounts(
    members: _int(json['members']),
    experts: _int(json['experts']),
    committees: _int(json['committees']),
    sessions: _int(json['sessions']),
    speeches: _int(json['speeches']),
    votes: _int(json['votes']),
    proposals: _int(json['proposals']),
    decisions: _int(json['decisions']),
  );

  static int _int(Object? value) => value is int ? value : 0;

  /// 面向用户的摘要文案。
  String get summary =>
      '$sessions 场会议 · $speeches 条发言 · $votes 份表决 · '
      '$decisions 条决议 · $proposals 个提案 · $members 位议员';

  @override
  bool operator ==(Object other) =>
      other is BackupCounts &&
      other.members == members &&
      other.experts == experts &&
      other.committees == committees &&
      other.sessions == sessions &&
      other.speeches == speeches &&
      other.votes == votes &&
      other.proposals == proposals &&
      other.decisions == decisions;

  @override
  int get hashCode => Object.hash(
    members,
    experts,
    committees,
    sessions,
    speeches,
    votes,
    proposals,
    decisions,
  );
}

final RegExp _hex64 = RegExp(r'^[0-9a-f]{64}$');

/// `.mcbak` 备份头：明文可读、但作为 GCM 的 AAD 参与完整性校验。
///
/// 设计要点：
/// * 头里**不含任何密钥材料**，只有 salt / nonce 这类公开随机量；
/// * 头里也不含会议内容，只有条数统计，因此泄露头的风险仅限于「有多少条记录」；
/// * 头被篡改任何一位，GCM 解密即失败（AAD 绑定），所以「改条数骗过预览」不可行。
class BackupManifest {
  const BackupManifest({
    required this.formatVersion,
    required this.appName,
    required this.packageName,
    required this.sourceVersion,
    required this.sourceVersionCode,
    required this.dataSchemaVersion,
    required this.exportedAt,
    required this.scope,
    required this.encrypted,
    required this.encryptionAlgorithm,
    required this.kdfAlgorithm,
    required this.kdfIterations,
    required this.saltB64,
    required this.nonceB64,
    required this.cipherLength,
    required this.cipherSha256,
    required this.counts,
  });

  final int formatVersion;
  final String appName;
  final String packageName;
  final String sourceVersion;
  final int sourceVersionCode;
  final int dataSchemaVersion;
  final DateTime exportedAt;
  final String scope;
  final bool encrypted;
  final String encryptionAlgorithm;
  final String kdfAlgorithm;
  final int kdfIterations;
  final String saltB64;
  final String nonceB64;
  final int cipherLength;
  final String cipherSha256;
  final BackupCounts counts;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'formatVersion': formatVersion,
    'appName': appName,
    'packageName': packageName,
    'sourceVersion': sourceVersion,
    'sourceVersionCode': sourceVersionCode,
    'dataSchemaVersion': dataSchemaVersion,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'scope': scope,
    'encrypted': encrypted,
    'encryptionAlgorithm': encryptionAlgorithm,
    'kdfAlgorithm': kdfAlgorithm,
    'kdfIterations': kdfIterations,
    'salt': saltB64,
    'nonce': nonceB64,
    'cipherLength': cipherLength,
    'cipherSha256': cipherSha256,
    'counts': counts.toJson(),
  };

  /// 头部 JSON 的确定性序列化，作为 GCM 的 AAD（附加认证数据）。
  ///
  /// 为什么排除 `cipherLength` 与 `cipherSha256`：这两个值要等密文算完才知道，
  /// 而 AAD 必须在加密之前就确定，否则形成循环依赖。排除它们不损失安全性——
  /// 密文本身已由 GCM 标签认证，改长度或改摘要只会让导入侧**更早**拒绝，
  /// 不可能让被篡改的内容悄悄通过。
  ///
  /// 参与 AAD 的是「身份字段」：格式版本、包名、来源版本、数据结构版本、导出时间、
  /// 范围、算法、迭代次数、salt、nonce、条数统计。改动其中任何一位，
  /// 解密都会失败——所以「改条数骗过预览」这条路是走不通的。
  List<int> get aadBytes {
    final Map<String, dynamic> json = toJson();
    json.remove('cipherLength');
    json.remove('cipherSha256');
    return utf8.encode(jsonEncode(json));
  }

  /// 解析并校验备份头。任何一个字段可疑都抛异常，不做「跳过校验继续解密」。
  static BackupManifest parse(Object? raw) {
    final List<BackupIssue> issues = <BackupIssue>[];
    if (raw is! Map) {
      throw BackupFormatException(<BackupIssue>[
        const BackupIssue(BackupIssueCode.headerNotJson),
      ]);
    }
    final Map<String, dynamic> json = Map<String, dynamic>.from(raw);

    final int? formatVersion = json['formatVersion'] is int
        ? json['formatVersion'] as int
        : null;
    if (formatVersion == null) {
      issues.add(
        const BackupIssue(
          BackupIssueCode.formatVersionInvalid,
          field: 'formatVersion',
        ),
      );
    } else if (formatVersion > BackupConfig.formatVersion ||
        formatVersion < 1) {
      issues.add(
        BackupIssue(
          BackupIssueCode.formatVersionUnsupported,
          field: 'formatVersion',
          detail: '备份为 $formatVersion，本版本支持 ${BackupConfig.formatVersion}',
        ),
      );
    }

    final String appName = json['appName']?.toString() ?? '';
    if (appName.trim().isEmpty) {
      issues.add(
        const BackupIssue(BackupIssueCode.appNameInvalid, field: 'appName'),
      );
    }

    final String packageName = json['packageName']?.toString() ?? '';
    if (packageName != BackupConfig.packageName) {
      issues.add(
        BackupIssue(
          BackupIssueCode.packageNameMismatch,
          field: 'packageName',
          detail: packageName.isEmpty ? '缺失' : packageName,
        ),
      );
    }

    final String sourceVersion = json['sourceVersion']?.toString() ?? '';
    if (sourceVersion.trim().isEmpty) {
      issues.add(
        const BackupIssue(
          BackupIssueCode.sourceVersionInvalid,
          field: 'sourceVersion',
        ),
      );
    }

    final int? sourceVersionCode =
        json['sourceVersionCode'] is int ? json['sourceVersionCode'] as int : null;

    final int? dataSchemaVersion = json['dataSchemaVersion'] is int
        ? json['dataSchemaVersion'] as int
        : null;
    if (dataSchemaVersion == null || dataSchemaVersion < 1) {
      issues.add(
        const BackupIssue(
          BackupIssueCode.dataSchemaVersionInvalid,
          field: 'dataSchemaVersion',
        ),
      );
    } else if (dataSchemaVersion > AppConstants.schemaVersion) {
      issues.add(
        BackupIssue(
          BackupIssueCode.dataSchemaVersionTooNew,
          field: 'dataSchemaVersion',
          detail: '备份为 v$dataSchemaVersion，'
              '本版本最高支持 v${AppConstants.schemaVersion}',
        ),
      );
    }

    final DateTime? exportedAt =
        DateTime.tryParse(json['exportedAt']?.toString() ?? '');
    if (exportedAt == null) {
      issues.add(
        const BackupIssue(
          BackupIssueCode.exportedAtInvalid,
          field: 'exportedAt',
        ),
      );
    }

    final String scope = json['scope']?.toString() ?? '';
    if (scope != BackupConfig.scopeFull) {
      issues.add(
        BackupIssue(
          BackupIssueCode.scopeUnsupported,
          field: 'scope',
          detail: scope.isEmpty ? '缺失' : scope,
        ),
      );
    }

    if (json['encrypted'] != true) {
      issues.add(
        const BackupIssue(BackupIssueCode.notEncrypted, field: 'encrypted'),
      );
    }

    final String encryptionAlgorithm =
        json['encryptionAlgorithm']?.toString() ?? '';
    if (encryptionAlgorithm != BackupConfig.encryptionAlgorithm) {
      issues.add(
        BackupIssue(
          BackupIssueCode.encryptionAlgorithmUnsupported,
          field: 'encryptionAlgorithm',
          detail: encryptionAlgorithm.isEmpty ? '缺失' : encryptionAlgorithm,
        ),
      );
    }

    final String kdfAlgorithm = json['kdfAlgorithm']?.toString() ?? '';
    if (kdfAlgorithm != BackupConfig.kdfAlgorithm) {
      issues.add(
        BackupIssue(
          BackupIssueCode.kdfAlgorithmUnsupported,
          field: 'kdfAlgorithm',
          detail: kdfAlgorithm.isEmpty ? '缺失' : kdfAlgorithm,
        ),
      );
    }

    final int? kdfIterations =
        json['kdfIterations'] is int ? json['kdfIterations'] as int : null;
    if (kdfIterations == null ||
        kdfIterations < BackupConfig.minKdfIterations ||
        kdfIterations > BackupConfig.maxKdfIterations) {
      issues.add(
        BackupIssue(
          BackupIssueCode.kdfIterationsOutOfRange,
          field: 'kdfIterations',
          detail: kdfIterations?.toString() ?? '缺失',
        ),
      );
    }

    final String saltB64 = json['salt']?.toString() ?? '';
    if (_decodeBase64(saltB64)?.length != BackupConfig.saltLength) {
      issues.add(
        const BackupIssue(BackupIssueCode.saltInvalid, field: 'salt'),
      );
    }

    final String nonceB64 = json['nonce']?.toString() ?? '';
    if (_decodeBase64(nonceB64)?.length != BackupConfig.nonceLength) {
      issues.add(
        const BackupIssue(BackupIssueCode.nonceInvalid, field: 'nonce'),
      );
    }

    final int? cipherLength =
        json['cipherLength'] is int ? json['cipherLength'] as int : null;
    if (cipherLength == null || cipherLength <= 0) {
      issues.add(
        const BackupIssue(
          BackupIssueCode.cipherLengthInvalid,
          field: 'cipherLength',
        ),
      );
    }

    final String cipherSha256 =
        (json['cipherSha256']?.toString() ?? '').toLowerCase();
    if (!_hex64.hasMatch(cipherSha256)) {
      issues.add(
        const BackupIssue(
          BackupIssueCode.cipherSha256Invalid,
          field: 'cipherSha256',
        ),
      );
    }

    BackupCounts counts = const BackupCounts();
    final Object? rawCounts = json['counts'];
    if (rawCounts is! Map) {
      issues.add(
        const BackupIssue(BackupIssueCode.countsInvalid, field: 'counts'),
      );
    } else {
      final Map<String, dynamic> countMap =
          Map<String, dynamic>.from(rawCounts);
      final bool allNonNegative = countMap.values.every(
        (Object? v) => v is int && v >= 0,
      );
      if (!allNonNegative) {
        issues.add(
          const BackupIssue(
            BackupIssueCode.countsNegative,
            field: 'counts',
          ),
        );
      }
      counts = BackupCounts.fromJson(countMap);
    }

    if (issues.isNotEmpty) throw BackupFormatException(issues);

    return BackupManifest(
      formatVersion: formatVersion!,
      appName: appName,
      packageName: packageName,
      sourceVersion: sourceVersion,
      sourceVersionCode: sourceVersionCode ?? 0,
      dataSchemaVersion: dataSchemaVersion!,
      exportedAt: exportedAt!,
      scope: scope,
      encrypted: true,
      encryptionAlgorithm: encryptionAlgorithm,
      kdfAlgorithm: kdfAlgorithm,
      kdfIterations: kdfIterations!,
      saltB64: saltB64,
      nonceB64: nonceB64,
      cipherLength: cipherLength!,
      cipherSha256: cipherSha256,
      counts: counts,
    );
  }

  /// 供测试与契约校验使用：备份头必须恰好包含这些键。
  static const List<String> expectedKeys = <String>[
    'formatVersion',
    'appName',
    'packageName',
    'sourceVersion',
    'sourceVersionCode',
    'dataSchemaVersion',
    'exportedAt',
    'scope',
    'encrypted',
    'encryptionAlgorithm',
    'kdfAlgorithm',
    'kdfIterations',
    'salt',
    'nonce',
    'cipherLength',
    'cipherSha256',
    'counts',
  ];
}

List<int>? _decodeBase64(String raw) {
  if (raw.isEmpty) return null;
  try {
    return base64Decode(raw);
  } catch (_) {
    return null;
  }
}
