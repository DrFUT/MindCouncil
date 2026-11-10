import 'dart:convert';

import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/backup_manifest.dart';
import 'package:mind_council/services/ai_config_service.dart';
import 'package:mind_council/services/backup_service.dart';
import 'package:mind_council/services/backup_validator.dart';
import 'package:mind_council/services/storage_service.dart';

/// 导入失败原因。与「备份文件本身不合法」分开：这里说的是「写盘这一步失败了」。
class BackupImportException implements Exception {
  const BackupImportException(
    this.message, {
    this.rolledBack = true,
    this.cause,
  });

  /// 面向用户的中文说明。**不含**底层异常原文——用户不需要看到 `Bad state`。
  final String message;

  /// 是否已成功把原数据写回。`false` 意味着回滚也失败了，必须大声告诉用户。
  final bool rolledBack;

  /// 底层异常，只用于日志与测试断言，不进入界面文案。
  final Object? cause;

  @override
  String toString() =>
      'BackupImportException(rolledBack: $rolledBack): $message'
      '${cause == null ? '' : ' cause=$cause'}';
}

/// 一次导入的完整结果，用于界面上的导入报告。
class BackupImportReport {
  const BackupImportReport({
    required this.imported,
    required this.replaced,
    required this.warnings,
    required this.aiConfigRestored,
    required this.appliedAt,
  });

  /// 备份里带来的条数。
  final BackupCounts imported;

  /// 被覆盖掉的原有条数（让用户知道「刚才没了的是什么」）。
  final BackupCounts replaced;

  /// 非致命问题：议员被删过导致的历史引用悬空等。
  final List<BackupValidationIssue> warnings;

  final bool aiConfigRestored;
  final DateTime appliedAt;

  String get summary =>
      '已恢复 ${imported.sessions} 场会议、${imported.speeches} 条发言、'
      '${imported.votes} 份表决、${imported.decisions} 条决议、'
      '${imported.proposals} 个提案、${imported.members} 位议员。';
}

/// 把「已解密并校验通过的备份」写进本地存储。
///
/// 语义只有一种：**整体替换**。不做合并，也不做「ID 冲突就重新编号」——
/// 那类静默改写会让「这条发言是谁说的」变得不可信，比丢数据更难发现。
/// 完整理由见 docs/migration/DATA_INVENTORY.md 第 8 节。
///
/// 原子性靠三步保证：
/// 1. 写盘前把**当前**原始 JSON 存进回滚日志；
/// 2. 写入新状态后重新读出，与新状态逐字段比对；
/// 3. 任何一步失败 → 用日志写回原数据 → 清除日志。
class BackupImportService {
  BackupImportService({
    StorageService? storage,
    AiConfigService? aiConfigService,
  }) : _storage = storage ?? StorageService(),
       _aiConfig = aiConfigService ?? AiConfigService();

  final StorageService _storage;
  final AiConfigService _aiConfig;

  /// 应用一个已通过校验的备份。
  ///
  /// [restoreAiConfig] 为 false 时只恢复会议数据，不动模型配置。
  Future<BackupImportReport> apply({
    required BackupOpenResult result,
    bool restoreAiConfig = true,
    DateTime? now,
  }) async {
    if (!result.isValid || result.state == null) {
      throw BackupImportException(
        '备份未通过校验，拒绝导入：${result.validation.summary}',
        rolledBack: true,
      );
    }

    final DateTime appliedAt = (now ?? DateTime.now()).toUtc();
    final AppState incoming = result.state!;

    // 条数必须与备份头一致——校验器已经核对过，这里再做一次「最后一道闸」，
    // 防止校验器与导入器之间被插入别的逻辑。
    final BackupCounts expected = result.manifest.counts;
    final BackupCounts actual = BackupService.countState(incoming);
    if (actual != expected) {
      throw const BackupImportException(
        '备份条数与备份头声明不一致，拒绝导入。',
        rolledBack: true,
      );
    }

    // 导入后的版本标记：数据结构版本对齐到当前 App，
    // seeded 必须为 true，否则下次启动会被重新播种覆盖。
    final AppState next = AppState(
      currentMode: incoming.currentMode,
      members: incoming.members,
      experts: incoming.experts,
      committees: incoming.committees,
      sessions: incoming.sessions,
      proposals: incoming.proposals,
      decisions: incoming.decisions,
      lastUpdated: appliedAt,
      schemaVersion: AppConstants.schemaVersion,
      seeded: true,
      engineMode: incoming.engineMode,
    );

    final BackupCounts replaced = await _currentCounts();

    final String? previousRaw = await _storage.readRaw();
    await _storage.writeJournal(previousRaw ?? '');

    try {
      await _storage.writeRaw(jsonEncode(next.toJson()));
    } on Object catch (error) {
      throw await _failWithRollback(previousRaw, '写入会议记录失败', error);
    }

    // 回读比对：确认盘上那份真的就是刚才写进去的那份。
    final AppState? reloaded = await _storage.load();
    if (reloaded == null ||
        !deepEquals(reloaded.toJson(), next.toJson())) {
      throw await _failWithRollback(previousRaw, '写入后回读校验失败', null);
    }

    bool aiConfigRestored = false;
    if (restoreAiConfig && result.validation.aiConfig != null) {
      try {
        await _aiConfig.restoreImported(result.validation.aiConfig!);
        aiConfigRestored = true;
      } on Object {
        // 模型配置恢复失败不影响会议数据，也不回滚——如实标记未恢复即可。
        aiConfigRestored = false;
      }
    }

    await _storage.clearJournal();

    return BackupImportReport(
      imported: actual,
      replaced: replaced,
      warnings: result.validation.warnings,
      aiConfigRestored: aiConfigRestored,
      appliedAt: appliedAt,
    );
  }

  /// 读取当前状态条数，用于报告里的「覆盖了 N 场会议」。
  Future<BackupCounts> _currentCounts() async {
    final AppState? current = await _storage.load();
    if (current == null) return const BackupCounts();
    return BackupService.countState(current);
  }

  /// 回滚 + 组装异常。
  ///
  /// 关键点：**回滚自己失败时也必须抛 [BackupImportException]**，不能把底层的
  /// `StateError` 原样漏给用户——那样界面只会显示一句「Bad state」，
  /// 而用户真正需要知道的是「原数据没恢复成功，先别卸载应用」。
  Future<BackupImportException> _failWithRollback(
    String? previousRaw,
    String what,
    Object? cause,
  ) async {
    bool rolledBack = true;
    try {
      if (previousRaw == null) {
        await _storage.clear();
      } else {
        await _storage.writeRaw(previousRaw);
      }
      await _storage.clearJournal();
    } on Object {
      // 回滚失败时**保留日志**：下次启动 recoverJournal() 还会再试一次。
      rolledBack = false;
    }

    if (rolledBack) {
      return BackupImportException(
        '$what，已恢复导入前的数据。',
        cause: cause,
      );
    }
    return BackupImportException(
      '$what，而且原数据未能自动恢复。'
      '请不要卸载应用，下次启动时会再尝试恢复一次；'
      '你也可以先用最近一次导出的备份文件重新导入。',
      rolledBack: false,
      cause: cause,
    );
  }

  /// 启动时的最后防线：委托给存储层做真正的恢复动作。
  ///
  /// 返回是否发生了恢复（UI 可据此提示「上次导入未完成，已恢复原数据」）。
  Future<bool> recoverJournal() => _storage.recoverJournalIfNeeded();

  /// 备份文件大小是否在允许范围内。超限直接拒绝，不进入解密。
  static bool isSizeAcceptable(int byteLength) =>
      byteLength > 0 && byteLength <= BackupConfig.maxFileBytes;

  /// 供界面展示：备份来源描述。
  static String describeSource(BackupManifest manifest) {
    final DateTime local = manifest.exportedAt.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final String when =
        '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
    return 'v${manifest.sourceVersion} · $when 导出';
  }

  /// 供界面展示：备份里的模型配置摘要（不含密钥，也不显示完整 URL）。
  static String describeAiConfig(Map<String, dynamic>? json) {
    if (json == null) return '无';
    final AiConfig config = AiConfig.fromJson(json);
    if (config.model.trim().isEmpty) return '未配置模型';
    return '${config.providerLabel} · ${config.model} · ${config.safeHost}';
  }
}
