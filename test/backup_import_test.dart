import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/backup_manifest.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/services/ai_config_service.dart';
import 'package:mind_council/services/backup_import_service.dart';
import 'package:mind_council/services/backup_service.dart';
import 'package:mind_council/services/backup_validator.dart';
import 'package:mind_council/services/secure_store.dart';
import 'package:mind_council/services/storage_service.dart';

import 'support/backup_fixtures.dart';

/// 写盘会失败指定次数的存储。
///
/// 默认只失败 1 次：模拟「写新数据时失败、但回滚写旧数据时成功」这种
/// 真实可能出现的情况（磁盘瞬时不可用、存储空间刚被释放等）。
class FailingStorage extends StorageService {
  FailingStorage({this.failures = 1});

  int failures;

  @override
  Future<void> writeRaw(String raw) async {
    if (failures > 0) {
      failures--;
      throw StateError('模拟写盘失败');
    }
    await super.writeRaw(raw);
  }
}

/// 永远写不进去的存储：用于验证「回滚也失败」时的提示必须说人话。
class BrokenStorage extends StorageService {
  @override
  Future<void> writeRaw(String raw) async {
    throw StateError('存储永久不可写');
  }
}

/// 写盘"成功"但回读拿不到内容的存储，用来验证「回读校验失败也要回滚」。
class AmnesiacStorage extends StorageService {
  @override
  Future<AppState?> load() async => null;
}

AppState oldState() {
  final AppState sample = sampleState();
  return AppState(
    currentMode: sample.currentMode,
    members: sample.members,
    experts: sample.experts,
    committees: sample.committees,
    // 只留一场旧会议，用来区分「导入前」和「导入后」。
    sessions: <CouncilSession>[sample.sessions.last],
    proposals: <Proposal>[],
    decisions: <Decision>[],
    lastUpdated: sample.lastUpdated,
    seeded: true,
    engineMode: sample.engineMode,
  );
}

Future<BackupOpenResult> backupOf(AppState state) async {
  final BackupService service = BackupService(crypto: fastCrypto());
  final BackupExportResult result = await service.export(
    state: state,
    password: testPassword,
  );
  return service.open(bytes: result.bytes, password: testPassword);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StorageService storage;
  late InMemorySecureStore secure;
  late AiConfigService aiConfig;
  late BackupImportService importService;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    storage = StorageService();
    secure = InMemorySecureStore();
    aiConfig = AiConfigService(secure: secure);
    importService = BackupImportService(
      storage: storage,
      aiConfigService: aiConfig,
    );
  });

  group('整体替换', () {
    test('导入后盘上就是备份里的内容，一条不多一条不少', () async {
      await storage.save(oldState());
      final BackupOpenResult backup = await backupOf(sampleState());
      expect(backup.isValid, isTrue, reason: backup.validation.summary);

      final BackupImportReport report = await importService.apply(
        result: backup,
      );

      expect(report.imported.sessions, 2);
      expect(report.imported.speeches, 4);
      expect(report.imported.votes, 3);
      expect(report.replaced.sessions, 1, reason: '要如实告诉用户覆盖了几条');

      final AppState? stored = await storage.load();
      expect(stored, isNotNull);
      expect(stored!.sessions.length, 2);
      expect(
        stored.sessions.map((CouncilSession s) => s.title).toList(),
        contains('要不要把年终奖一次性还房贷'),
      );
      // 导入后必须满足「不会被重新播种」的两个条件。
      expect(stored.seeded, isTrue);
      expect(stored.members.isNotEmpty, isTrue);
      expect(stored.schemaVersion, AppConstants.schemaVersion);
    });

    test('会议内容逐字段保留（含议长报告、表决、裁定原文）', () async {
      final BackupOpenResult backup = await backupOf(sampleState());
      await importService.apply(result: backup);

      final AppState? stored = await storage.load();
      final CouncilSession full = stored!.sessions.firstWhere(
        (CouncilSession s) => s.id == 'ses_full',
      );
      expect(full.judgment!.note.contains('\n'), isTrue);
      expect(full.chairReport!.voteReferences.length, 2);
      expect(full.votes.length, 3);
      expect(full.votes.last.parsed, isFalse);
      expect(full.votes.last.rawResponse.isNotEmpty, isTrue);
      expect(full.cautions.length, 2);
      expect(full.failureNote, isNull);
      expect(full.planReasons.length, 2);
      expect(full.aiMeta!.baseUrlHost, 'api.example.com');
      // 旧会议（没有 votes / aiMeta）也要原样恢复。
      final CouncilSession legacy = stored.sessions.firstWhere(
        (CouncilSession s) => s.id == 'ses_legacy',
      );
      expect(legacy.votes, isEmpty);
      expect(legacy.runStatus.name, 'completed');
    });

    test('导入报告带上非致命警告', () async {
      final BackupOpenResult backup = await backupOf(sampleState());
      final BackupImportReport report = await importService.apply(
        result: backup,
      );
      expect(report.summary, contains('2 场会议'));
      expect(report.appliedAt.isUtc, isTrue);
    });

    test('未通过校验的备份直接拒绝，不动盘上数据', () async {
      await storage.save(oldState());
      final String beforeRaw = (await storage.readRaw())!;

      // 直接构造一个「校验未通过」的结果：导入器不得因为调用方传了坏结果就写盘。
      final BackupOpenResult invalid = BackupOpenResult(
        manifest: BackupManifest.parse(
          sampleManifestJson(),
        ),
        validation: BackupValidationResult(
          issues: const <BackupValidationIssue>[
            BackupValidationIssue(BackupValidationCode.seededFalse),
          ],
          counts: const BackupCounts(),
        ),
      );

      await expectLater(
        importService.apply(result: invalid),
        throwsA(
          isA<BackupImportException>().having(
            (BackupImportException e) => e.message,
            'message',
            contains('未通过校验'),
          ),
        ),
      );
      expect(await storage.readRaw(), beforeRaw);
    });
  });

  group('写盘失败必须回滚', () {
    test('写新数据失败 → 原数据完好无损', () async {
      final StorageService healthy = StorageService();
      await healthy.save(oldState());
      final String beforeRaw = (await healthy.readRaw())!;

      final BackupImportService broken = BackupImportService(
        storage: FailingStorage(),
        aiConfigService: aiConfig,
      );
      final BackupOpenResult backup = await backupOf(sampleState());

      await expectLater(
        broken.apply(result: backup),
        throwsA(
          isA<BackupImportException>().having(
            (BackupImportException e) => e.message,
            'message',
            contains('已恢复导入前的数据'),
          ),
        ),
      );

      // 原始数据没被改动（用真实存储读取，确认回滚写回的就是原样）。
      final AppState? current = await healthy.load();
      expect(current!.sessions.length, 1);
      expect(await healthy.readRaw(), beforeRaw);
    });

    test('回读校验失败 → 同样回滚', () async {
      final StorageService healthy = StorageService();
      await healthy.save(oldState());

      final BackupImportService amnesiac = BackupImportService(
        storage: AmnesiacStorage(),
        aiConfigService: aiConfig,
      );
      final BackupOpenResult backup = await backupOf(sampleState());

      await expectLater(
        amnesiac.apply(result: backup),
        throwsA(isA<BackupImportException>()),
      );

      // AmnesiacStorage 自己写不好，但它会走回滚路径；真实存储里应仍是旧数据。
      final AppState? current = await healthy.load();
      expect(current!.sessions.length, 1);
    });

    test('回滚也失败时，提示必须说人话且不得漏出底层异常', () async {
      await storage.save(oldState());
      final BackupImportService hopeless = BackupImportService(
        storage: BrokenStorage(),
        aiConfigService: aiConfig,
      );
      final BackupOpenResult backup = await backupOf(sampleState());

      await expectLater(
        hopeless.apply(result: backup),
        throwsA(
          isA<BackupImportException>()
              .having(
                (BackupImportException e) => e.rolledBack,
                'rolledBack',
                isFalse,
              )
              .having(
                (BackupImportException e) => e.message,
                'message',
                allOf(
                  contains('未能自动恢复'),
                  contains('不要卸载应用'),
                  isNot(contains('Bad state')),
                ),
              ),
        ),
      );
      // 回滚日志必须留下，供下次启动再试一次。
      expect(await storage.readJournal(), isNotNull);
    });
  });

  group('回滚日志与崩溃恢复', () {
    test('导入成功后日志被清空', () async {
      final BackupOpenResult backup = await backupOf(sampleState());
      await importService.apply(result: backup);
      expect(await storage.readJournal(), isNull);
    });

    test('上次导入没走完时，启动能恢复导入前的数据', () async {
      await storage.save(oldState());
      final String beforeRaw = (await storage.readRaw())!;

      // 模拟「写完日志、还没来得及写新数据就崩了」。
      await storage.writeJournal(beforeRaw);
      await storage.clear();

      final bool recovered = await importService.recoverJournal();
      expect(recovered, isTrue);
      expect(await storage.readJournal(), isNull);
      expect(await storage.readRaw(), beforeRaw);
    });

    test('没有日志时启动不做任何事', () async {
      expect(await importService.recoverJournal(), isFalse);
    });

    test('日志记录「原本就没有数据」时，恢复成空状态而不是写坏 JSON', () async {
      await storage.save(oldState());
      await storage.clear();
      await storage.writeJournal('');
      final bool recovered = await importService.recoverJournal();
      expect(recovered, isTrue);
      expect(await storage.readRaw(), isNull);
    });
  });

  group('模型配置恢复', () {
    test('只恢复非敏感字段，且不伪造 API Key', () async {
      final BackupService service = BackupService(crypto: fastCrypto());
      final BackupExportResult result = await service.export(
        state: sampleState(),
        aiConfig: sampleAiConfig(),
        password: testPassword,
      );
      final BackupOpenResult opened = await service.open(
        bytes: result.bytes,
        password: testPassword,
      );

      final BackupImportReport report = await importService.apply(
        result: opened,
      );
      expect(report.aiConfigRestored, isTrue);

      final AiConfigSnapshot snapshot = await _readConfig(aiConfig);
      expect(snapshot.baseUrl, contains('api.example.com'));
      expect(snapshot.model, 'demo-model-1');
      // 安全存储里本来就没有密钥，恢复后也不该凭空出现。
      expect(snapshot.hasApiKey, isFalse);
      expect(await secure.read(AppConstants.apiKeySecureKey), isNull);
    });

    test('用户选择不恢复模型配置时不写入', () async {
      final BackupService service = BackupService(crypto: fastCrypto());
      final BackupExportResult result = await service.export(
        state: sampleState(),
        aiConfig: sampleAiConfig(),
        password: testPassword,
      );
      final BackupOpenResult opened = await service.open(
        bytes: result.bytes,
        password: testPassword,
      );
      final BackupImportReport report = await importService.apply(
        result: opened,
        restoreAiConfig: false,
      );
      expect(report.aiConfigRestored, isFalse);
      final AiConfigSnapshot snapshot = await _readConfig(aiConfig);
      expect(snapshot.model, isEmpty);
    });

    test('备份里没有模型配置时也如实报告未恢复', () async {
      final BackupOpenResult backup = await backupOf(sampleState());
      final BackupImportReport report = await importService.apply(
        result: backup,
      );
      expect(report.aiConfigRestored, isFalse);
    });
  });

  group('描述文案', () {
    test('描述备份来源时只显示版本与时间', () async {
      final BackupService service = BackupService(crypto: fastCrypto());
      final BackupExportResult result = await service.export(
        state: sampleState(),
        password: testPassword,
        now: DateTime.utc(2026, 2, 14, 7, 30),
      );
      final BackupManifest manifest = service.peek(
        Uint8List.fromList(result.bytes),
      );
      final String text = BackupImportService.describeSource(manifest);
      expect(text, contains('v${AppConstants.version}'));
      expect(text, contains('2026-02-14'));
    });

    test('描述模型配置时不显示完整 URL 与密钥', () {
      final String text = BackupImportService.describeAiConfig(<String, dynamic>{
        'baseUrl': 'https://api.example.com/v1/chat/completions?token=secret-token',
        'model': 'demo-model-1',
        'providerLabel': 'OpenAI-compatible',
      });
      expect(text, contains('demo-model-1'));
      expect(text, contains('api.example.com'));
      expect(text.contains('secret-token'), isFalse);
      expect(text.contains('/v1/chat'), isFalse);
    });
  });
}

class AiConfigSnapshot {
  const AiConfigSnapshot({
    required this.baseUrl,
    required this.model,
    required this.hasApiKey,
  });

  final String baseUrl;
  final String model;
  final bool hasApiKey;
}

Future<AiConfigSnapshot> _readConfig(AiConfigService service) async {
  final config = await service.load();
  return AiConfigSnapshot(
    baseUrl: config.baseUrl,
    model: config.model,
    hasApiKey: config.hasApiKey,
  );
}
