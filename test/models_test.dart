import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/models/agenda_item.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/models/speech.dart';

void main() {
  test('CouncilMember JSON 往返保留可编辑字段', () {
    final original = SeedData.members().first;
    original.name = '测试改名';
    original.personality = '测试人格';
    original.domains = <String>['领域A', '领域B'];
    original.visualState = MemberVisualState.warning;
    original.active = false;
    final restored = CouncilMember.fromJson(original.toJson());
    expect(restored.name, '测试改名');
    expect(restored.personality, '测试人格');
    expect(restored.domains, <String>['领域A', '领域B']);
    expect(restored.visualState, MemberVisualState.warning);
    expect(restored.active, isFalse);
    expect(restored.artId, original.artId);
  });

  test('Speech JSON 往返保留阶段 / 立场 / 质疑对象', () {
    final speech = Speech(
      id: 'sp1',
      speakerId: 'inspector',
      speakerName: '棱',
      speakerRole: '监察议员',
      phase: SpeechPhase.crossExam,
      stance: SpeechStance.question,
      content: '口径不对',
      targetName: '财政议员',
      index: 3,
      at: DateTime(2026, 11, 9, 21, 30),
      artId: 'inspector',
    );
    final restored = Speech.fromJson(speech.toJson());
    expect(restored.phase, SpeechPhase.crossExam);
    expect(restored.stance, SpeechStance.question);
    expect(restored.targetName, '财政议员');
    expect(restored.content, '口径不对');
    expect(restored.speakerRole, '监察议员');
  });

  test('Proposal JSON 往返保留状态与可信程度', () {
    final proposal = SeedData.proposals().first;
    proposal.status = ProposalStatus.rejected;
    proposal.note = '用户拒绝';
    final restored = Proposal.fromJson(proposal.toJson());
    expect(restored.status, ProposalStatus.rejected);
    expect(restored.confidence, proposal.confidence);
    expect(restored.note, '用户拒绝');
    expect(restored.memberIds, isNotEmpty);
  });

  test('CouncilSession JSON 往返保留发言、分歧与裁定', () {
    final session = CouncilSession(
      id: 's1',
      title: '测试议题',
      question: '测试议题？',
      mode: InteractionMode.speaker,
      createdAt: DateTime(2026, 11, 9),
      complexity: SessionComplexity.complex,
      rounds: 3,
      participantIds: const <String>['finance', 'life'],
      expertIds: const <String>['exp_device'],
      committeeIds: const <String>['com_purchase'],
      agenda: <AgendaItem>[
        AgendaItem(id: 'ag1', index: 1, title: '议程一', note: '说明'),
      ],
      speeches: <Speech>[
        Speech(
          id: 'sp1',
          speakerId: 'finance',
          speakerName: '衡',
          speakerRole: '财政议员',
          phase: SpeechPhase.independent,
          stance: SpeechStance.oppose,
          content: '反对',
          index: 0,
          at: DateTime(2026, 11, 9),
        ),
      ],
      chairSummary: '议长归纳',
      dissentNotes: const <String>['保留意见 A', '保留意见 B'],
      recommendation: '条件式建议',
      scriptKey: 'purchase',
      chairLabel: '你（议长）',
      status: SessionStatus.judged,
      judgment: UserJudgment(
        type: JudgmentType.adopt,
        note: '认可',
        decidedAt: DateTime(2026, 11, 9, 12),
      ),
    );
    final restored = CouncilSession.fromJson(session.toJson());
    expect(restored.mode, InteractionMode.speaker);
    expect(restored.complexity, SessionComplexity.complex);
    expect(restored.speeches.length, 1);
    expect(restored.agenda.length, 1);
    expect(restored.dissentNotes.length, 2);
    expect(restored.status, SessionStatus.judged);
    expect(restored.judgment!.type, JudgmentType.adopt);
    expect(restored.chairLabel, '你（议长）');
  });

  test('Decision 与 AppState JSON 往返', () {
    final members = SeedData.members();
    final decision = Decision(
      id: 'd1',
      sessionId: 's1',
      title: '决议标题',
      mode: InteractionMode.commander,
      decidedAt: DateTime(2026, 11, 9),
      judgment: UserJudgment(
        type: JudgmentType.defer,
        note: '暂缓',
        decidedAt: DateTime(2026, 11, 9),
      ),
      recommendation: '建议',
      dissent: const <String>['少数意见'],
      participantNames: const <String>['衡', '绒'],
      scriptKey: 'life',
    );
    expect(
      Decision.fromJson(decision.toJson()).judgment.type,
      JudgmentType.defer,
    );

    final state = AppState.empty();
    state.members = members;
    state.proposals = SeedData.proposals();
    state.committees = SeedData.committees();
    state.currentMode = InteractionMode.commander;
    state.decisions = <Decision>[decision];
    state.seeded = true;
    final restored = AppState.fromJson(state.toJson());
    expect(restored.members.length, 7);
    expect(restored.proposals.length, 5);
    expect(restored.committees.length, 3);
    expect(restored.currentMode, InteractionMode.commander);
    expect(restored.decisions.single.title, '决议标题');
    expect(restored.seeded, isTrue);
  });

  test('损坏 / 缺失的枚举 id 会安全回退', () {
    expect(modeFromId('不存在'), InteractionMode.councilor);
    expect(sessionStatusFromId(null), SessionStatus.awaitingJudgment);
    expect(visualStateFromId('???'), MemberVisualState.idle);
    expect(proposalStatusFromId('???'), ProposalStatus.pending);
    expect(judgmentFromId('???'), JudgmentType.defer);
  });
}
