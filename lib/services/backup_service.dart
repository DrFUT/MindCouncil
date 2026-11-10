import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/backup_manifest.dart';
import 'package:mind_council/services/backup_crypto.dart';
import 'package:mind_council/services/backup_validator.dart';

/// 导出侧失败原因。导入侧的失败走 [BackupFormatException] /
/// [BackupCryptoException] / `BackupValidationResult`，不混在同一个类型里。
class BackupExportException implements Exception {
  const BackupExportException(this.message);

  final String message;

  @override
  String toString() => 'BackupExportException: $message';
}

/// 一次成功导出产出的全部事实。
class BackupExportResult {
  const BackupExportResult({
    required this.bytes,
    required this.manifest,
    required this.fileName,
  });

  final Uint8List bytes;
  final BackupManifest manifest;
  final String fileName;

  int get byteLength => bytes.length;

  BackupCounts get counts => manifest.counts;
}

/// 一次成功解密并校验的备份。
class BackupOpenResult {
  const BackupOpenResult({required this.manifest, required this.validation});

  final BackupManifest manifest;
  final BackupValidationResult validation;

  BackupCounts get counts => validation.counts;
  bool get isValid => validation.isValid;
  AppState? get state => validation.state;
}

/// `.mcbak` 容器的编解码 + 加密导出 / 解密读取。
///
/// 容器是纯文本三行结构，不依赖任何二进制打包库：
///
/// ```
/// MCBAK/1
/// <base64(备份头 JSON)>
/// <base64(密文 || GCM 标签)>
/// ```
///
/// 选文本而不是 zip/二进制的原因：
/// * 第一行人工可读，能一眼确认「这是主脑议会的备份」；
/// * 头部单独可读，可以先展示「来自 v0.3.0、导出于某时、共 N 场会议」再要口令；
/// * 不引入 archive 之类的新依赖，减少供应链面。
class BackupService {
  BackupService({
    this.crypto = const BackupCrypto(),
    this.validator = const BackupValidator(),
  });

  final BackupCrypto crypto;
  final BackupValidator validator;

  static const String _magicLine =
      '${BackupConfig.magic}/${BackupConfig.formatVersion}';

  /// 导出。整个流程是「组装 → 加密 → 写容器 → **立刻回读校验**」，
  /// 只有回读后的会话记录与内存里逐字段相等，才返回成功。
  Future<BackupExportResult> export({
    required AppState state,
    AiConfig? aiConfig,
    required String password,
    DateTime? now,
    int versionCode = 0,
  }) async {
    final DateTime exportedAt = (now ?? DateTime.now()).toUtc();
    final BackupCounts counts = countState(state);

    final Map<String, dynamic> payload = <String, dynamic>{
      'state': state.toJson(),
      if (aiConfig != null) 'aiConfig': aiConfig.toJson(),
    };
    final List<int> plaintext = utf8.encode(jsonEncode(payload));

    final Uint8List salt = crypto.newSalt();
    final Uint8List nonce = crypto.newNonce();

    // 先用「密文长度/摘要占位」的头算 AAD；这两个字段不参与认证
    // （见 BackupManifest.aadBytes 的说明），所以占位值与最终值产出的 AAD 完全相同。
    final BackupManifest provisional = BackupManifest(
      formatVersion: BackupConfig.formatVersion,
      appName: BackupConfig.appName,
      packageName: BackupConfig.packageName,
      sourceVersion: AppConstants.version,
      sourceVersionCode: versionCode,
      dataSchemaVersion: AppConstants.schemaVersion,
      exportedAt: exportedAt,
      scope: BackupConfig.scopeFull,
      encrypted: true,
      encryptionAlgorithm: BackupConfig.encryptionAlgorithm,
      kdfAlgorithm: BackupConfig.kdfAlgorithm,
      kdfIterations: crypto.iterations,
      saltB64: base64Encode(salt),
      nonceB64: base64Encode(nonce),
      cipherLength: 0,
      cipherSha256: '',
      counts: counts,
    );

    final BackupSealed sealed = await crypto.seal(
      plaintext: plaintext,
      password: password,
      aad: provisional.aadBytes,
      salt: salt,
      nonce: nonce,
    );

    final BackupManifest manifest = BackupManifest(
      formatVersion: provisional.formatVersion,
      appName: provisional.appName,
      packageName: provisional.packageName,
      sourceVersion: provisional.sourceVersion,
      sourceVersionCode: provisional.sourceVersionCode,
      dataSchemaVersion: provisional.dataSchemaVersion,
      exportedAt: provisional.exportedAt,
      scope: provisional.scope,
      encrypted: provisional.encrypted,
      encryptionAlgorithm: provisional.encryptionAlgorithm,
      kdfAlgorithm: provisional.kdfAlgorithm,
      kdfIterations: provisional.kdfIterations,
      saltB64: provisional.saltB64,
      nonceB64: provisional.nonceB64,
      cipherLength: sealed.cipherBytes.length,
      cipherSha256: sha256Hex(sealed.cipherBytes),
      counts: counts,
    );

    final Uint8List bytes = Uint8List.fromList(
      utf8.encode(encodeContainer(manifest, sealed.cipherBytes)),
    );

    if (bytes.length > BackupConfig.maxFileBytes) {
      throw BackupExportException(
        '备份体积 ${bytes.length} 字节，超出上限 ${BackupConfig.maxFileBytes} 字节。',
      );
    }

    // ── 自检：把刚写出的字节当成「别人的文件」重新打开一遍 ──
    // 这一步是「不允许凭自信宣布导出成功」的实现：解密、解析、逐字段比对，
    // 任何一项不符都判失败，而不是先弹「导出成功」再让用户自己发现文件坏了。
    final BackupOpenResult reopened = await open(
      bytes: bytes,
      password: password,
    );
    if (!reopened.isValid) {
      throw BackupExportException(
        '导出后的自检未通过：${reopened.validation.summary}',
      );
    }
    if (reopened.counts != counts) {
      throw BackupExportException(
        '导出后的自检未通过：记录条数与导出时不一致。',
      );
    }
    if (!deepEquals(
      reopened.state!.toJson(),
      state.toJson(),
    )) {
      throw BackupExportException(
        '导出后的自检未通过：回读的会议记录与导出前内容不一致。',
      );
    }

    return BackupExportResult(
      bytes: bytes,
      manifest: manifest,
      fileName: BackupConfig.suggestedFileName(exportedAt.toLocal()),
    );
  }

  /// 只读备份头，不解密。用于「先告诉用户这个文件是什么，再要口令」。
  BackupManifest peek(Uint8List bytes) => _decodeContainer(bytes).manifest;

  /// 解密 + 校验。口令错误、文件被篡改、结构不合法都会抛出或返回不通过，
  /// 调用方据此决定是否进入「覆盖确认」这一步。
  Future<BackupOpenResult> open({
    required Uint8List bytes,
    required String password,
  }) async {
    final _DecodedContainer container = _decodeContainer(bytes);
    final BackupManifest manifest = container.manifest;

    final Uint8List plaintext = await crypto.open(
      cipherBytes: container.cipherBytes,
      password: password,
      aad: manifest.aadBytes,
      salt: _requireLength(
        manifest.saltB64,
        BackupConfig.saltLength,
        'salt',
      ),
      nonce: _requireLength(
        manifest.nonceB64,
        BackupConfig.nonceLength,
        'nonce',
      ),
      kdfIterations: manifest.kdfIterations,
    );

    final BackupValidationResult validation = validator.validate(
      payloadBytes: plaintext,
      manifest: manifest,
    );
    return BackupOpenResult(manifest: manifest, validation: validation);
  }

  /// 生成容器文本。单独抽出来是为了让测试可以直接构造「被篡改的容器」。
  String encodeContainer(BackupManifest manifest, List<int> cipherBytes) {
    final String header = base64Encode(utf8.encode(jsonEncode(manifest.toJson())));
    final String body = base64Encode(cipherBytes);
    return '$_magicLine\n$header\n$body\n';
  }

  _DecodedContainer _decodeContainer(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw BackupFormatException(const <BackupIssue>[
        BackupIssue(BackupIssueCode.fileEmpty),
      ]);
    }
    if (bytes.length > BackupConfig.maxFileBytes) {
      throw BackupFormatException(const <BackupIssue>[
        BackupIssue(BackupIssueCode.fileTooLarge),
      ]);
    }

    final String text = utf8.decode(bytes, allowMalformed: true);
    final List<String> lines = text
        .split('\n')
        .map((String line) => line.trim())
        .toList();
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }

    if (lines.isEmpty || !lines.first.startsWith(BackupConfig.magic)) {
      throw BackupFormatException(const <BackupIssue>[
        BackupIssue(BackupIssueCode.magicMismatch),
      ]);
    }
    if (lines.first != _magicLine) {
      throw BackupFormatException(<BackupIssue>[
        BackupIssue(
          BackupIssueCode.formatVersionUnsupported,
          field: 'magic',
          detail: lines.first,
        ),
      ]);
    }
    if (lines.length < 3) {
      throw BackupFormatException(const <BackupIssue>[
        BackupIssue(BackupIssueCode.headerMissing),
      ]);
    }

    Object? headerJson;
    try {
      headerJson = jsonDecode(utf8.decode(base64Decode(lines[1])));
    } on Object {
      throw BackupFormatException(const <BackupIssue>[
        BackupIssue(BackupIssueCode.headerNotBase64),
      ]);
    }

    final BackupManifest manifest = BackupManifest.parse(headerJson);

    Uint8List cipherBytes;
    try {
      cipherBytes = base64Decode(lines.sublist(2).join());
    } on Object {
      throw const BackupCryptoException(BackupCryptoFailure.invalidParameters);
    }

    if (cipherBytes.length != manifest.cipherLength) {
      throw BackupFormatException(<BackupIssue>[
        BackupIssue(
          BackupIssueCode.cipherLengthInvalid,
          detail: '头声明 ${manifest.cipherLength} 字节，实际 ${cipherBytes.length} 字节',
        ),
      ]);
    }
    if (sha256Hex(cipherBytes) != manifest.cipherSha256) {
      throw BackupFormatException(const <BackupIssue>[
        BackupIssue(
          BackupIssueCode.cipherSha256Invalid,
          detail: '密文摘要与备份头不一致',
        ),
      ]);
    }

    return _DecodedContainer(manifest: manifest, cipherBytes: cipherBytes);
  }

  Uint8List _requireLength(String base64Text, int expected, String field) {
    final Uint8List decoded;
    try {
      decoded = base64Decode(base64Text);
    } on Object {
      throw BackupFormatException(<BackupIssue>[
        field == 'salt'
            ? const BackupIssue(BackupIssueCode.saltInvalid, field: 'salt')
            : const BackupIssue(BackupIssueCode.nonceInvalid, field: 'nonce'),
      ]);
    }
    if (decoded.length != expected) {
      throw BackupFormatException(<BackupIssue>[
        field == 'salt'
            ? const BackupIssue(BackupIssueCode.saltInvalid, field: 'salt')
            : const BackupIssue(BackupIssueCode.nonceInvalid, field: 'nonce'),
      ]);
    }
    return decoded;
  }

  /// 统计各容器条数。只统计「会被导出」的内容，因此与载荷一一对应。
  static BackupCounts countState(AppState state) {
    int speeches = 0;
    int votes = 0;
    for (final session in state.sessions) {
      speeches += session.speeches.length;
      votes += session.votes.length;
    }
    return BackupCounts(
      members: state.members.length,
      experts: state.experts.length,
      committees: state.committees.length,
      sessions: state.sessions.length,
      speeches: speeches,
      votes: votes,
      proposals: state.proposals.length,
      decisions: state.decisions.length,
    );
  }

  /// 十六进制 SHA-256。与更新器共用同一套语义（小写、无分隔符）。
  static String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();
}

class _DecodedContainer {
  const _DecodedContainer({required this.manifest, required this.cipherBytes});

  final BackupManifest manifest;
  final Uint8List cipherBytes;
}

/// 结构化深度比较：忽略 Map 键顺序，比较全部叶子值。
/// 用于「导出后回读，必须与导出前逐字段相同」这一条硬断言。
bool deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final Object? key in a.keys) {
      if (!b.containsKey(key)) return false;
      if (!deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
