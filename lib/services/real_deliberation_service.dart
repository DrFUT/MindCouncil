import 'package:mind_council/core/id_gen.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/chair_report_parser.dart';
import 'package:mind_council/services/openai_model_provider.dart';
import 'package:mind_council/services/persona_prompts.dart';
import 'package:mind_council/services/real_council_orchestrator.dart';
import 'package:mind_council/services/roundtable_interaction.dart';
import 'package:mind_council/services/vote_record_parser.dart';

/// 真实 AI 议事执行器。
///
/// 以事件流分阶段推进：调度 → 独立分析 → 交叉质疑 → 回应 / 补充研究 → 议长汇总。
/// Controller 订阅事件并逐步落盘，因此中途失败也会保留已产生的发言，
/// 但**绝不会**把失败的会议标记为成功或伪造议长总结。
class RealDeliberationService {
  const RealDeliberationService({
    required this.provider,
    required this.orchestrator,
    required this.parser,
    this.voteParser = const VoteRecordParser(),
  });

  final OpenAiCompatibleModelProvider provider;
  final RealCouncilOrchestrator orchestrator;
  final ChairReportParser parser;

  /// v0.2.1：把独立分析响应解析成结构化表决；纯函数，不增加模型调用。
  final VoteRecordParser voteParser;

  Stream<DeliberationEvent> run({
    required String sessionId,
    required String question,
    required InteractionMode mode,
    required List<CouncilMember> members,
    required List<Expert> experts,
    required List<Committee> committees,
    required bool autoMatch,
    required List<String> manualIds,
    SessionComplexity? complexityOverride,
    DateTime? startedAt,
    /// 圆桌议事：用户在会议进行中要求追加一轮真实研究时置为 true。
    /// 只有真正再调用一次模型才会产生该轮发言，绝不伪造内容。
    bool Function()? extraResearchGate,
  }) async* {
    final plan = orchestrator.plan(
      question: question,
      members: members,
      experts: experts,
      committees: committees,
      mode: mode,
      autoMatch: autoMatch,
      manualIds: manualIds,
      complexityOverride: complexityOverride,
    );
    final cfg = await provider.config.load();
    final began = startedAt ?? DateTime.now();
    var meta = AiRunMeta(
      providerLabel: cfg.providerLabel,
      model: cfg.model,
      baseUrlHost: cfg.safeHost,
      startedAt: began,
    );
    final guard = _RunGuard(plan.budget, began);
    final participants = <CouncilMember>[
      for (final id in plan.participantIds)
        for (final m in members)
          if (m.id == id && m.active && !m.isCore) m,
    ];
    final speechLog = <Speech>[];
    final votes = <VoteRecord>[];
    // 圆桌议事：记录真实的质询关系（ID 级），供「被质疑者优先回应」与
    // 结构化互动解析使用；不使用正文里的姓名匹配。
    final questionedIds = <String>[];
    final questionerByTarget = <String, String>{};
    final questionSpeechByTarget = <String, String>{};
    var index = 0;

    DeliberationEvent event({
      required DeliberationEventKind kind,
      required SessionRunStatus stage,
      String? memberId,
      MemberVisualState? visualState,
      Speech? speech,
      ChairReport? report,
      String? message,
      DeliberationPlan? planInfo,
      VoteRecord? vote,
      String? targetMemberId,
      String? targetSpeechId,
      String? interaction,
    }) => DeliberationEvent(
      kind: kind,
      sessionId: sessionId,
      stage: stage,
      memberId: memberId,
      visualState: visualState,
      speech: speech,
      report: report,
      message: message,
      meta: meta,
      plan: planInfo,
      vote: vote,
      targetMemberId: targetMemberId,
      targetSpeechId: targetSpeechId,
      interaction: interaction,
    );

    Speech makeSpeech({
      required String speakerId,
      required String speakerName,
      required String speakerRole,
      required SpeechPhase phase,
      required SpeechStance stance,
      required String content,
      required String artId,
      required int round,
      String? targetName,
      String? id,
      bool isChair = false,
      String? targetMemberId,
      String? sourceSpeechId,
      String? interaction,
    }) => Speech(
      id: id ?? newId('sp'),
      speakerId: speakerId,
      speakerName: speakerName,
      speakerRole: speakerRole,
      phase: phase,
      stance: stance,
      content: content.trim(),
      index: index++,
      at: DateTime.now(),
      targetName: targetName,
      isChair: isChair,
      artId: artId,
      round: round,
      targetMemberId: targetMemberId,
      sourceSpeechId: sourceSpeechId,
      interaction: interaction,
    );

    yield event(
      kind: DeliberationEventKind.stage,
      stage: SessionRunStatus.preparing,
      planInfo: plan,
    );

    try {
      // ── 第 1 轮：独立分析（提示词里不含任何其他议员发言） ──────────
      yield event(
        kind: DeliberationEventKind.stage,
        stage: SessionRunStatus.independent,
      );
      for (final member in participants) {
        yield event(
          kind: DeliberationEventKind.memberState,
          stage: SessionRunStatus.independent,
          memberId: member.id,
          visualState: MemberVisualState.thinking,
        );
        guard.check();
        // v0.2.1：同一次模型调用里明确区分「详细分析」与「最终表决」两步，
        // 完整论证进入 detailed_reasoning，简短字段供 UI 快速比较。
        // 模型网关、调度器与预算计算均未改动。
        final reply = await provider.chat(
          system: PersonaPrompts.voteSystemFor(member),
          user: PersonaPrompts.voteUser(question: question, member: member),
          timeout: plan.budget.perCallTimeout,
        );
        guard.record(reply);
        meta = _bump(meta, guard);
        final speechId = newId('sp');
        final vote = voteParser.parse(
          raw: reply.text,
          memberId: member.id,
          speechId: speechId,
          memberName: member.name,
          memberRole: member.role,
          domains: member.domains,
          artId: member.artId,
        );
        votes.add(vote);
        // 立场优先来自结构化 vote 字段；解析失败才回退到文本识别，
        // 绝不根据摘要文字改写议员投票。
        final stance = vote.parsed && vote.vote != null
            ? vote.vote!.speechStance
            : PersonaPrompts.detectStance(reply.text);
        final speech = makeSpeech(
          id: speechId,
          speakerId: member.id,
          speakerName: member.name,
          speakerRole: member.role,
          phase: SpeechPhase.independent,
          stance: stance,
          content: reply.text,
          artId: member.artId,
          round: 1,
        );
        speechLog.add(speech);
        yield event(
          kind: DeliberationEventKind.vote,
          stage: SessionRunStatus.independent,
          memberId: member.id,
          visualState: vote.parsed
              ? PersonaPrompts.visualFor(stance, reply.text)
              : MemberVisualState.warning,
          vote: vote,
        );
        yield event(
          kind: DeliberationEventKind.speech,
          stage: SessionRunStatus.independent,
          memberId: member.id,
          visualState: PersonaPrompts.visualFor(stance, reply.text),
          speech: speech,
        );
      }

      final independent = List<Speech>.from(speechLog);

      // ── 第 2 轮：交叉质疑（只有存在可质疑的他人发言时才进行） ──────
      if (plan.rounds >= 2 && independent.length >= 2) {
        yield event(
          kind: DeliberationEventKind.stage,
          stage: SessionRunStatus.crossExam,
        );
        for (var i = 0; i < participants.length; i++) {
          final member = participants[i];
          // 动态规则：没有可质疑的他人发言时不硬凑一轮；有则优先挑
          // 与自己立场不同的真实发言，并按轮转分散目标，避免全场同质询一人。
          if (DeliberationRules.shouldSkipCrossExam(
            memberId: member.id,
            independentSpeeches: independent,
          )) {
            continue;
          }
          final Speech? picked = DeliberationRules.pickTarget(
            memberId: member.id,
            independentSpeeches: independent,
            turnIndex: i,
          );
          if (picked == null) continue;
          final target = picked;
          yield event(
            kind: DeliberationEventKind.memberState,
            stage: SessionRunStatus.crossExam,
            memberId: member.id,
            visualState: MemberVisualState.thinking,
          );
          guard.check();
          final reply = await provider.chat(
            system: PersonaPrompts.systemFor(member),
            user: PersonaPrompts.crossExamUser(
              question: question,
              member: member,
              target: target,
              visibleSpeeches: independent,
            ),
            timeout: plan.budget.perCallTimeout,
          );
          guard.record(reply);
          meta = _bump(meta, guard);
          final speech = makeSpeech(
            speakerId: member.id,
            speakerName: member.name,
            speakerRole: member.role,
            phase: SpeechPhase.crossExam,
            stance: SpeechStance.question,
            content: reply.text,
            artId: member.artId,
            round: 2,
            targetName: target.speakerName,
            targetMemberId: target.speakerId,
            sourceSpeechId: target.id,
            interaction: 'question',
          );
          speechLog.add(speech);
          questionedIds.add(target.speakerId);
          questionerByTarget.putIfAbsent(target.speakerId, () => member.id);
          questionSpeechByTarget.putIfAbsent(target.speakerId, () => speech.id);
          yield event(
            kind: DeliberationEventKind.speech,
            stage: SessionRunStatus.crossExam,
            memberId: member.id,
            visualState: PersonaPrompts.visualFor(
              SpeechStance.question,
              reply.text,
            ),
            speech: speech,
            targetMemberId: target.speakerId,
            targetSpeechId: target.id,
            interaction: 'question',
          );
        }
      }

      // ── 第 3 轮：回应 / 修正观点 / 专家补充研究 ────────────────────
      if (plan.rounds >= 3) {
        yield event(
          kind: DeliberationEventKind.stage,
          stage: SessionRunStatus.followUp,
        );
        // 动态规则：被质疑者优先回应。顺序来自上一轮真实质询目标，
        // 不是从发言正文里找名字，也不是固定取前三位。
        final orderedIds = DeliberationRules.responseOrder(
          participantIds: participants.map((CouncilMember m) => m.id).toList(),
          questionedIds: questionedIds,
          limit: 3,
        );
        final responders = <CouncilMember>[
          for (final id in orderedIds)
            for (final m in participants)
              if (m.id == id) m,
        ];
        for (final member in responders) {
          yield event(
            kind: DeliberationEventKind.memberState,
            stage: SessionRunStatus.followUp,
            memberId: member.id,
            visualState: MemberVisualState.thinking,
          );
          guard.check();
          final reply = await provider.chat(
            system: PersonaPrompts.systemFor(member),
            user: PersonaPrompts.responseUser(
              question: question,
              member: member,
              visibleSpeeches: speechLog,
            ),
            timeout: plan.budget.perCallTimeout,
          );
          guard.record(reply);
          meta = _bump(meta, guard);
          // 互动关系来自真实模型输出（本轮立场）与结构化表决（上一轮立场）
          // 的比较，以及本轮真实质询事件的 ID，不做姓名文本匹配。
          final questioner = questionerByTarget[member.id];
          final questionSpeechId = questionSpeechByTarget[member.id];
          final ownVote = votes
              .where((VoteRecord v) => v.memberId == member.id)
              .firstOrNull;
          final nowStance = PersonaPrompts.detectStance(reply.text);
          final changed = ownVote?.parsed == true &&
              ownVote!.vote != null &&
              nowStance != SpeechStance.neutral &&
              ownVote.vote!.speechStance != SpeechStance.neutral &&
              ownVote.vote!.speechStance != nowStance;
          final relation = changed
              ? 'revise'
              : (questionSpeechId != null ? 'quote' : 'response');
          final speech = makeSpeech(
            speakerId: member.id,
            speakerName: member.name,
            speakerRole: member.role,
            phase: SpeechPhase.followUp,
            // 立场来自本轮模型输出的程序化解析，不再固定写「补充」，
            // 圆桌据此才能真实区分反驳 / 赞同 / 补充 / 修正。
            stance: PersonaPrompts.detectStance(reply.text),
            content: reply.text,
            artId: member.artId,
            round: 3,
            targetMemberId: questioner,
            sourceSpeechId: questionSpeechId,
            interaction: relation,
          );
          speechLog.add(speech);
          yield event(
            kind: DeliberationEventKind.speech,
            stage: SessionRunStatus.followUp,
            memberId: member.id,
            visualState: MemberVisualState.speaking,
            speech: speech,
            targetMemberId: questioner,
            targetSpeechId: questionSpeechId,
            interaction: relation,
          );
        }

        if (plan.expertIds.isNotEmpty) {
          for (final e in experts) {
            if (!plan.expertIds.contains(e.id)) continue;
            guard.check();
            final reply = await provider.chat(
              system: PersonaPrompts.systemFor(
                CouncilMember(
                  id: e.id,
                  name: e.name,
                  role: '临时专家',
                  domains: <String>[e.field],
                  personality: '专业、克制、只谈可判断的内容',
                  thinkingBias: '以证据与可验证性为先',
                  currentStatus: '临时受邀',
                  artId: 'expert',
                ),
              ),
              user: PersonaPrompts.expertUser(
                question: question,
                expertName: e.name,
                field: e.field,
                visibleSpeeches: speechLog,
              ),
              timeout: plan.budget.perCallTimeout,
            );
            guard.record(reply);
            meta = _bump(meta, guard);
            final speech = makeSpeech(
              speakerId: e.id,
              speakerName: e.name,
              speakerRole: '临时专家 · ${e.field}',
              phase: SpeechPhase.followUp,
              stance: SpeechStance.supplement,
              content: reply.text,
              artId: 'expert',
              round: 3,
            );
            speechLog.add(speech);
            yield event(
              kind: DeliberationEventKind.speech,
              stage: SessionRunStatus.followUp,
              visualState: MemberVisualState.warning,
              speech: speech,
            );
            break;
          }
        }
      }

      // ── 追加研究轮：仅在用户于圆桌里主动要求时进行，且必须真的调模型 ──
      if (extraResearchGate?.call() ?? false) {
        yield event(
          kind: DeliberationEventKind.stage,
          stage: SessionRunStatus.research,
          message: '用户要求追加一轮研究',
        );
        final researcher = questionedIds.isEmpty
            ? participants.first
            : participants
                .where((CouncilMember m) => m.id == questionedIds.first)
                .firstOrNull ??
                participants.first;
        yield event(
          kind: DeliberationEventKind.memberState,
          stage: SessionRunStatus.research,
          memberId: researcher.id,
          visualState: MemberVisualState.thinking,
        );
        guard.check();
        final reply = await provider.chat(
          system: PersonaPrompts.systemFor(researcher),
          user: PersonaPrompts.researchUser(
            question: question,
            member: researcher,
            visibleSpeeches: speechLog,
          ),
          timeout: plan.budget.perCallTimeout,
        );
        guard.record(reply);
        meta = _bump(meta, guard);
        final speech = makeSpeech(
          speakerId: researcher.id,
          speakerName: researcher.name,
          speakerRole: researcher.role,
          phase: SpeechPhase.followUp,
          stance: SpeechStance.supplement,
          content: reply.text,
          artId: researcher.artId,
          round: plan.rounds + 1,
          interaction: 'research',
        );
        speechLog.add(speech);
        yield event(
          kind: DeliberationEventKind.speech,
          stage: SessionRunStatus.research,
          memberId: researcher.id,
          visualState: MemberVisualState.speaking,
          speech: speech,
          interaction: 'research',
        );
      }

      // ── 议长汇总：严格结构化报告，失败不伪装成功 ────────────────────
      yield event(
        kind: DeliberationEventKind.stage,
        stage: SessionRunStatus.summarizing,
      );
      guard.check();
      final dissent = PersonaPrompts.extractDissent(speechLog);
      final chairSystem = PersonaPrompts.chairSystem(
        orchestrator.chairLabel(mode),
        mode,
      );
      final chairUser = PersonaPrompts.chairUser(
        question: question,
        speeches: speechLog,
        participantNames: participants.map((m) => m.name).toList(),
        dissentNotes: dissent,
        // v0.2.1：议长必须看到真实结构化投票，而不是从摘要推断立场。
        votes: votes,
      );
      var chairReply = await provider.chat(
        system: chairSystem,
        user: chairUser,
        maxTokens: 1400,
        timeout: plan.budget.perCallTimeout,
      );
      guard.record(chairReply);
      meta = _bump(meta, guard);

      late ChairReport report;
      try {
        report = parser.parse(
          chairReply.text,
          speeches: speechLog,
          dissentNotes: dissent,
          votes: votes,
        );
      } on ModelException catch (e) {
        if (e.kind != ModelErrorKind.invalidResponse) rethrow;
        // 只重试一次，且明确不计为「成功绕过」。
        guard.check();
        chairReply = await provider.chat(
          system: '$chairSystem\n上次输出无法解析。只输出 JSON 对象，不要任何其它文字。',
          user: '$chairUser\n只输出 JSON。',
          maxTokens: 1400,
          timeout: plan.budget.perCallTimeout,
        );
        guard.record(chairReply);
        meta = _bump(meta, guard);
        report = parser.parse(
          chairReply.text,
          speeches: speechLog,
          dissentNotes: dissent,
          votes: votes,
        );
      }

      final chairSpeech = makeSpeech(
        speakerId: 'chair',
        speakerName: orchestrator.chairLabel(mode),
        speakerRole: '议长',
        phase: SpeechPhase.chairSummary,
        stance: SpeechStance.summary,
        content: report.recommendation,
        artId: 'core',
        round: plan.rounds + 1,
        isChair: true,
      );
      speechLog.add(chairSpeech);
      meta = meta.copyWith(finishedAt: DateTime.now());

      yield event(
        kind: DeliberationEventKind.chairReport,
        stage: SessionRunStatus.summarizing,
        report: report,
      );
      yield event(
        kind: DeliberationEventKind.speech,
        stage: SessionRunStatus.summarizing,
        speech: chairSpeech,
        visualState: MemberVisualState.speaking,
      );
      yield event(
        kind: DeliberationEventKind.finished,
        stage: SessionRunStatus.completed,
        message: report.recommendation,
        report: report,
      );
    } on ModelException catch (e) {
      yield event(
        kind: DeliberationEventKind.failed,
        stage: SessionRunStatus.failed,
        message: e.userMessage,
      );
    } catch (_) {
      // 不输出原始异常文本，避免密钥或响应体进入会议记录。
      yield event(
        kind: DeliberationEventKind.failed,
        stage: SessionRunStatus.failed,
        message: const ModelException(
          ModelErrorKind.unknown,
          '议事过程意外中断。',
        ).userMessage,
      );
    }
  }

  AiRunMeta _bump(AiRunMeta meta, _RunGuard guard) =>
      meta.copyWith(calls: guard.calls, tokens: guard.tokens);
}

/// 调用次数 / Token / 时间预算守卫。超限即失败，绝不生成「看起来完整」的会议。
class _RunGuard {
  _RunGuard(this.budget, this.startedAt);

  final RunBudget budget;
  final DateTime startedAt;
  int calls = 0;
  int tokens = 0;

  void check() {
    if (calls >= budget.maxModelCalls ||
        tokens >= budget.maxTokens ||
        DateTime.now().difference(startedAt) > budget.totalTimeout) {
      throw const ModelException(
        ModelErrorKind.budgetExceeded,
        '已达到本次议事的模型调用 / Token / 时间预算。',
      );
    }
  }

  void record(ModelReply reply) {
    calls += reply.attempts;
    final reported = reply.totalTokens;
    tokens += reported > 0 ? reported : (reply.text.length ~/ 3) + 200;
  }
}
