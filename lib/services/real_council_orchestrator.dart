import 'dart:math' as math;

import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/services/interfaces.dart';

/// 真实 AI 议事调度器。
///
/// 与 v0.1.0 的 Mock 调度器并存，复用同一个 CouncilOrchestrator 接口。
/// 三条硬规则：
/// 1. 不为凑人数强行召集议员：只召集题面命中的专业领域 + 必要的监察角色；
/// 2. 不为凑轮数强制辩论：简单议题 1 轮独立分析即结束；
/// 3. 复杂 / 风险议题才邀请专家、成立委员会、安排补充研究。
class RealCouncilOrchestrator implements CouncilOrchestrator {
  const RealCouncilOrchestrator();

  static const Map<String, List<String>> domainHints = <String, List<String>>{
    'finance': <String>[
      '预算', '价格', '成本', '花费', '费用', '购买', '买', '钱',
      '性价比', '支出', '投资', '贵', '省钱', '分期',
    ],
    'strategy': <String>[
      '规划', '长期', '目标', '未来', '方向', '职业', '学习', '计划',
      '发展', '战略', '选择', '考研', '升学', '路径',
    ],
    'life': <String>[
      '生活', '旅行', '旅游', '休息', '健康', '时间', '体验', '累',
      '放松', '作息', '家里', '睡眠', '去哪',
    ],
    'tech': <String>[
      '技术', '系统', '代码', '设备', '电脑', '手机', '软件', '配置',
      '性能', '数据', '模型', 'API', '服务器', '开发',
    ],
    'inspector': <String>[
      '风险', '证据', '漏洞', '合规', '安全', '假设', '核实', '可靠',
      '真的', '保证', '法律', '合同', '隐私',
    ],
    'social': <String>[
      '沟通', '关系', '团队', '家人', '朋友', '同事', '情绪', '感受',
      '协商', '合作', '父母',
    ],
  };

  Map<String, int> domainScores(String question) {
    final scores = <String, int>{};
    for (final entry in domainHints.entries) {
      var hits = 0;
      for (final word in entry.value) {
        if (question.contains(word)) hits++;
      }
      if (hits > 0) scores[entry.key] = hits;
    }
    return scores;
  }

  /// 生成一次完整议事计划（参与者 / 专家 / 委员会 / 轮数 / 研究 / 预算）。
  DeliberationPlan plan({
    required String question,
    required List<CouncilMember> members,
    required List<Expert> experts,
    required List<Committee> committees,
    required InteractionMode mode,
    bool autoMatch = true,
    List<String> manualIds = const <String>[],
    SessionComplexity? complexityOverride,
    Duration? perCallTimeout,
  }) {
    final scores = domainScores(question);
    final riskFlagged = _riskFlagged(question, scores);
    final complexity =
        complexityOverride ?? assessComplexity(question, 'generic');
    final domains = scores.keys.toList()
      ..sort((a, b) => (scores[b] ?? 0).compareTo(scores[a] ?? 0));

    final participantIds = _selectMembers(
      question: question,
      members: members,
      preferredIds: domains,
      complexity: complexity,
      autoMatch: autoMatch,
      manualIds: manualIds,
      riskFlagged: riskFlagged,
    );
    final rounds = roundsFor(complexity);
    final needResearch = complexity == SessionComplexity.complex &&
        (riskFlagged || domains.length >= 3);

    final expertIds = complexity == SessionComplexity.complex
        ? pickExperts(
            suggestedExpertId: null,
            experts: experts,
            complexity: complexity,
            question: question,
          )
        : <String>[];
    final committee = complexity == SessionComplexity.complex &&
            (needResearch || domains.length >= 3)
        ? pickCommittee(
            committeeName: null,
            committees: committees,
            complexity: complexity,
          )
        : null;

    final researchCalls = (needResearch ? 1 : 0) + (expertIds.isNotEmpty ? 1 : 0);
    final estimatedCalls =
        participantIds.length +
        (rounds >= 2 ? participantIds.length : 0) +
        (rounds >= 3 ? math.min(participantIds.length, 3) : 0) +
        researchCalls +
        1; // 议长总结
    final budget = RunBudget(
      maxModelCalls: (estimatedCalls + 3).toInt(),
      maxTokens: ((estimatedCalls + 3) * 1600).toInt(),
      perCallTimeout: perCallTimeout ?? const Duration(seconds: 45),
      totalTimeout: switch (complexity) {
        SessionComplexity.simple => const Duration(minutes: 2),
        SessionComplexity.standard => const Duration(minutes: 5),
        SessionComplexity.complex => const Duration(minutes: 8),
      },
      maxRetries: 2,
    );

    final reasons = <String>[
      '复杂度判定：${complexity.label}（${_complexityReason(question, domains.length, riskFlagged)}）。',
      if (domains.isEmpty)
        '题面没有明确的专业领域信号：只召集 1 位议员做快速判断，不凑人数。'
      else
        '命中专业领域：${domains.join('、')}，按相关度召集 ${participantIds.length} 位议员。',
      if (riskFlagged)
        '检测到风险 / 证据类表述：监察议员必须参与，复杂议题安排补充研究。',
      if (rounds == 1)
        '简单议题：仅 1 轮独立分析，不安排交叉质疑，不强行辩论。'
      else if (rounds == 2)
        '标准议题：独立分析 + 1 轮交叉质疑。'
      else
        '复杂议题：独立分析 + 交叉质疑 + 回应与补充研究。',
      if (expertIds.isNotEmpty) '已邀请 1 位临时专家补充专业视角。',
      if (committee != null) '已成立专项委员会「${committee.name}」承办。',
      '预算：最多 ${budget.maxModelCalls} 次模型调用 / ${budget.maxTokens} Token / ${budget.totalTimeout.inMinutes} 分钟。',
      '交互模式「${mode.label}」只影响你的参与方式，不改变议员的独立性与建议性质。',
    ];

    return DeliberationPlan(
      complexity: complexity,
      participantIds: participantIds,
      expertIds: expertIds,
      committeeId: committee?.id,
      rounds: rounds,
      budget: budget,
      reasons: reasons,
      domains: domains,
      needResearch: needResearch,
      riskFlagged: riskFlagged,
    );
  }

  List<String> _selectMembers({
    required String question,
    required List<CouncilMember> members,
    required List<String> preferredIds,
    required SessionComplexity complexity,
    required bool autoMatch,
    required List<String> manualIds,
    required bool riskFlagged,
  }) {
    final active = members
        .where((m) => m.active && !m.isCore)
        .map((m) => m.id)
        .toList();
    if (active.isEmpty) return <String>[];

    if (!autoMatch && manualIds.isNotEmpty) {
      final picked = manualIds.where(active.contains).toList();
      if (picked.isNotEmpty) return picked;
    }

    final scores = domainScores(question);
    final cap = switch (complexity) {
      SessionComplexity.simple => 2,
      SessionComplexity.standard => 4,
      SessionComplexity.complex => 6,
    };
    final picked = <String>[];

    // 风险 / 复杂议题先锁定监察议员，避免被人数上限挤掉。
    if ((riskFlagged || complexity == SessionComplexity.complex) &&
        active.contains('inspector')) {
      picked.add('inspector');
    }

    final ranked = <String>[...preferredIds, ...scores.keys, ...active];
    for (final id in ranked) {
      if (picked.length >= cap) break;
      if (!active.contains(id) || picked.contains(id)) continue;
      if ((scores[id] ?? 0) == 0 && id != preferredIds.firstOrNull) {
        // 只召集题面命中的领域；不为了凑人数补无关议员。
        continue;
      }
      picked.add(id);
    }
    if (picked.isEmpty) picked.add(active.first);
    return picked;
  }

  @override
  List<String> matchMembers({
    required String question,
    required List<CouncilMember> members,
    required List<String> preferredIds,
    required SessionComplexity complexity,
    required bool autoMatch,
    List<String> manualIds = const <String>[],
  }) => _selectMembers(
    question: question,
    members: members,
    preferredIds: preferredIds,
    complexity: complexity,
    autoMatch: autoMatch,
    manualIds: manualIds,
    riskFlagged: _riskFlagged(question, domainScores(question)),
  );

  @override
  SessionComplexity assessComplexity(String question, String scriptKey) {
    final q = question.trim();
    final scores = domainScores(q);
    final risk = _riskFlagged(q, scores);
    var score = 0;
    if (q.length >= 30) score++;
    if (q.length >= 60) score++;
    if (q.contains('还是') ||
        q.contains('对比') ||
        q.contains('同时') ||
        q.contains('但是') ||
        q.contains('不过') ||
        q.contains('如何兼顾')) {
      score++;
    }
    final marks = '？?'.split('').fold<int>(
      0,
      (sum, ch) => sum + ch.allMatches(q).length,
    );
    if (marks > 1) score++;
    if (scores.keys.length >= 2) score++;
    if (scores.keys.length >= 3) score++;
    if (risk) score++;
    if (q.contains('预算') && (q.contains('时间') || q.contains('计划'))) {
      score++;
    }
    if (score <= 1 && q.length <= 28 && !risk) {
      return SessionComplexity.simple;
    }
    if (score >= 4) return SessionComplexity.complex;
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
    if (complexity != SessionComplexity.complex) return <String>[];
    if (suggestedExpertId != null &&
        experts.any((e) => e.id == suggestedExpertId)) {
      return <String>[suggestedExpertId];
    }
    for (final e in experts) {
      if (e.relatedTopics.any(question.contains)) return <String>[e.id];
    }
    return experts.isEmpty ? <String>[] : <String>[experts.first.id];
  }

  @override
  Committee? pickCommittee({
    required String? committeeName,
    required List<Committee> committees,
    required SessionComplexity complexity,
  }) {
    if (complexity != SessionComplexity.complex || committees.isEmpty) {
      return null;
    }
    if (committeeName != null) {
      for (final c in committees) {
        if (c.name == committeeName) return c;
      }
    }
    return committees.first;
  }

  bool _riskFlagged(String question, Map<String, int> scores) =>
      scores.containsKey('inspector') ||
      question.contains('风险') ||
      question.contains('不确定') ||
      question.contains('是否靠谱') ||
      question.contains('有没有坑');

  String _complexityReason(String question, int domainCount, bool risk) {
    if (question.trim().length <= 28 && domainCount <= 1 && !risk) {
      return '题面简短、领域单一';
    }
    if (domainCount >= 3 || risk) {
      return '涉及多个专业领域或明确风险';
    }
    return '包含取舍或多重要素';
  }
}

extension _FirstOrNullX<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
