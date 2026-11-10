import 'dart:convert';

import 'package:mind_council/models/vote_record.dart';

/// 结构化表决解析器。
///
/// 设计原则：
/// 1. `vote` 只认模型输出的 `vote` 字段，绝不由 `position` / `reason` 文本推断；
/// 2. 任何格式错误都返回 [VoteRecord.fallback]，`parsed=false`、`vote=null`，
///    但原始响应与完整论证一字不丢；
/// 3. `reservation` 允许为空；`detailed_reasoning` 为空时用原始响应兜底；
/// 4. 不在解析阶段裁剪任何文本，字数兜底只发生在 UI 默认展示层。
class VoteRecordParser {
  const VoteRecordParser();

  VoteRecord parse({
    required String raw,
    required String memberId,
    required String speechId,
    String memberName = '',
    String memberRole = '',
    List<String> domains = const <String>[],
    String artId = 'core',
  }) {
    VoteRecord fallback() => VoteRecord.fallback(
      memberId: memberId,
      speechId: speechId,
      rawResponse: raw,
      memberName: memberName,
      memberRole: memberRole,
      domains: domains,
      artId: artId,
    );

    final object = _extractObject(raw);
    if (object == null) return fallback();

    final rawVote = object['vote'] ?? object['stance'] ?? object['vote_stance'];
    final vote = voteStanceFromId(rawVote?.toString());
    if (vote == null) return fallback();

    final position = _text(object['position'] ?? object['short_position']);
    final reason = _text(object['reason'] ?? object['core_reason']);
    if (position.isEmpty && reason.isEmpty) return fallback();

    final detailed = _text(
      object['detailed_reasoning'] ??
          object['detailedReasoning'] ??
          object['analysis'] ??
          object['full_analysis'],
    );
    final missingInfo = _text(
      object['missing_info'] ?? object['missingInfo'] ?? object['missing_information'],
    );

    return VoteRecord(
      memberId: memberId,
      speechId: speechId,
      rawResponse: raw,
      memberName: memberName,
      memberRole: memberRole,
      domains: domains,
      artId: artId,
      vote: vote,
      position: position,
      reason: reason,
      reservation: _text(object['reservation'] ?? object['reservations']),
      confidence: _text(object['confidence'] ?? object['confidence_level']).isEmpty
          ? '未评估'
          : _text(object['confidence'] ?? object['confidence_level']),
      missingInfo: missingInfo,
      // 完整论证缺失时退回原始响应，保证「解析失败也不丢原文」。
      detailedReasoning: detailed.isEmpty ? raw : detailed,
      parsed: true,
    );
  }

  /// 议长报告引用的正式表决结果，只取成功解析且带有明确立场的记录。
  List<VoteReference> references(List<VoteRecord> votes) => <VoteReference>[
    for (final record in votes)
      if (record.parsed && record.vote != null)
        VoteReference(
          memberName: record.memberName,
          vote: record.vote!,
          position: record.position,
        ),
  ];

  /// 结构化分歧判断：优先使用真实投票立场，不再只依赖发言标签。
  bool hasDissent({
    required List<VoteRecord> votes,
    required bool fallbackFromSpeeches,
  }) {
    final formal = votes.where((v) => v.parsed && v.vote != null).toList();
    if (formal.isEmpty) return fallbackFromSpeeches;
    return formal.any((v) => v.vote!.isDissent);
  }

  Map<String, dynamic>? _extractObject(String raw) {
    var text = raw.trim();
    final fenced = RegExp(
      r'^```(?:json|JSON)?\s*([\s\S]*?)\s*```$',
    ).firstMatch(text);
    if (fenced != null) text = fenced.group(1)!.trim();

    // 逐个尝试文本中的顶层 JSON 对象，兼容模型在 JSON 前后加解释文字。
    for (final candidate in _jsonCandidates(text)) {
      try {
        final decoded = jsonDecode(candidate);
        if (decoded is Map && decoded.containsKey('vote')) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        // 继续尝试下一个候选对象。
      }
    }
    return null;
  }

  Iterable<String> _jsonCandidates(String text) sync* {
    var start = -1;
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
        continue;
      }
      if (ch == '{') {
        if (depth == 0) start = i;
        depth++;
      } else if (ch == '}') {
        if (depth == 0) continue;
        depth--;
        if (depth == 0 && start >= 0) {
          yield text.substring(start, i + 1);
          start = -1;
        }
      }
    }
  }

  String _text(Object? value) {
    if (value == null) return '';
    if (value is List) {
      return value.map((e) => e.toString()).join('；').trim();
    }
    return value.toString().trim();
  }
}
