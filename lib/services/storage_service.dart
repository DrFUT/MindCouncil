import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/app_state.dart';

/// 本地持久化：整份 AppState 序列化为单个 JSON，写入 shared_preferences。
///
/// 选择单键整存的原因：本原型数据量很小，单键可避免多键之间出现
/// 「会议已写入但裁定未写入」这类不一致；App 重启后整体恢复。
class StorageService {
  /// 导入回滚日志键。只在「加密备份导入」这一次操作的前后被写入/清除，
  /// 用于把「写到一半失败」变成「要么全换、要么一点没变」。
  static const String journalKey = 'mind_council.import.journal.v1';

  Future<AppState?> load() async {
    final raw = await readRaw();
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return AppState.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      // 数据损坏时退回空状态，由 Controller 重新播种，而不是崩溃。
      return null;
    }
  }

  /// 原始 JSON 文本。导入前用它做快照，导出时也可用来核对「盘上那份」的条数。
  Future<String?> readRaw() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.storageKey);
  }

  Future<void> save(AppState state) async {
    await writeRaw(jsonEncode(state.toJson()));
  }

  Future<void> writeRaw(String raw) async {
    final prefs = await SharedPreferences.getInstance();
    final bool ok = await prefs.setString(AppConstants.storageKey, raw);
    if (!ok) {
      throw StateError('无法写入本地存储');
    }
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.storageKey);
  }

  /// ── 导入回滚日志 ───────────────────────────────────────
  Future<String?> readJournal() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(journalKey);
  }

  Future<void> writeJournal(String raw) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(journalKey, raw);
  }

  Future<void> clearJournal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(journalKey);
  }

  /// 启动时的最后防线：若发现上次「加密备份导入」留下了日志，
  /// 说明那次导入没有走完，把数据恢复成导入前的样子。
  ///
  /// 为什么放在这里而不是备份服务里：日志的键与主数据在同一个存储里，
  /// 恢复动作也只是一次普通写入，放在存储层才不会让 Controller 依赖备份服务。
  ///
  /// 返回是否发生了恢复（界面可据此提示「上次导入未完成，已恢复原数据」）。
  Future<bool> recoverJournalIfNeeded() async {
    final String? journal = await readJournal();
    if (journal == null) return false;
    try {
      if (journal.isEmpty) {
        await clear();
      } else {
        await writeRaw(journal);
      }
      await clearJournal();
      return true;
    } on Object {
      // 恢复失败就保留日志，下次启动再试；不阻断 App 启动。
      return false;
    }
  }
}
