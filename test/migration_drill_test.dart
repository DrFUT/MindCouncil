import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/services/backup_import_service.dart';
import 'package:mind_council/services/backup_service.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/storage_service.dart';

import 'support/backup_fixtures.dart';

/// 去掉「行政字段」后的状态快照，用于逐字段比对。
///
/// `lastUpdated` 在导入时一定会被写成导入时间（这是设计如此），
/// 除此之外的任何差异都属于数据损坏，必须让测试红。
Map<String, dynamic> comparable(Map<String, dynamic> json) {
  final Map<String, dynamic> copy = Map<String, dynamic>.from(json);
  copy.remove('lastUpdated');
  return copy;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('合成数据迁移演练：造数据 → 加密导出 → 模拟卸载 → 新装播种 → 导入 → 逐项比对', () async {
    final BackupService service = BackupService(crypto: fastCrypto());
    final StorageService storage = StorageService();

    // ── 阶段 1：在「旧版」里造出有代表性的数据 ────────────────
    // 不用手写 JSON，而是走真实的产品路径：init 播种 + createIssue + judgeSession，
    // 这样演练覆盖的是「用户真的会产生的数据」，不是测试臆造的结构。
    final CouncilController old = CouncilController();
    await old.init();
    expect(old.state.sessions.length, 3, reason: '首次启动应播种 3 场示例会议');

    final CouncilSession complex = await old.createIssue(
      question: '要不要在今年把房贷提前还掉一部分？\n'
          '补充：手上有 12 万，家庭月收入稳定。',
      mode: InteractionMode.councilor,
      complexityOverride: SessionComplexity.complex,
    );
    await old.judgeSession(complex.id, JudgmentType.adopt, '采纳：先留应急金再还。');

    final CouncilSession simple = await old.createIssue(
      question: '周末要不要报一个线上课程？',
      mode: InteractionMode.speaker,
      complexityOverride: SessionComplexity.simple,
    );
    await old.judgeSession(simple.id, JudgmentType.defer, '先放一放，等季度总结之后再说。');

    // 迁移前快照：包含议员改名、人格四维等「用户亲手改过」的内容。
    old.state.members.first.name = '主脑核心 · 零（改名验证）';
    old.state.members.first.speakingStyle = '简短、直接、先给结论';
    await storage.save(old.state);
    final Map<String, dynamic> before = comparable(old.state.toJson());

    final BackupExportResult exported = await service.export(
      state: old.state,
      password: testPassword,
      now: DateTime.utc(2026, 11, 10, 9),
    );
    expect(exported.bytes, isNotEmpty);

    // ── 阶段 2：模拟卸载 ─────────────────────────────────
    // Android 卸载会清掉 SharedPreferences 与 EncryptedSharedPreferences 里的全部键。
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    expect(await storage.readRaw(), isNull);

    // ── 阶段 3：新装首次启动 ─────────────────────────────
    // 关键风险点：首次启动会**重新播种**示例数据，此时用户会看到 3 场会议，
    // 很容易以为「数据还在」或「数据没了」。导入必须能把这个状态整体替换掉。
    final CouncilController fresh = CouncilController();
    await fresh.init();
    expect(
      fresh.state.sessions.length,
      3,
      reason: '新装会先播种示例数据，这是导入前必须覆盖掉的状态',
    );

    // ── 阶段 4：导入备份 ─────────────────────────────────
    final BackupOpenResult opened = await service.open(
      bytes: exported.bytes,
      password: testPassword,
    );
    expect(opened.isValid, isTrue, reason: opened.validation.summary);

    final BackupImportService importer = BackupImportService(storage: storage);
    final BackupImportReport report = await importer.apply(result: opened);
    await fresh.reloadFromStorage();

    // ── 阶段 5：逐项比对 ─────────────────────────────────
    expect(report.imported.sessions, 5);
    expect(report.replaced.sessions, 3);
    expect(
      deepEquals(comparable(fresh.state.toJson()), before),
      isTrue,
      reason: '迁移后的数据必须与迁移前逐字段相同（lastUpdated 除外）',
    );

    // 关键内容抽查：新造的两场会议、裁定原文、议员改名都在。
    final CouncilSession migratedComplex = fresh.state.sessions.firstWhere(
      (CouncilSession s) => s.id == complex.id,
    );
    expect(migratedComplex.judgment!.note, '采纳：先留应急金再还。');
    expect(migratedComplex.judgment!.type, JudgmentType.adopt);
    expect(migratedComplex.speeches.isNotEmpty, isTrue);
    expect(migratedComplex.question.contains('\n'), isTrue);

    final CouncilSession migratedSimple = fresh.state.sessions.firstWhere(
      (CouncilSession s) => s.id == simple.id,
    );
    expect(migratedSimple.judgment!.type, JudgmentType.defer);

    expect(
      fresh.state.members.first.name,
      '主脑核心 · 零（改名验证）',
    );
    expect(
      fresh.state.members.first.speakingStyle,
      '简短、直接、先给结论',
    );
    expect(
      fresh.state.decisions.map((Decision d) => d.sessionId).toList(),
      containsAll(<String>[complex.id, simple.id]),
    );

    // ── 阶段 6：再冷启动一次，确认不会被重新播种冲掉 ────────
    final CouncilController afterRestart = CouncilController();
    await afterRestart.init();
    expect(afterRestart.state.sessions.length, 5);
    expect(
      deepEquals(comparable(afterRestart.state.toJson()), before),
      isTrue,
      reason: '第二次冷启动后数据仍应完好：seeded=true 且 members 非空',
    );
    expect(afterRestart.state.schemaVersion, AppConstants.schemaVersion);
  });

  test('迁移后的状态满足「不会被重新播种」的两个前提', () async {
    final StorageService storage = StorageService();
    final BackupService service = BackupService(crypto: fastCrypto());
    final CouncilController old = CouncilController();
    await old.init();

    final BackupExportResult exported = await service.export(
      state: old.state,
      password: testPassword,
    );
    final BackupOpenResult opened = await service.open(
      bytes: exported.bytes,
      password: testPassword,
    );
    await BackupImportService(storage: storage).apply(result: opened);

    final json =
        jsonDecode((await storage.readRaw())!) as Map<String, dynamic>;
    expect(json['seeded'], isTrue);
    expect((json['members'] as List<dynamic>).isNotEmpty, isTrue);
    expect(json['schemaVersion'], AppConstants.schemaVersion);
  });

  test('导入后再导出，得到的是同一份数据的另一把锁（内容一致、密文不同）', () async {
    final BackupService service = BackupService(crypto: fastCrypto());
    final StorageService storage = StorageService();

    final CouncilController old = CouncilController();
    await old.init();

    final BackupExportResult first = await service.export(
      state: old.state,
      password: testPassword,
    );
    final BackupOpenResult opened = await service.open(
      bytes: first.bytes,
      password: testPassword,
    );
    await BackupImportService(storage: storage).apply(result: opened);

    final CouncilController fresh = CouncilController();
    await fresh.init();
    final BackupExportResult second = await service.export(
      state: fresh.state,
      password: testPassword,
    );

    expect(second.bytes, isNot(first.bytes));
    expect(second.counts, first.counts);
    final BackupOpenResult reopened = await service.open(
      bytes: second.bytes,
      password: testPassword,
    );
    expect(
      deepEquals(
        comparable(reopened.state!.toJson()),
        comparable(old.state.toJson()),
      ),
      isTrue,
    );
  });
}
