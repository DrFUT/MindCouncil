import 'package:mind_council/core/constants.dart';
import 'package:mind_council/core/id_gen.dart';
import 'package:mind_council/data/mock_scripts.dart';
import 'package:mind_council/models/agenda_item.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/services/interfaces.dart';

T? _firstOrNull<T>(Iterable<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// 基于本地脚本生成一场完整会议。
///
/// 未来接入真实 AI 时，只需提供新的 DeliberationService 实现：
/// UI 只依赖 CouncilSession 数据结构，不需要改动。
class MockDeliberationService implements DeliberationService {
  static const List<String> _defaultPreferred = <String>[
    'strategy',
    'finance',
    'life',
    'tech',
    'inspector',
    'social',
  ];

  @override
  CouncilSession createSession({
    required String sessionId,
    required String question,
    required InteractionMode mode,
    required List<CouncilMember> members,
    required List<Expert> experts,
    required List<Committee> committees,
    required CouncilOrchestrator orchestrator,
    required bool autoMatch,
    required List<String> manualIds,
    List<String>? matchedIds,
    SessionComplexity? complexityOverride,
    String? title,
    DateTime? createdAt,
  }) {
    final key = MockScripts.classify(question);
    final preferred = key == MockScripts.generic
        ? _defaultPreferred
        : MockScripts.all[key]!.preferredMemberIds;
    final complexity =
        complexityOverride ?? orchestrator.assessComplexity(question, key);
    final matched = (matchedIds != null && matchedIds.isNotEmpty)
        ? matchedIds
        : orchestrator.matchMembers(
            question: question,
            members: members,
            preferredIds: preferred,
            complexity: complexity,
            autoMatch: autoMatch,
            manualIds: manualIds,
          );
    final script = MockScripts.forQuestion(question, matched);
    final now = createdAt ?? DateTime.now();
    final chair = orchestrator.chairLabel(mode);
    final expertIds =
        complexity == SessionComplexity.standard ||
            complexity == SessionComplexity.complex
        ? orchestrator.pickExperts(
            suggestedExpertId: script.expertId,
            experts: experts,
            complexity: complexity,
            question: question,
          )
        : <String>[];
    final committee = orchestrator.pickCommittee(
      committeeName: script.committeeName,
      committees: committees,
      complexity: complexity,
    );

    // 议程：简单议题只保留必要条目，不堆砌流程。
    final agendaCount = switch (complexity) {
      SessionComplexity.simple => 2,
      SessionComplexity.standard => 3,
      SessionComplexity.complex => 4,
    };
    final agenda = <AgendaItem>[];
    for (int i = 0; i < agendaCount && i < script.agendaTitles.length; i++) {
      agenda.add(
        AgendaItem(
          id: newId('ag'),
          index: i + 1,
          title: script.agendaTitles[i],
          note: i < script.agendaNotes.length ? script.agendaNotes[i] : '',
          done: true,
        ),
      );
    }

    final speeches = <Speech>[];
    void addLine(ScriptLine line, SpeechPhase phase) {
      CouncilMember? member;
      Expert? expert;
      if (line.isExpert) {
        expert = _firstOrNull(experts, (e) => e.id == line.memberId);
        if (expert == null) return;
      } else {
        member = _firstOrNull(
          members,
          (m) => m.id == line.memberId && m.active && !m.isCore,
        );
        // 被暂停或已不存在的议员不发言，保证自定义配置真实生效。
        if (member == null || !matched.contains(member.id)) return;
      }
      speeches.add(
        Speech(
          id: newId('sp'),
          speakerId: line.isExpert ? expert!.id : member!.id,
          speakerName: line.isExpert
              ? (line.expertName ?? expert!.name)
              : member!.name,
          speakerRole: line.isExpert
              ? (line.expertRole ?? '临时专家')
              : member!.role,
          phase: phase,
          stance: line.stance,
          content: line.content,
          targetName: line.targetName,
          index: speeches.length,
          at: now.add(Duration(seconds: speeches.length * 7)),
          isChair: false,
          artId: line.isExpert ? 'expert' : member!.artId,
        ),
      );
    }

    // 第 1 轮：独立分析（简单议题到此为止，绝不强行加辩论轮）。
    final opening = complexity == SessionComplexity.simple
        ? script.opening.take(3).toList()
        : script.opening;
    for (final line in opening) {
      addLine(line, SpeechPhase.independent);
    }

    // 第 2 轮：交叉质疑。
    if (complexity != SessionComplexity.simple) {
      for (final line in script.crossExam) {
        addLine(line, SpeechPhase.crossExam);
      }
    }

    // 第 3 轮：补充质询 / 专家与委员会意见。
    if (complexity == SessionComplexity.complex) {
      for (final line in script.followUp) {
        addLine(line, SpeechPhase.followUp);
      }
    }

    // 议长归纳：议长模式下明确只是「纪要草稿，待用户确认」。
    final chairPrefix = switch (mode) {
      InteractionMode.councilor => '（轮值议长 · 模拟）',
      InteractionMode.speaker => '（纪要草稿，待你以议长身份确认）',
      InteractionMode.commander => '（主脑核心 · 受委派主持）',
    };
    speeches.add(
      Speech(
        id: newId('sp'),
        speakerId: 'chair',
        speakerName: chair,
        speakerRole: '议长',
        phase: SpeechPhase.chairSummary,
        stance: SpeechStance.summary,
        content: '$chairPrefix ${script.chairSummary}',
        index: speeches.length,
        at: now.add(Duration(seconds: speeches.length * 7)),
        isChair: true,
        artId: mode == InteractionMode.speaker ? 'expert' : 'core',
      ),
    );

    return CouncilSession(
      id: sessionId,
      title: title ?? question.trim(),
      question: question.trim(),
      mode: mode,
      createdAt: now,
      complexity: complexity,
      rounds: orchestrator.roundsFor(complexity),
      participantIds: List<String>.from(matched),
      expertIds: expertIds,
      committeeIds: committee == null
          ? const <String>[]
          : <String>[committee.id],
      agenda: agenda,
      speeches: speeches,
      chairSummary: script.chairSummary,
      dissentNotes: complexity == SessionComplexity.simple
          ? script.dissentNotes.take(2).toList()
          : List<String>.from(script.dissentNotes),
      recommendation: script.recommendation,
      scriptKey: script.key,
      chairLabel: chair,
      committeeName: complexity == SessionComplexity.complex
          ? (committee?.name ?? script.committeeName)
          : null,
      status: SessionStatus.awaitingJudgment,
      cautions: <String>[
        AppConstants.simulationLabel,
        AppConstants.voteDisclaimer,
        AppConstants.powerBoundary,
      ],
      isSimulated: true,
    );
  }
}
