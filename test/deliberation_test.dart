import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/data/mock_scripts.dart';
import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/services/mock_council_orchestrator.dart';
import 'package:mind_council/services/mock_deliberation_service.dart';

const List<String> _defaultPreferred = <String>[
  'strategy',
  'finance',
  'life',
  'tech',
  'inspector',
  'social',
];

class _Harness {
  _Harness()
    : members = SeedData.members(),
      experts = SeedData.experts(),
      committees = SeedData.committees(),
      orchestrator = MockCouncilOrchestrator(),
      deliberation = MockDeliberationService();

  final List<CouncilMember> members;
  final List<Expert> experts;
  final List<Committee> committees;
  final MockCouncilOrchestrator orchestrator;
  final MockDeliberationService deliberation;

  CouncilSession build(
    String question, {
    SessionComplexity? complexity,
    InteractionMode mode = InteractionMode.councilor,
    bool autoMatch = true,
    List<String> manualIds = const <String>[],
  }) {
    final key = MockScripts.classify(question);
    final preferred = key == MockScripts.generic
        ? _defaultPreferred
        : MockScripts.all[key]!.preferredMemberIds;
    final resolved = complexity ?? orchestrator.assessComplexity(question, key);
    final matched = orchestrator.matchMembers(
      question: question,
      members: members,
      preferredIds: preferred,
      complexity: resolved,
      autoMatch: autoMatch,
      manualIds: manualIds,
    );
    return deliberation.createSession(
      sessionId: 'test_session',
      question: question,
      mode: mode,
      members: members,
      experts: experts,
      committees: committees,
      orchestrator: orchestrator,
      autoMatch: autoMatch,
      manualIds: manualIds,
      matchedIds: matched,
      complexityOverride: resolved,
    );
  }
}

bool hasPhase(CouncilSession s, SpeechPhase phase) =>
    s.speeches.any((Speech e) => e.phase == phase);

void main() {
  test('三个完整案例都能生成结构完整的模拟议事', () {
    final questions = <String>[
      MockScripts.all[MockScripts.purchase]!.question,
      MockScripts.all[MockScripts.study]!.question,
      MockScripts.all[MockScripts.life]!.question,
    ];
    for (final question in questions) {
      final session = _Harness().build(
        question,
        complexity: SessionComplexity.complex,
      );
      expect(session.isSimulated, isTrue, reason: question);
      expect(session.agenda, isNotEmpty, reason: question);
      expect(hasPhase(session, SpeechPhase.independent), isTrue);
      expect(hasPhase(session, SpeechPhase.crossExam), isTrue);
      expect(hasPhase(session, SpeechPhase.followUp), isTrue);
      expect(hasPhase(session, SpeechPhase.chairSummary), isTrue);
      expect(session.dissentNotes.length, greaterThanOrEqualTo(2));
      expect(session.recommendation, isNotEmpty);
      expect(session.rounds, 3);
      expect(session.expertIds, isNotEmpty);
      expect(session.committeeName, isNotNull);
      expect(session.cautions.any((String c) => c.contains('模拟议事')), isTrue);
      expect(session.cautions.any((String c) => c.contains('客观事实')), isTrue);
    }
  });

  test('三个案例的辩论内容确实不同，不是随机拼接', () {
    final purchase = _Harness().build(
      MockScripts.all[MockScripts.purchase]!.question,
      complexity: SessionComplexity.complex,
    );
    final study = _Harness().build(
      MockScripts.all[MockScripts.study]!.question,
      complexity: SessionComplexity.complex,
    );
    final life = _Harness().build(
      MockScripts.all[MockScripts.life]!.question,
      complexity: SessionComplexity.complex,
    );
    expect(purchase.recommendation, contains('预算'));
    expect(study.recommendation, contains('输出练习'));
    expect(life.recommendation, contains('目的地'));
    expect(
      purchase.speeches.first.content,
      isNot(equals(study.speeches.first.content)),
    );
    expect(purchase.scriptKey, MockScripts.purchase);
    expect(study.scriptKey, MockScripts.study);
    expect(life.scriptKey, MockScripts.life);
  });

  test('简单议题快速审议，不强行凑辩论轮数', () {
    final harness = _Harness();
    final session = harness.build(
      '要不要买个新键盘？',
      complexity: SessionComplexity.simple,
    );
    expect(session.rounds, 1);
    expect(hasPhase(session, SpeechPhase.independent), isTrue);
    expect(hasPhase(session, SpeechPhase.crossExam), isFalse);
    expect(hasPhase(session, SpeechPhase.followUp), isFalse);
    expect(hasPhase(session, SpeechPhase.chairSummary), isTrue);
    expect(session.agenda.length, 2);
    expect(session.expertIds, isEmpty);
    expect(session.committeeName, isNull);
    expect(session.dissentNotes, isNotEmpty);
  });

  test('标准议题两轮审议；复杂议题才邀请专家与委员会', () {
    final harness = _Harness();
    final standard = harness.build(
      '如何安排下个月的学习计划？',
      complexity: SessionComplexity.standard,
    );
    expect(standard.rounds, 2);
    expect(hasPhase(standard, SpeechPhase.crossExam), isTrue);
    expect(hasPhase(standard, SpeechPhase.followUp), isFalse);

    final complex = harness.build(
      '我应该购买哪台电脑？主要用来写代码和日常办公，偶尔带出门。',
      complexity: SessionComplexity.complex,
    );
    expect(complex.rounds, 3);
    expect(hasPhase(complex, SpeechPhase.followUp), isTrue);
    expect(complex.expertIds, isNotEmpty);
    expect(complex.committeeIds, isNotEmpty);
    expect(complex.committeeName, contains('委员会'));
  });

  test('自定义议题可以复用完整流程，并坦白说明没有外部数据', () {
    final session = _Harness().build(
      '我应该养一只猫吗？',
      complexity: SessionComplexity.standard,
    );
    expect(session.scriptKey, MockScripts.generic);
    expect(session.agenda, isNotEmpty);
    expect(hasPhase(session, SpeechPhase.independent), isTrue);
    expect(hasPhase(session, SpeechPhase.crossExam), isTrue);
    expect(hasPhase(session, SpeechPhase.chairSummary), isTrue);
    expect(session.dissentNotes, isNotEmpty);
    expect(session.recommendation, contains('最终由你裁定'));
    expect(
      session.speeches.any((Speech s) => s.content.contains('养一只猫')),
      isTrue,
    );
  });

  test('被暂停的议员不会被匹配，也不会发言', () {
    final harness = _Harness();
    harness.members.firstWhere((CouncilMember m) => m.id == 'finance').active =
        false;
    final session = harness.build(
      '我应该购买哪台电脑？',
      complexity: SessionComplexity.complex,
    );
    expect(session.participantIds, isNot(contains('finance')));
    expect(
      session.speeches.any((Speech s) => s.speakerId == 'finance'),
      isFalse,
    );
  });

  test('手动指定参与者生效', () {
    final session = _Harness().build(
      '随便聊点什么',
      autoMatch: false,
      manualIds: const <String>['life', 'tech'],
    );
    expect(session.participantIds, <String>['life', 'tech']);
  });

  test('三种模式改变主持规则，但不改变会议数据结构', () {
    final harness = _Harness();
    for (final mode in InteractionMode.values) {
      final session = harness.build(
        '我应该去哪里旅行？',
        mode: mode,
        complexity: SessionComplexity.standard,
      );
      expect(session.mode, mode);
      expect(session.chairLabel, mode.chairLabel);
      expect(session.isSimulated, isTrue);
      expect(session.status, SessionStatus.awaitingJudgment);
      expect(session.judgment, isNull);
    }
  });

  test('议长总结明确记录未达成一致，且不伪装成客观事实', () {
    final session = _Harness().build(
      '我应该去哪里旅行？',
      complexity: SessionComplexity.complex,
    );
    expect(session.chairSummary, contains('分歧'));
    expect(session.chairSummary, contains('模拟议事纪要'));
    expect(
      session.speeches.any(
        (Speech s) =>
            s.phase == SpeechPhase.chairSummary && s.content.contains('模拟议事纪要'),
      ),
      isTrue,
    );
    expect(session.speeches.every((Speech s) => s.content.isNotEmpty), isTrue);
  });
}
