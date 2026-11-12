import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/features/roundtable/roundtable_seats.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/features/roundtable/roundtable_timeline.dart';
import 'package:mind_council/models/agenda_item.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';

RoundtableTimeline timeline() => RoundtableTimeline(
  seats: RoundtableSeating.assign(
    participantIds: <String>['finance', 'strategy', 'life', 'tech', 'inspector', 'social'],
    members: SeedData.members(),
  ),
);

Speech sp({
  String id = 'sp1',
  String memberId = 'finance',
  SpeechPhase phase = SpeechPhase.independent,
  String content = '我认为应先核实预算上限，否则任何结论都不稳。',
  bool isUser = false,
  String? targetMemberId,
  String? sourceSpeechId,
}) => Speech(
  id: id,
  speakerId: memberId,
  speakerName: '衡',
  speakerRole: '财政议员',
  phase: phase,
  stance: SpeechStance.neutral,
  content: content,
  index: 0,
  at: DateTime(2026, 11, 12),
  isUser: isUser,
  artId: memberId,
  round: 1,
  targetMemberId: targetMemberId,
  sourceSpeechId: sourceSpeechId,
);

DeliberationEvent ev({
  DeliberationEventKind kind = DeliberationEventKind.speech,
  SessionRunStatus stage = SessionRunStatus.independent,
  Speech? speech,
  String? memberId,
  MemberVisualState? visual,
  VoteRecord? vote,
  ChairReport? report,
  String? message,
  String? targetMemberId,
}) => DeliberationEvent(
  kind: kind,
  sessionId: 'ses1',
  stage: stage,
  memberId: memberId,
  visualState: visual,
  speech: speech,
  vote: vote,
  report: report,
  message: message,
  targetMemberId: targetMemberId,
);

VoteRecord vote(String memberId, VoteStance stance, String speechId) => VoteRecord(
  memberId: memberId,
  speechId: speechId,
  rawResponse: '{"vote":"${stance.protocolId}"}',
  memberName: memberId,
  vote: stance,
  detailedReasoning: '完整论证原文，不裁剪。',
);

/// 用固定时长推进时间线，直到命中指定类型的拍（避免依赖真实动画时钟）。
void advanceTo(RoundtableTimeline t, RtCueKind kind) {
  for (var i = 0; i < 200; i++) {
    if (t.scene.cue?.kind == kind) return;
    if (t.scene.cue?.gated ?? false) return;
    t.tick(const Duration(milliseconds: 1000));
  }
  fail('未能推进到 $kind');
}

CouncilSession session({
  SessionRunStatus runStatus = SessionRunStatus.completed,
  SessionStatus status = SessionStatus.awaitingJudgment,
  List<Speech> speeches = const <Speech>[],
  List<VoteRecord> votes = const <VoteRecord>[],
  ChairReport? report,
}) => CouncilSession(
  id: 'ses1',
  title: '圆桌测试议题',
  question: '圆桌测试议题',
  mode: InteractionMode.councilor,
  createdAt: DateTime(2026, 11, 12),
  complexity: SessionComplexity.standard,
  rounds: 2,
  participantIds: const <String>['finance', 'tech'],
  expertIds: const <String>[],
  committeeIds: const <String>[],
  agenda: <AgendaItem>[],
  speeches: speeches,
  chairSummary: '',
  dissentNotes: <String>[],
  recommendation: '',
  scriptKey: 'legacy',
  chairLabel: '议长',
  status: status,
  isSimulated: true,
  runStatus: runStatus,
  chairReport: report,
  votes: votes,
);

void main() {
  group('圆桌时间线与会议事件解耦', () {
    test('初始场景：六席固定、无第七席、阶段为待命', () {
      final t = timeline();
      expect(t.scene.seats.length, 6);
      expect(t.scene.phase, RoundtablePhase.idle);
      expect(t.scene.history, isEmpty);
      expect(t.scene.votes, isEmpty);
      expect(t.scene.revealedVotes, 0);
      t.dispose();
    });

    test('Thinking → 走向发言区 → Speaking → 回席，其余议员聆听', () {
      final t = timeline();
      t.ingest(ev(kind: DeliberationEventKind.stage, stage: SessionRunStatus.independent));
      t.ingest(ev(
        kind: DeliberationEventKind.memberState,
        stage: SessionRunStatus.independent,
        memberId: 'finance',
        visual: MemberVisualState.thinking,
      ));
      t.ingest(ev(speech: sp(), memberId: 'finance'));

      advanceTo(t, RtCueKind.thinking);
      expect(t.scene.seatOf('finance')!.pose, RoundtablePose.thinking);

      advanceTo(t, RtCueKind.walking);
      expect(t.scene.seatOf('finance')!.pose, RoundtablePose.walking);
      expect(t.scene.activeSpeakerId, 'finance');

      advanceTo(t, RtCueKind.speaking);
      final s = t.scene;
      expect(s.seatOf('finance')!.pose, RoundtablePose.speaking);
      expect(s.currentSpeech!.id, 'sp1');
      expect(s.seatOf('tech')!.pose, RoundtablePose.listening,
          reason: '当前发言者聚焦时，其他在席议员必须处于聆听');
      expect(s.history.length, 1);

      advanceTo(t, RtCueKind.returning);
      expect(t.scene.seatOf('finance')!.pose, RoundtablePose.returning);
      t.dispose();
    });

    test('跳过视觉表现不删除任何发言，且不越过授权 / 决策节点', () {
      final t = timeline();
      t.ingest(ev(speech: sp(id: 'sp1'), memberId: 'finance'));
      t.ingest(ev(speech: sp(id: 'sp2', memberId: 'tech'), memberId: 'tech'));
      t.ingest(ev(kind: DeliberationEventKind.finished, stage: SessionRunStatus.completed));

      advanceTo(t, RtCueKind.walking);
      t.skipVisual();
      expect(t.scene.history.length, 2, reason: '跳过动画不得删除发言内容');
      expect(t.history.map((Speech s) => s.id), <String>['sp1', 'sp2']);

      // 一直跳到 finished 决策门，随后再跳也不得越门。
      for (var i = 0; i < 20 && t.scene.cue?.kind != RtCueKind.finished; i++) {
        t.skipVisual();
      }
      expect(t.scene.cue!.kind, RtCueKind.finished);
      expect(t.scene.atDecisionGate, isTrue);
      final cursor = t.cursor;
      t.skipVisual();
      expect(t.cursor, cursor, reason: '跳过动画不能越过裁定 / 结果节点');
      expect(t.gateConfirmed, isFalse);
      t.dispose();
    });

    test('暂停时 tick 不推进，恢复后继续；加速只影响呈现时长', () {
      final t = timeline();
      t.ingest(ev(kind: DeliberationEventKind.stage));
      t.ingest(ev(speech: sp(), memberId: 'finance'));
      final before = t.cursor;
      t.pause();
      t.tick(const Duration(seconds: 10));
      expect(t.cursor, before);
      expect(t.scene.paused, isTrue);
      t.resume();
      t.tick(const Duration(milliseconds: 1000));
      expect(t.cursor, greaterThan(before));

      t.setSpeed(2);
      expect(t.scene.speed, 2);
      final elapsedBefore = t.elapsed;
      t.tick(const Duration(milliseconds: 100));
      expect(t.elapsed - elapsedBefore, const Duration(milliseconds: 200));
      t.cycleSpeed();
      expect(t.scene.speed, 4);
      t.setSpeed(3); // 非法档位回落到 1×
      expect(t.scene.speed, 1);
      t.dispose();
    });

    test('表决逐席亮起，最终显示全部结果；旧记录无表决时不伪造', () {
      final t = timeline();
      for (final entry in <(String, VoteStance)>[
        ('finance', VoteStance.support),
        ('tech', VoteStance.oppose),
        ('life', VoteStance.abstain),
        ('inspector', VoteStance.uncertain),
      ]) {
        t.ingest(ev(
          kind: DeliberationEventKind.vote,
          vote: vote(entry.$1, entry.$2, 'sp-${entry.$1}'),
        ));
      }
      expect(t.scene.revealedVotes, 0, reason: '汇总前不提前亮票');
      t.ingest(ev(kind: DeliberationEventKind.chairReport));
      expect(t.cues.where((c) => c.kind == RtCueKind.voteReveal).length, 4);
      advanceTo(t, RtCueKind.voteReveal);
      expect(t.scene.revealedVotes, 1);
      expect(t.scene.seatOf('finance')!.stance, VoteStance.support);
      advanceTo(t, RtCueKind.voteSummary);
      expect(t.scene.revealedVotes, 4);
      expect(t.scene.seats.every((RoundtableSeat s) => s.index >= 0), isTrue);

      final legacy = timeline();
      legacy.ingest(ev(kind: DeliberationEventKind.chairReport));
      expect(legacy.votes, isEmpty);
      expect(legacy.scene.revealedVotes, 0);
      expect(
        legacy.cues.where((c) => c.kind == RtCueKind.voteReveal).single.label,
        contains('没有结构化表决记录'),
      );
      t.dispose();
      legacy.dispose();
    });

    test('用户介入作为会议事件进入时间线与历史，但不伪装成议员互动', () {
      final t = timeline();
      t.ingest(ev(
        kind: DeliberationEventKind.userIntervention,
        speech: sp(id: 'user1', isUser: true, phase: SpeechPhase.user),
      ));
      expect(t.history.single.isUser, isTrue);
      expect(t.scene.cue!.kind, RtCueKind.userIntervention);
      expect(t.scene.currentInteraction.evidence, InteractionEvidence.userDirective);
      t.dispose();
    });

    test('失败事件形成不可跳过的失败门，不生成议长报告', () {
      final t = timeline();
      t.ingest(ev(speech: sp(), memberId: 'finance'));
      t.ingest(ev(
        kind: DeliberationEventKind.failed,
        stage: SessionRunStatus.failed,
        message: '模型调用失败，已保留发言。',
      ));
      for (var i = 0; i < 20 && t.scene.cue?.kind != RtCueKind.failed; i++) {
        t.skipVisual();
      }
      expect(t.scene.phase, RoundtablePhase.failed);
      expect(t.scene.failureNote, contains('模型调用失败'));
      expect(t.scene.atDecisionGate, isTrue);
      t.dispose();
    });

    test('从已落盘会议重建：结构化表决与互动关系、旧记录兼容', () {
      final t = timeline();
      final modern = session(
        speeches: <Speech>[
          sp(id: 'i1', memberId: 'finance'),
          sp(
            id: 'q1',
            memberId: 'tech',
            phase: SpeechPhase.crossExam,
            targetMemberId: 'finance',
            sourceSpeechId: 'i1',
          ),
        ],
        votes: <VoteRecord>[
          vote('finance', VoteStance.support, 'i1'),
        ],
      );
      t.loadSession(modern);
      expect(t.history.length, 2);
      expect(t.votes.length, 1);
      final question = t.cues.firstWhere(
        (RoundtableCue c) => c.speech?.id == 'q1' && c.kind == RtCueKind.speaking,
      );
      expect(question.interaction.kind, InteractionKind.question);
      expect(question.interaction.evidence, InteractionEvidence.eventTarget);
      expect(t.scene.hasDecisionGate, isTrue, reason: '已完成会议应能直接打开决议门');
      t.dispose();

      final legacy = timeline();
      legacy.loadSession(session(
        speeches: <Speech>[
          sp(id: 'old1', memberId: 'finance'),
          sp(id: 'old2', memberId: 'tech', phase: SpeechPhase.crossExam),
        ],
      ));
      expect(legacy.votes, isEmpty);
      expect(legacy.history.length, 2);
      expect(
        legacy.cues
            .where((c) => c.kind == RtCueKind.speaking)
            .every((c) => c.interaction.kind == InteractionKind.none ||
                c.interaction.evidence == InteractionEvidence.phaseRule),
        isTrue,
        reason: '旧记录没有 ID 级证据时不得臆造互动关系',
      );
      legacy.dispose();
    });

    test('重试时重置视觉时间线，不把上一轮残缺发言混进新一轮', () {
      final t = timeline();
      t.ingest(ev(speech: sp(id: 'old'), memberId: 'finance'));
      t.ingest(ev(
        kind: DeliberationEventKind.failed,
        stage: SessionRunStatus.failed,
        message: '失败',
      ));
      expect(t.history.length, 1);
      t.reset();
      expect(t.history, isEmpty);
      expect(t.cues, isEmpty);
      expect(t.votes, isEmpty);
      expect(t.cursor, -1);
      t.ingest(ev(speech: sp(id: 'new'), memberId: 'tech'));
      expect(t.history.single.id, 'new');
      expect(t.scene.seats.length, 6, reason: '重置只清时间线，席位身份保持固定');
      t.dispose();
    });

    test('进行中的会议重建时不提前亮票、不提前出现决策门', () {
      final t = timeline();
      t.loadSession(session(
        runStatus: SessionRunStatus.independent,
        status: SessionStatus.deliberating,
        speeches: <Speech>[sp(id: 'i1', memberId: 'finance')],
        votes: <VoteRecord>[vote('finance', VoteStance.support, 'i1')],
      ));
      expect(t.cues.where((c) => c.kind == RtCueKind.voteReveal), isEmpty);
      expect(t.cues.where((c) => c.gated), isEmpty);
      t.dispose();
    });
  });
}
