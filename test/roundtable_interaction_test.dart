import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/features/roundtable/roundtable_seats.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/roundtable_interaction.dart';

Speech speech({
  String id = 'sp1',
  String speakerId = 'finance',
  String name = '衡',
  SpeechPhase phase = SpeechPhase.independent,
  SpeechStance stance = SpeechStance.neutral,
  String content = '我的独立判断：需要核实预算。',
  String? targetName,
  String? targetMemberId,
  String? sourceSpeechId,
  String? interaction,
  bool isUser = false,
}) => Speech(
  id: id,
  speakerId: speakerId,
  speakerName: name,
  speakerRole: '财政议员',
  phase: phase,
  stance: stance,
  content: content,
  index: 0,
  at: DateTime(2026, 11, 12),
  targetName: targetName,
  targetMemberId: targetMemberId,
  sourceSpeechId: sourceSpeechId,
  interaction: interaction,
  isUser: isUser,
  artId: speakerId,
  round: phase == SpeechPhase.independent ? 1 : 2,
);

DeliberationEvent event({
  required Speech s,
  String? targetMemberId,
  String? targetSpeechId,
  String? interaction,
  SessionRunStatus stage = SessionRunStatus.crossExam,
}) => DeliberationEvent(
  kind: DeliberationEventKind.speech,
  sessionId: 'ses1',
  stage: stage,
  memberId: s.speakerId,
  speech: s,
  targetMemberId: targetMemberId,
  targetSpeechId: targetSpeechId,
  interaction: interaction,
);

void main() {
  const resolver = RoundtableInteractionResolver();

  group('议员身份与固定席位', () {
    test('六位常设议员席位固定，不随参与顺序重排', () {
      final members = SeedData.members();
      final a = RoundtableSeating.assign(
        participantIds: <String>['finance', 'strategy'],
        members: members,
      );
      final b = RoundtableSeating.assign(
        participantIds: <String>['social', 'tech'],
        members: members,
      );
      expect(a.length, 6);
      for (var i = 0; i < 6; i++) {
        expect(a[i].index, i);
        expect(a[i].memberId, b[i].memberId, reason: '席位身份必须固定');
      }
      expect(a[0].memberId, 'finance');
      expect(a[5].memberId, 'social');
    });

    test('未参与本场的常设议员保留空席，自定义议员不占第七席', () {
      final members = SeedData.members();
      final seats = RoundtableSeating.assign(
        participantIds: <String>['finance', 'mem_custom'],
        members: members,
      );
      expect(seats[0].present, isTrue);
      expect(seats[1].present, isFalse);
      expect(seats[1].pose, RoundtablePose.absent);
      expect(RoundtableSeating.seatIndexOf('mem_custom'), isNull);
      expect(seats.length, 6);
    });

    test('旧会议记录没有结构化字段时读取为 null，不臆造关系', () {
      final legacy = Speech.fromJson(<String, dynamic>{
        'id': 'old1',
        'speakerId': 'tech',
        'speakerName': '枢',
        'phase': 'crossExam',
        'stance': 'question',
        'content': '我不同意衡的看法，衡的预算假设不成立。',
        'index': 3,
        'at': '2026-11-10T10:00:00.000',
        'targetName': '衡',
      });
      expect(legacy.targetMemberId, isNull);
      expect(legacy.sourceSpeechId, isNull);
      expect(legacy.interaction, isNull);
      final resolved = resolver.resolve(speech: legacy, event: event(s: legacy));
      expect(resolved.kind, InteractionKind.none,
          reason: '仅凭正文/展示名出现另一个议员，不得判定互动');
      expect(resolved.evidence, InteractionEvidence.none);
    });

    test('新结构化字段可完整往返序列化', () {
      final s = speech(
        phase: SpeechPhase.crossExam,
        targetMemberId: 'finance',
        sourceSpeechId: 'sp0',
        interaction: 'question',
      );
      final restored = Speech.fromJson(s.toJson());
      expect(restored.targetMemberId, 'finance');
      expect(restored.sourceSpeechId, 'sp0');
      expect(restored.interaction, 'question');
    });
  });

  group('结构化互动关系', () {
    test('交叉质询的目标来自执行器真实 Speech ID，不是文本匹配', () {
      final s = speech(
        id: 'cross1',
        speakerId: 'tech',
        phase: SpeechPhase.crossExam,
        content: '这里根本没有提到任何人的名字。',
        targetName: '衡',
        targetMemberId: 'finance',
        sourceSpeechId: 'sp0',
        interaction: 'question',
      );
      final r = resolver.resolve(
        speech: s,
        event: event(s: s, targetMemberId: 'finance', targetSpeechId: 'sp0'),
      );
      expect(r.kind, InteractionKind.question);
      expect(r.targetMemberId, 'finance');
      expect(r.sourceSpeechId, 'sp0');
      expect(r.evidence, InteractionEvidence.modelProtocol);
    });

    test('模型未声明协议时，事件级目标仍可判定为质询', () {
      final s = speech(
        id: 'cross2',
        speakerId: 'tech',
        phase: SpeechPhase.crossExam,
        targetName: '衡',
      );
      final r = resolver.resolve(
        speech: s,
        event: event(s: s, targetMemberId: 'finance', targetSpeechId: 'sp0'),
      );
      expect(r.kind, InteractionKind.question);
      expect(r.evidence, InteractionEvidence.eventTarget);
    });

    test('正文里出现另一个议员名字但无事件目标 → 不产生关系', () {
      final s = speech(
        speakerId: 'tech',
        phase: SpeechPhase.followUp,
        content: '衡和辰都提到了成本，我也同意衡的说法，这里再补充一句。',
        targetName: '衡',
      );
      final r = resolver.resolve(speech: s, event: event(s: s));
      expect(r.kind, InteractionKind.supplement);
      expect(r.hasTarget, isFalse);
      expect(r.evidence, InteractionEvidence.phaseRule);
    });

    test('立场修正由结构化表决与模型输出比较得出', () {
      final s = speech(
        speakerId: 'finance',
        phase: SpeechPhase.followUp,
        content: '立场：反对。修正原因：预算上限被证伪。',
      );
      final initial = VoteRecord(
        memberId: 'finance',
        speechId: 'sp0',
        rawResponse: '{}',
        vote: VoteStance.support,
      );
      final ctx = InteractionContext(
        initialVotes: <String, VoteRecord>{'finance': initial},
      );
      final r = resolver.resolve(speech: s, event: event(s: s), context: ctx);
      expect(r.kind, InteractionKind.revise);
      expect(r.evidence, InteractionEvidence.structuredVote);
    });

    test('被质疑者优先回应，目标由会议事件给出', () {
      final s = speech(
        speakerId: 'finance',
        phase: SpeechPhase.followUp,
        content: '我把刚才那条质疑的依据重新核对了一遍，补充说明如下。',
        sourceSpeechId: 'cross1',
      );
      final ctx = InteractionContext(
        questionerByTarget: const <String, String>{'finance': 'tech'},
        questionSpeechByTarget: const <String, String>{'finance': 'cross1'},
      );
      final r = resolver.resolve(speech: s, event: event(s: s), context: ctx);
      expect(r.kind, InteractionKind.quote);
      expect(r.targetMemberId, 'tech');
      expect(r.evidence, InteractionEvidence.eventTarget);
    });

    test('反驳 / 赞同来自本轮模型输出的程序化立场 + 事件目标', () {
      const ctx = InteractionContext(
        questionerByTarget: <String, String>{'finance': 'tech'},
        questionSpeechByTarget: <String, String>{'finance': 'cross1'},
      );
      final rebut = resolver.resolve(
        speech: speech(
          speakerId: 'finance',
          phase: SpeechPhase.followUp,
          content: '立场：反对。这个假设站不住。',
        ),
        event: event(s: speech(phase: SpeechPhase.followUp)),
        context: ctx,
      );
      expect(rebut.kind, InteractionKind.rebut);
      expect(rebut.targetMemberId, 'tech');
      expect(rebut.evidence, InteractionEvidence.phaseRule);

      final agree = resolver.resolve(
        speech: speech(
          speakerId: 'finance',
          phase: SpeechPhase.followUp,
          content: '立场：支持。我同意这个判断。',
        ),
        event: event(s: speech(phase: SpeechPhase.followUp)),
        context: ctx,
      );
      expect(agree.kind, InteractionKind.agree);
      expect(agree.evidence, InteractionEvidence.phaseRule);
    });

    test('用户介入与议长汇总不会被误判为议员互动', () {
      final user = speech(isUser: true, phase: SpeechPhase.user);
      expect(
        resolver.resolve(speech: user).evidence,
        InteractionEvidence.userDirective,
      );
      final chair = speech(
        speakerId: 'chair',
        phase: SpeechPhase.chairSummary,
        stance: SpeechStance.summary,
      );
      expect(resolver.resolve(speech: chair).kind, InteractionKind.none);
    });
  });

  group('多轮辩论动态规则', () {
    test('被质疑者优先回应，去重且不超过上限', () {
      expect(
        DeliberationRules.responseOrder(
          participantIds: <String>['a', 'b', 'c', 'd', 'e', 'f'],
          questionedIds: <String>['c', 'c', 'e'],
          limit: 3,
        ),
        <String>['c', 'e', 'a'],
      );
      expect(
        DeliberationRules.responseOrder(
          participantIds: <String>['a', 'b'],
          questionedIds: <String>['a'],
          limit: 3,
        ),
        <String>['a', 'b'],
      );
    });

    test('交叉质询目标优先挑立场不同的真实发言，并按轮转分散', () {
      final independent = <Speech>[
        speech(id: 'a', speakerId: 'a', stance: SpeechStance.support),
        speech(id: 'b', speakerId: 'b', stance: SpeechStance.oppose),
        speech(id: 'c', speakerId: 'c', stance: SpeechStance.oppose),
      ];
      expect(
        DeliberationRules.pickTarget(
          memberId: 'a',
          independentSpeeches: independent,
          turnIndex: 0,
        )!.id,
        'b',
      );
      expect(
        DeliberationRules.pickTarget(
          memberId: 'a',
          independentSpeeches: independent,
          turnIndex: 1,
        )!.id,
        'c',
      );
      expect(
        DeliberationRules.pickTarget(
          memberId: 'a',
          independentSpeeches: <Speech>[independent.first],
          turnIndex: 0,
        ),
        isNull,
      );
    });

    test('没有他人发言或议员缺席时跳过质询', () {
      expect(
        DeliberationRules.shouldSkipCrossExam(
          memberId: 'a',
          independentSpeeches: <Speech>[
            speech(id: 'a', speakerId: 'a'),
          ],
        ),
        isTrue,
      );
      expect(
        DeliberationRules.shouldSkipCrossExam(
          memberId: 'a',
          independentSpeeches: <Speech>[
            speech(id: 'a', speakerId: 'a'),
            speech(id: 'b', speakerId: 'b'),
          ],
          inactiveIds: const <String>{'a'},
        ),
        isTrue,
      );
      expect(
        DeliberationRules.shouldSkipCrossExam(
          memberId: 'a',
          independentSpeeches: <Speech>[
            speech(id: 'a', speakerId: 'a'),
            speech(id: 'b', speakerId: 'b'),
          ],
        ),
        isFalse,
      );
    });

    test('提前结束说明不得伪装为成功或伪造总结', () {
      expect(DeliberationRules.earlyEndNote, contains('未生成议长总结'));
      expect(DeliberationRules.earlyEndNote, contains('保留'));
    });

    test('追加研究阶段在 SessionRunStatus 中可持久化往返', () {
      expect(runStatusFromId('research'), SessionRunStatus.research);
      expect(SessionRunStatus.research.isActive, isTrue);
      expect(SessionRunStatus.research.label, isNotEmpty);
    });

    test('CouncilSession 旧 JSON 缺少 votes / runStatus 仍可读取', () {
      final legacy = CouncilSession.fromJson(<String, dynamic>{
        'id': 'old-session',
        'title': '旧会议',
        'question': '旧议题',
        'mode': 'councilor',
        'createdAt': '2026-11-10T10:00:00.000',
        'complexity': 'standard',
        'rounds': 2,
        'participantIds': <String>['finance'],
        'speeches': <dynamic>[],
        'chairSummary': '',
        'recommendation': '',
        'status': 'awaitingJudgment',
      });
      expect(legacy.votes, isEmpty);
      expect(legacy.runStatus, SessionRunStatus.completed);
      expect(legacy.chairReport, isNull);
    });
  });
}
