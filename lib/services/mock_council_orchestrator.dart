import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/services/interfaces.dart';

/// 本地调度器：按议题类别与议员领域匹配参与者，并按复杂度决定轮数。
///
/// 「不能为了凑轮数强行辩论」：简单议题只有一轮独立分析 + 议长归纳，
/// 只有复杂议题才追加交叉质疑、补充质询、专家与委员会。
class MockCouncilOrchestrator implements CouncilOrchestrator {
  @override
  List<String> matchMembers({
    required String question,
    required List<CouncilMember> members,
    required List<String> preferredIds,
    required SessionComplexity complexity,
    required bool autoMatch,
    List<String> manualIds = const <String>[],
  }) {
    final active = members
        .where((m) => m.active && !m.isCore)
        .map((m) => m.id)
        .toList();

    if (!autoMatch && manualIds.isNotEmpty) {
      final picked = manualIds.where(active.contains).toList();
      if (picked.isNotEmpty) return picked;
      // 手动指定的议员若全部被暂停，则回退到自动匹配，避免出现空会议。
    }

    final result = <String>[];
    for (final id in preferredIds) {
      if (active.contains(id) && !result.contains(id)) result.add(id);
    }
    for (final id in active) {
      if (!result.contains(id)) result.add(id);
    }
    final cap = switch (complexity) {
      SessionComplexity.simple => 3,
      SessionComplexity.standard => 4,
      SessionComplexity.complex => 6,
    };
    return result.take(cap).toList();
  }

  @override
  SessionComplexity assessComplexity(String question, String scriptKey) {
    final q = question.trim();
    int score = 0;
    if (q.length >= 32) score++;
    if (q.length >= 60) score++;
    if (q.contains('还是') ||
        q.contains('对比') ||
        q.contains('同时') ||
        q.contains('如何兼顾') ||
        q.contains('但是') ||
        q.contains('不过')) {
      score++;
    }
    final questionMarks = '？?'
        .split('')
        .fold<int>(0, (sum, ch) => sum + ch.allMatches(q).length);
    if (questionMarks > 1) score++;
    if (q.contains('预算') && (q.contains('时间') || q.contains('计划'))) {
      score++;
    }

    if (scriptKey != 'generic' && score <= 1 && q.length <= 24) {
      return SessionComplexity.simple;
    }
    if (score >= 2) return SessionComplexity.complex;
    if (score == 1) return SessionComplexity.standard;
    return SessionComplexity.standard;
  }

  @override
  int roundsFor(SessionComplexity complexity) => switch (complexity) {
    SessionComplexity.simple => 1,
    SessionComplexity.standard => 2,
    SessionComplexity.complex => 3,
  };

  @override
  String chairLabel(InteractionMode mode) => mode.chairLabel;

  @override
  List<String> pickExperts({
    required String? suggestedExpertId,
    required List<Expert> experts,
    required SessionComplexity complexity,
    required String question,
  }) {
    if (complexity == SessionComplexity.simple) return <String>[];
    if (suggestedExpertId != null &&
        experts.any((e) => e.id == suggestedExpertId)) {
      return <String>[suggestedExpertId];
    }
    // custom 议题：按关键词邀请最相关的一位专家（同样是模拟邀请）。
    for (final e in experts) {
      if (e.relatedTopics.any((t) => question.contains(t))) {
        return <String>[e.id];
      }
    }
    if (complexity == SessionComplexity.complex) {
      return <String>[];
    }
    return <String>[];
  }

  @override
  Committee? pickCommittee({
    required String? committeeName,
    required List<Committee> committees,
    required SessionComplexity complexity,
  }) {
    if (complexity != SessionComplexity.complex || committeeName == null) {
      return null;
    }
    for (final c in committees) {
      if (c.name == committeeName) return c;
    }
    return null;
  }
}
