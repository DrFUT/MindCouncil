import 'dart:convert';

import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';

/// 议长结构化报告解析器。
///
/// 模型输出无效时抛出 [ModelException]（invalidResponse），由执行器标记为
/// 「议事未完成」，绝不生成一份看起来完整的假总结。
/// 解析后还会做程序化校正：不伪造共识、补齐未解决分歧、标注待验证判断。
class ChairReportParser {
  const ChairReportParser();

  ChairReport parse(
    String raw, {
    required List<Speech> speeches,
    required List<String> dissentNotes,
    List<VoteRecord> votes = const <VoteRecord>[],
  }) {
    final base = ChairReport.fromJson(_extractObject(raw));
    if (!base.hasStructure) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '议长输出缺少议题概述或建议，无法形成有效报告。',
      );
    }

    // v0.2.1：优先使用真实结构化表决立场判断分歧，不再只依赖从发言文本
    // 推断出来的 SpeechStance。旧报告（没有 votes）回退到原逻辑。
    final formalVotes = votes
        .where((VoteRecord v) => v.parsed && v.vote != null)
        .toList();
    final hasDissent = formalVotes.isEmpty
        ? speeches.any(
            (s) =>
                !s.isUser &&
                !s.isChair &&
                (s.stance == SpeechStance.oppose ||
                    s.stance == SpeechStance.question ||
                    s.stance == SpeechStance.supplement),
          )
        : formalVotes.any((VoteRecord v) => v.vote!.isDissent);
    final consensus = List<String>.from(base.consensus);
    final unresolved = List<String>.from(base.unresolved);
    final speculations = List<String>.from(base.speculations);

    if (hasDissent) {
      if (unresolved.isEmpty) {
        unresolved.add(
          '模型未列出未解决分歧；会议记录中仍存在反对 / 质疑 / 补充意见，需人工复核。',
        );
      }
      final overclaimed = consensus
          .where(
            (c) =>
                c.contains('一致') ||
                c.contains('全体') ||
                c.contains('所有人都') ||
                c.contains('达成共识'),
          )
          .toList();
      for (final claim in overclaimed) {
        consensus.remove(claim);
        unresolved.add(
          '模型曾表述「$claim」，但记录中存在不同意见，该项未被确认为共识（待人工复核）。',
        );
      }
    }

    for (final note in dissentNotes) {
      if (!unresolved.contains(note)) unresolved.add(note);
    }
    for (final gap in base.evidenceGaps) {
      final marked = gap.contains('待验证') ? gap : '$gap（待验证）';
      if (!speculations.contains(marked)) speculations.add(marked);
    }

    final voteReferences = <VoteReference>[
      for (final record in formalVotes)
        VoteReference(
          memberName: record.memberName,
          vote: record.vote!,
          position: record.position,
        ),
    ];
    final json = base.toJson()
      ..['consensus'] = consensus
      ..['unresolved'] = unresolved
      ..['speculations'] = speculations
      ..['voteReferences'] = voteReferences
          .map((VoteReference e) => e.toJson())
          .toList();
    return ChairReport.fromJson(json);
  }

  Map<String, dynamic> _extractObject(String raw) {
    var text = raw.trim();
    // 兼容模型自行包上的 ```json 代码块。
    final fenced = RegExp(
      r'^```(?:json|JSON)?\s*([\s\S]*?)\s*```$',
    ).firstMatch(text);
    if (fenced != null) text = fenced.group(1)!.trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '议长输出中没有 JSON 对象。',
      );
    }
    try {
      final decoded = jsonDecode(text.substring(start, end + 1));
      if (decoded is! Map) {
        throw const ModelException(
          ModelErrorKind.invalidResponse,
          '议长输出根节点不是对象。',
        );
      }
      return Map<String, dynamic>.from(decoded);
    } on ModelException {
      rethrow;
    } catch (_) {
      throw const ModelException(
        ModelErrorKind.invalidResponse,
        '议长输出不是合法 JSON。',
      );
    }
  }
}
