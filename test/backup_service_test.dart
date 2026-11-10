import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/models/backup_manifest.dart';
import 'package:mind_council/services/backup_crypto.dart';
import 'package:mind_council/services/backup_service.dart';
import 'package:mind_council/services/backup_validator.dart';

import 'support/backup_fixtures.dart';

/// 把已生成的备份拆成「头 + 密文」，便于构造各种被篡改的文件。
({BackupManifest manifest, Uint8List cipher}) split(BackupService service, Uint8List bytes) {
  final BackupManifest manifest = service.peek(bytes);
  final List<String> lines = utf8
      .decode(bytes)
      .split('\n')
      .map((String line) => line.trim())
      .where((String line) => line.isNotEmpty)
      .toList();
  return (manifest: manifest, cipher: base64Decode(lines[2]));
}

/// 用给定的头与密文重新拼一个容器（模拟攻击者改写头之后重新落盘）。
Uint8List rebuild(BackupService service, BackupManifest manifest, Uint8List cipher) =>
    Uint8List.fromList(utf8.encode(service.encodeContainer(manifest, cipher)));

/// 用任意载荷 + 任意条数声明，构造一个「头与载荷不一致」的备份文件。
Future<Uint8List> craft({
  required Map<String, dynamic> payload,
  required BackupCounts counts,
  String password = testPassword,
  BackupCrypto? crypto,
  int? manifestSchemaVersion,
}) async {
  final BackupCrypto c = crypto ?? fastCrypto();
  final BackupService service = BackupService(crypto: c);
  final Uint8List salt = c.newSalt();
  final Uint8List nonce = c.newNonce();
  BackupManifest make(int length, String hash) => BackupManifest(
    formatVersion: BackupConfig.formatVersion,
    appName: BackupConfig.appName,
    packageName: BackupConfig.packageName,
    sourceVersion: '0.4.0',
    sourceVersionCode: 5,
    dataSchemaVersion:
        manifestSchemaVersion ??
        (payload['state'] is Map &&
                payload['state']['schemaVersion'] is int
            ? payload['state']['schemaVersion'] as int
            : 2),
    exportedAt: DateTime.utc(2026, 2, 14, 7, 30),
    scope: BackupConfig.scopeFull,
    encrypted: true,
    encryptionAlgorithm: BackupConfig.encryptionAlgorithm,
    kdfAlgorithm: BackupConfig.kdfAlgorithm,
    kdfIterations: c.iterations,
    saltB64: base64Encode(salt),
    nonceB64: base64Encode(nonce),
    cipherLength: length,
    cipherSha256: hash,
    counts: counts,
  );
  final BackupManifest provisional = make(0, '');
  final BackupSealed sealed = await c.seal(
    plaintext: utf8.encode(jsonEncode(payload)),
    password: password,
    aad: provisional.aadBytes,
    salt: salt,
    nonce: nonce,
  );
  final BackupManifest finalManifest = make(
    sealed.cipherBytes.length,
    BackupService.sha256Hex(sealed.cipherBytes),
  );
  return rebuild(service, finalManifest, sealed.cipherBytes);
}

/// 按载荷内容算出真实条数，避免测试里手写数字写错。
BackupCounts countsOf(Map<String, dynamic> state) {
  int speeches = 0;
  int votes = 0;
  for (final Object? raw in (state['sessions'] as List<dynamic>? ?? <dynamic>[])) {
    final Map<String, dynamic> session = Map<String, dynamic>.from(raw! as Map);
    speeches += (session['speeches'] as List<dynamic>? ?? <dynamic>[]).length;
    votes += (session['votes'] as List<dynamic>? ?? <dynamic>[]).length;
  }
  int len(Object? value) => value is List ? value.length : 0;
  return BackupCounts(
    members: len(state['members']),
    experts: len(state['experts']),
    committees: len(state['committees']),
    sessions: len(state['sessions']),
    speeches: speeches,
    votes: votes,
    proposals: len(state['proposals']),
    decisions: len(state['decisions']),
  );
}

void main() {
  final BackupService service = BackupService(crypto: fastCrypto());

  group('导出与回读', () {
    test('导出后立刻回读，会议记录逐字段相同', () async {
      final BackupExportResult result = await service.export(
        state: sampleState(),
        aiConfig: sampleAiConfig(),
        password: testPassword,
        now: DateTime.utc(2026, 2, 14, 7, 30),
        versionCode: 5,
      );

      final BackupOpenResult opened = await service.open(
        bytes: result.bytes,
        password: testPassword,
      );

      expect(opened.isValid, isTrue, reason: opened.validation.summary);
      expect(
        deepEquals(opened.state!.toJson(), sampleState().toJson()),
        isTrue,
        reason: '加密往返不得丢失或改写任何字段',
      );
    });

    test('条数统计与真实内容一致', () async {
      final BackupExportResult result = await service.export(
        state: sampleState(),
        password: testPassword,
      );
      expect(result.counts.members, 2);
      expect(result.counts.experts, 1);
      expect(result.counts.committees, 1);
      expect(result.counts.sessions, 2);
      expect(result.counts.speeches, 4);
      expect(result.counts.votes, 3);
      expect(result.counts.proposals, 2);
      expect(result.counts.decisions, 1);
    });

    test('容器是三层文本结构，首行可人工确认', () async {
      final BackupExportResult result = await service.export(
        state: sampleState(),
        password: testPassword,
      );
      final List<String> lines = utf8
          .decode(result.bytes)
          .split('\n')
          .where((String line) => line.isNotEmpty)
          .toList();
      expect(lines.length, 3);
      expect(lines.first, 'MCBAK/1');
      expect(base64Decode(lines[1]).isNotEmpty, isTrue);
      expect(base64Decode(lines[2]).isNotEmpty, isTrue);
    });

    test('备份文件不含 API Key，也不含任何密钥字段名', () async {
      final BackupExportResult result = await service.export(
        state: sampleState(),
        aiConfig: sampleAiConfig(),
        password: testPassword,
      );
      // 明文与密文都不应出现密钥；明文根本不存在于文件里，密文是随机字节，
      // 但仍逐个检查，确保没有任何「顺手把密钥塞进载荷」的路径。
      final String cipherText = base64Encode(result.bytes);
      expect(cipherText.contains(forbiddenApiKey), isFalse);
      expect(cipherText.contains('apiKey'), isFalse);
      expect(cipherText.contains('api_key'), isFalse);
      expect(cipherText.contains('mind_council.api_key'), isFalse);

      // 解开后也不许有密钥字段。
      final BackupOpenResult opened = await service.open(
        bytes: result.bytes,
        password: testPassword,
      );
      final String plain = jsonEncode(opened.state!.toJson());
      expect(plain.contains('apiKey'), isFalse);
      expect(plain.contains('sk-'), isFalse);
    });

    test('两次导出产生不同的 salt / nonce / 字节', () async {
      final BackupExportResult a = await service.export(
        state: sampleState(),
        password: testPassword,
      );
      final BackupExportResult b = await service.export(
        state: sampleState(),
        password: testPassword,
      );
      expect(a.manifest.saltB64, isNot(b.manifest.saltB64));
      expect(a.manifest.nonceB64, isNot(b.manifest.nonceB64));
      expect(a.bytes, isNot(b.bytes));
    });

    test('导出文件名带时间戳与扩展名', () async {
      final BackupExportResult result = await service.export(
        state: sampleState(),
        password: testPassword,
        now: DateTime.utc(2026, 2, 14, 7, 30),
      );
      expect(result.fileName, startsWith('MindCouncil-'));
      expect(result.fileName, endsWith('.mcbak'));
    });

    test('空口令在导出阶段就被拒绝', () async {
      await expectLater(
        service.export(state: sampleState(), password: ''),
        throwsA(isA<BackupCryptoException>()),
      );
    });
  });

  group('被破坏或伪造的文件一律拒绝', () {
    late Uint8List good;

    setUp(() async {
      final BackupExportResult result = await service.export(
        state: sampleState(),
        password: testPassword,
      );
      good = result.bytes;
    });

    test('空文件', () {
      expect(
        () => service.peek(Uint8List(0)),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.fileEmpty,
          ),
        ),
      );
    });

    test('不是备份文件（魔数不对）', () {
      expect(
        () => service.peek(Uint8List.fromList(utf8.encode('hello world'))),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.magicMismatch,
          ),
        ),
      );
    });

    test('格式版本高于本版本', () {
      final List<String> lines = utf8.decode(good).split('\n');
      lines[0] = 'MCBAK/9';
      final Uint8List bad = Uint8List.fromList(utf8.encode(lines.join('\n')));
      expect(
        () => service.peek(bad),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.formatVersionUnsupported,
          ),
        ),
      );
    });

    test('头部损坏（不是 Base64）', () {
      final List<String> lines = utf8.decode(good).split('\n');
      lines[1] = '!!!not-base64!!!';
      final Uint8List bad = Uint8List.fromList(utf8.encode(lines.join('\n')));
      expect(
        () => service.peek(bad),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.headerNotBase64,
          ),
        ),
      );
    });

    test('声明未加密的备份被拒绝', () async {
      final local = split(service, good);
      final Map<String, dynamic> json = local.manifest.toJson();
      json['encrypted'] = false;
      expect(
        () => BackupManifest.parse(json),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) =>
                e.issues.map((BackupIssue i) => i.code),
            'codes',
            contains(BackupIssueCode.notEncrypted),
          ),
        ),
      );
    });

    test('密文被截断', () async {
      final List<String> lines = utf8.decode(good).split('\n');
      final Uint8List cipher = base64Decode(lines[2]);
      final Uint8List shortened = cipher.sublist(0, cipher.length - 4);
      lines[2] = base64Encode(shortened);
      final Uint8List bad = Uint8List.fromList(utf8.encode(lines.join('\n')));
      expect(
        () => service.peek(bad),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.cipherLengthInvalid,
          ),
        ),
      );
    });

    test('密文被改动但摘要同步伪造 → GCM 认证失败', () async {
      final local = split(service, good);
      final Uint8List tampered = Uint8List.fromList(local.cipher);
      tampered[tampered.length - 2] ^= 0x0F;
      // 攻击者能重算摘要（摘要不参与 AAD），但算不出 GCM 标签。
      final BackupManifest forged = BackupManifest(
        formatVersion: local.manifest.formatVersion,
        appName: local.manifest.appName,
        packageName: local.manifest.packageName,
        sourceVersion: local.manifest.sourceVersion,
        sourceVersionCode: local.manifest.sourceVersionCode,
        dataSchemaVersion: local.manifest.dataSchemaVersion,
        exportedAt: local.manifest.exportedAt,
        scope: local.manifest.scope,
        encrypted: true,
        encryptionAlgorithm: local.manifest.encryptionAlgorithm,
        kdfAlgorithm: local.manifest.kdfAlgorithm,
        kdfIterations: local.manifest.kdfIterations,
        saltB64: local.manifest.saltB64,
        nonceB64: local.manifest.nonceB64,
        cipherLength: tampered.length,
        cipherSha256: BackupService.sha256Hex(tampered),
        counts: local.manifest.counts,
      );
      final Uint8List bad = rebuild(service, forged, tampered);
      await expectLater(
        service.open(bytes: bad, password: testPassword),
        throwsA(isA<BackupCryptoException>()),
      );
    });

    test('篡改备份头里的条数 → 头已参与认证，解密即失败', () async {
      final local = split(service, good);
      final BackupManifest forged = BackupManifest(
        formatVersion: local.manifest.formatVersion,
        appName: local.manifest.appName,
        packageName: local.manifest.packageName,
        sourceVersion: local.manifest.sourceVersion,
        sourceVersionCode: local.manifest.sourceVersionCode,
        dataSchemaVersion: local.manifest.dataSchemaVersion,
        exportedAt: local.manifest.exportedAt,
        scope: local.manifest.scope,
        encrypted: true,
        encryptionAlgorithm: local.manifest.encryptionAlgorithm,
        kdfAlgorithm: local.manifest.kdfAlgorithm,
        kdfIterations: local.manifest.kdfIterations,
        saltB64: local.manifest.saltB64,
        nonceB64: local.manifest.nonceB64,
        cipherLength: local.manifest.cipherLength,
        cipherSha256: local.manifest.cipherSha256,
        counts: const BackupCounts(sessions: 999),
      );
      final Uint8List bad = rebuild(service, forged, local.cipher);
      await expectLater(
        service.open(bytes: bad, password: testPassword),
        throwsA(isA<BackupCryptoException>()),
      );
    });

    test('口令错误', () async {
      await expectLater(
        service.open(bytes: good, password: 'wrong-password-here'),
        throwsA(
          isA<BackupCryptoException>().having(
            (BackupCryptoException e) => e.failure,
            'failure',
            BackupCryptoFailure.decryptFailed,
          ),
        ),
      );
    });

    test('salt 长度被改成非法值', () {
      final local = split(service, good);
      final Map<String, dynamic> json = local.manifest.toJson();
      json['salt'] = base64Encode(<int>[1, 2, 3]);
      expect(
        () => BackupManifest.parse(json),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.saltInvalid,
          ),
        ),
      );
    });

    test('nonce 长度被改成非法值', () {
      final local = split(service, good);
      final Map<String, dynamic> json = local.manifest.toJson();
      json['nonce'] = base64Encode(<int>[1, 2, 3]);
      expect(
        () => BackupManifest.parse(json),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.nonceInvalid,
          ),
        ),
      );
    });

    test('备份来自其它应用（包名不同）', () {
      final local = split(service, good);
      final Map<String, dynamic> json = local.manifest.toJson();
      json['packageName'] = 'com.evil.app';
      expect(
        () => BackupManifest.parse(json),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.packageNameMismatch,
          ),
        ),
      );
    });

    test('文件超过体积上限时在解密前就被拒绝', () {
      final Uint8List huge = Uint8List(BackupConfig.maxFileBytes + 16);
      huge.setRange(0, 7, utf8.encode('MCBAK/1'));
      expect(
        () => service.peek(huge),
        throwsA(
          isA<BackupFormatException>().having(
            (BackupFormatException e) => e.issues.first.code,
            'code',
            BackupIssueCode.fileTooLarge,
          ),
        ),
      );
    });
  });

  group('载荷校验', () {
    Map<String, dynamic> stateJson() => sampleState().toJson();

    test('seeded=false 的备份被拒绝', () async {
      final Map<String, dynamic> payload = <String, dynamic>{
        'state': <String, dynamic>{'seeded': false},
      };
      final Uint8List bytes = await craft(
        payload: payload,
        counts: const BackupCounts(),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(opened.isValid, isFalse);
      expect(
        opened.validation.fatalIssues.map(
          (BackupValidationIssue i) => i.code,
        ),
        contains(BackupValidationCode.seededFalse),
      );
    });

    test('没有任何议员的状态被拒绝（否则下次启动会被重新播种覆盖）', () async {
      final Map<String, dynamic> s = stateJson();
      s['members'] = <dynamic>[];
      s['sessions'] = <dynamic>[];
      s['decisions'] = <dynamic>[];
      s['proposals'] = <dynamic>[];
      s['experts'] = <dynamic>[];
      s['committees'] = <dynamic>[];
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: const BackupCounts(),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(opened.isValid, isFalse);
      expect(
        opened.validation.fatalIssues.map(
          (BackupValidationIssue i) => i.code,
        ),
        contains(BackupValidationCode.membersEmpty),
      );
    });

    test('来自更高数据版本的备份被拒绝', () async {
      final Map<String, dynamic> s = stateJson();
      s['schemaVersion'] = 9;
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: countsOf(s),
        // 头声明「我是 v2」，载荷却写 v9：校验器必须看穿这个矛盾。
        manifestSchemaVersion: 2,
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(opened.isValid, isFalse);
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.payloadVersionUnsupported),
      );
    });

    test('会议 id 重复被拒绝', () async {
      final Map<String, dynamic> s = stateJson();
      final List<dynamic> sessions = s['sessions'] as List<dynamic>;
      sessions.add(Map<String, dynamic>.from(sessions.first as Map));
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: countsOf(s),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.duplicateSessionId),
      );
    });

    test('表决引用了本会议内不存在的发言', () async {
      final Map<String, dynamic> s = stateJson();
      final Map<String, dynamic> session =
          (s['sessions'] as List<dynamic>).first as Map<String, dynamic>;
      final List<dynamic> votes = session['votes'] as List<dynamic>;
      (votes.first as Map<String, dynamic>)['speechId'] = 'sp_not_exist';
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: countsOf(s),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.voteSpeechMissing),
      );
    });

    test('决议引用了不存在的会议', () async {
      final Map<String, dynamic> s = stateJson();
      final Map<String, dynamic> decision =
          (s['decisions'] as List<dynamic>).first as Map<String, dynamic>;
      decision['sessionId'] = 'ses_gone';
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: countsOf(s),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.decisionSessionMissing),
      );
    });

    test('提案引用了不存在的会议', () async {
      final Map<String, dynamic> s = stateJson();
      final Map<String, dynamic> proposal =
          (s['proposals'] as List<dynamic>).first as Map<String, dynamic>;
      proposal['sessionId'] = 'ses_gone';
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: countsOf(s),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.proposalSessionMissing),
      );
    });

    test('备份头声明的条数与载荷不一致', () async {
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': stateJson()},
        counts: const BackupCounts(sessions: 50),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.countsMismatch),
      );
    });

    test('形象标识里的路径穿越写法被拒绝', () async {
      final Map<String, dynamic> s = stateJson();
      final Map<String, dynamic> session =
          (s['sessions'] as List<dynamic>).first as Map<String, dynamic>;
      final List<dynamic> speeches = session['speeches'] as List<dynamic>;
      (speeches.first as Map<String, dynamic>)['artId'] = '../../etc/passwd';
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: countsOf(s),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.artIdInvalid),
      );
    });

    test('嵌套过深的内容被拒绝', () async {
      Object nested = 'end';
      for (int i = 0; i < BackupConfig.maxJsonDepth + 10; i++) {
        nested = <String, dynamic>{'n': nested};
      }
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': <String, dynamic>{'deep': nested}},
        counts: const BackupCounts(),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(
        opened.validation.fatalIssues
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.jsonTooDeep),
      );
    });

    test('历史引用缺失只告警，不阻止导入', () async {
      final Map<String, dynamic> s = stateJson();
      final Map<String, dynamic> session =
          (s['sessions'] as List<dynamic>).first as Map<String, dynamic>;
      session['participantIds'] = <String>['mem_custom', 'mem_deleted'];
      final Uint8List bytes = await craft(
        payload: <String, dynamic>{'state': s},
        counts: countsOf(s),
      );
      final BackupOpenResult opened = await service.open(
        bytes: bytes,
        password: testPassword,
      );
      expect(opened.isValid, isTrue, reason: opened.validation.summary);
      expect(
        opened.validation.warnings
            .map((BackupValidationIssue i) => i.code)
            .toList(),
        contains(BackupValidationCode.participantMissing),
      );
    });
  });
}
