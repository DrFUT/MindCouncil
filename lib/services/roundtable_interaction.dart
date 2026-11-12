import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/persona_prompts.dart';

/// 圆桌议事的结构化互动关系解析器。
///
/// **硬规则（任务书）**：互动关系必须来自真实模型输出与现有会议逻辑，
/// 不能只因为一段文字里出现另一位议员的名字就判定为「质询 / 反驳 / 引用」。
/// 本解析器只接受四类证据：
/// 1. 执行器在同一条事件里给出的 `targetMemberId` / `targetSpeechId`
///    （来自真实 `Speech` 对象，ID 级引用）；
/// 2. 结构化 `VoteRecord.vote` 与后续模型输出的立场差异；
/// 3. 模型输出经既有 `PersonaPrompts.detectStance` 得到的程序化立场；
/// 4. 议事阶段（`SpeechPhase`）与调度规则。
/// `Speech.targetName` 只用于显示，绝不参与判定。
class RoundtableInteractionResolver {
  const RoundtableInteractionResolver();

  /// 把一条真实会议事件 + 对应发言解析成圆桌互动关系。
  RoundtableInteraction resolve({
    required Speech speech,
    DeliberationEvent? event,
    InteractionContext? context,
  }) {
    final ctx = context ?? const InteractionContext();
    final targetId = event?.targetMemberId ?? speech.targetMemberId;
    final sourceId = event?.targetSpeechId ?? speech.sourceSpeechId;
    final protocol = event?.interaction ?? speech.interaction;

    // 用户介入本身就是会议事件，不伪装成议员之间的互动。
    if (speech.isUser || event?.kind == DeliberationEventKind.userIntervention) {
      return const RoundtableInteraction(
        evidence: InteractionEvidence.userDirective,
        note: '用户主动介入，已写入会议记录',
      );
    }

    // 议长汇总不属于议员之间的互动。
    if (speech.isChair || speech.phase == SpeechPhase.chairSummary) {
      return const RoundtableInteraction(
        evidence: InteractionEvidence.phaseRule,
        note: '议长汇总，不作为议员互动',
      );
    }

    // 模型自身在结构化协议里声明的关系，优先级最高。
    if (protocol != null && protocol.isNotEmpty && protocol != 'none') {
      final kind = _kindFromProtocol(protocol);
      return RoundtableInteraction(
        kind: kind,
        targetMemberId: targetId,
        sourceSpeechId: sourceId,
        targetName: speech.targetName,
        evidence: kind == InteractionKind.none
            ? InteractionEvidence.phaseRule
            : InteractionEvidence.modelProtocol,
        note: '来自模型输出的结构化关系字段',
      );
    }

    // 交叉质询：执行器明确挑中了一条真实发言，这是最强的证据。
    if (speech.phase == SpeechPhase.crossExam && targetId != null) {
      return RoundtableInteraction(
        kind: InteractionKind.question,
        targetMemberId: targetId,
        sourceSpeechId: sourceId,
        targetName: speech.targetName,
        evidence: InteractionEvidence.eventTarget,
        note: sourceId == null
            ? '质询对象由议事执行器指定'
            : '质询对象为一条真实发言（含原文引用）',
      );
    }

    // 回应 / 修正：被质疑者优先回应，目标 = 实际质询者（ID 级）。
    if (speech.phase == SpeechPhase.followUp) {
      final questioner = ctx.questionerByTarget[speech.speakerId] ?? targetId;
      final initial = ctx.initialVotes[speech.speakerId];
      final now = PersonaPrompts.detectStance(speech.content);
      final revised = initial?.parsed == true &&
          initial!.vote != null &&
          _stanceChanged(initial.vote!.speechStance, now);

      if (revised) {
        return RoundtableInteraction(
          kind: InteractionKind.revise,
          targetMemberId: questioner,
          sourceSpeechId: sourceId ?? ctx.questionSpeechByTarget[speech.speakerId],
          targetName: speech.targetName,
          evidence: InteractionEvidence.structuredVote,
          note: '与本人结构化表决立场相比发生修正',
        );
      }
      if (questioner != null) {
        final hasQuote = sourceId != null ||
            ctx.questionSpeechByTarget.containsKey(speech.speakerId);
        final kind = switch (now) {
          SpeechStance.oppose => InteractionKind.rebut,
          SpeechStance.support => InteractionKind.agree,
          SpeechStance.question => InteractionKind.question,
          SpeechStance.supplement => InteractionKind.supplement,
          _ => hasQuote ? InteractionKind.quote : InteractionKind.response,
        };
        final byStance = kind == InteractionKind.rebut ||
            kind == InteractionKind.agree ||
            kind == InteractionKind.question ||
            kind == InteractionKind.supplement;
        return RoundtableInteraction(
          kind: kind,
          targetMemberId: questioner,
          sourceSpeechId: sourceId ?? ctx.questionSpeechByTarget[speech.speakerId],
          targetName: speech.targetName,
          evidence: byStance
              ? InteractionEvidence.phaseRule
              : InteractionEvidence.eventTarget,
          note: byStance
              ? '程序化立场来自本轮模型输出，质询者来自会议事件'
              : '被质疑者优先回应，质询者由会议事件确定',
        );
      }
      return RoundtableInteraction(
        kind: InteractionKind.supplement,
        sourceSpeechId: sourceId,
        targetName: speech.targetName,
        evidence: InteractionEvidence.phaseRule,
        note: '回应轮中的独立补充，没有可核验的质询对象',
      );
    }

    // 专家 / 追加研究轮。
    if (event?.stage == SessionRunStatus.research ||
        speech.interaction == 'research') {
      return const RoundtableInteraction(
        kind: InteractionKind.research,
        evidence: InteractionEvidence.phaseRule,
        note: '用户要求追加的一轮真实模型研究',
      );
    }

    // 有明确目标、且模型输出为反对 / 质疑 → 反驳；支持 → 赞同。
    if (targetId != null && speech.stance == SpeechStance.oppose) {
      return RoundtableInteraction(
        kind: InteractionKind.rebut,
        targetMemberId: targetId,
        sourceSpeechId: sourceId,
        targetName: speech.targetName,
        evidence: InteractionEvidence.phaseRule,
        note: '基于模型输出的反对立场与事件目标',
      );
    }
    if (targetId != null && speech.stance == SpeechStance.support) {
      return RoundtableInteraction(
        kind: InteractionKind.agree,
        targetMemberId: targetId,
        sourceSpeechId: sourceId,
        targetName: speech.targetName,
        evidence: InteractionEvidence.phaseRule,
        note: '基于模型输出的支持立场与事件目标',
      );
    }

    return const RoundtableInteraction();
  }

  bool _stanceChanged(SpeechStance before, SpeechStance after) {
    if (before == SpeechStance.neutral || after == SpeechStance.neutral) {
      return false; // 中立 / 无法解析时不臆造「修正」
    }
    return before != after;
  }

  InteractionKind _kindFromProtocol(String raw) => switch (raw) {
    'question' => InteractionKind.question,
    'response' => InteractionKind.response,
    'quote' => InteractionKind.quote,
    'rebut' => InteractionKind.rebut,
    'agree' => InteractionKind.agree,
    'supplement' => InteractionKind.supplement,
    'revise' => InteractionKind.revise,
    'research' => InteractionKind.research,
    _ => InteractionKind.none,
  };
}

/// 解析互动关系时需要的会议事实。全部来自真实事件与已落盘的结构化记录。
class InteractionContext {
  const InteractionContext({
    this.initialVotes = const <String, VoteRecord>{},
    this.questionerByTarget = const <String, String>{},
    this.questionSpeechByTarget = const <String, String>{},
    this.speechById = const <String, Speech>{},
  });

  final Map<String, VoteRecord> initialVotes;

  /// 被质疑者 → 质询者。
  final Map<String, String> questionerByTarget;

  /// 被质疑者 → 对应的质询发言 ID。
  final Map<String, String> questionSpeechByTarget;
  final Map<String, Speech> speechById;

  /// 从一场已结束的会议重建上下文（旧记录没有结构化字段时得到空关系，不臆造）。
  factory InteractionContext.fromSession(
    Iterable<Speech> speeches,
    Iterable<VoteRecord> votes,
  ) {
    final initial = <String, VoteRecord>{
      for (final v in votes) v.memberId: v,
    };
    final byId = <String, Speech>{for (final s in speeches) s.id: s};
    final questioner = <String, String>{};
    final questionSpeech = <String, String>{};
    for (final s in speeches) {
      if (s.phase != SpeechPhase.crossExam) continue;
      // 旧记录只有 targetName（展示用文字），没有可核验的 ID：
      // 宁可判定为「无互动」，也绝不从名字反推关系。
      final target = s.targetMemberId;
      if (target == null || target == s.speakerId) continue;
      questioner.putIfAbsent(target, () => s.speakerId);
      final source = s.sourceSpeechId;
      if (source != null) questionSpeech.putIfAbsent(target, () => s.id);
    }
    return InteractionContext(
      initialVotes: initial,
      questionerByTarget: questioner,
      questionSpeechByTarget: questionSpeech,
      speechById: byId,
    );
  }

}

/// 多轮辩论的动态调度规则（纯函数，便于独立测试）。
class DeliberationRules {
  const DeliberationRules._();

  /// 被质疑者优先回应：先按真实质询目标排序，再补足其余参与者。
  /// [questionedIds] 来自执行器挑中的 `Speech.speakerId`，不是文本匹配结果。
  static List<String> responseOrder({
    required List<String> participantIds,
    required List<String> questionedIds,
    int limit = 3,
  }) {
    final ordered = <String>[];
    final seen = <String>{};
    for (final id in questionedIds) {
      if (participantIds.contains(id) && seen.add(id)) ordered.add(id);
    }
    for (final id in participantIds) {
      if (ordered.length >= limit) break;
      if (seen.add(id)) ordered.add(id);
    }
    return ordered.take(limit).toList(growable: false);
  }

  /// 交叉质询跳过规则：没有可质疑的他人发言，或议员已暂停参与。
  static bool shouldSkipCrossExam({
    required String memberId,
    required List<Speech> independentSpeeches,
    Set<String> inactiveIds = const <String>{},
  }) {
    if (inactiveIds.contains(memberId)) return true;
    return !independentSpeeches.any(
      (Speech s) => s.speakerId != memberId && !s.isUser,
    );
  }

  /// 质询目标：优先选择立场与自己不同的真实发言，避免全场都质询同一条。
  /// 只读取 `Speech` 的结构化字段，不读取正文里的名字。
  static Speech? pickTarget({
    required String memberId,
    required List<Speech> independentSpeeches,
    required int turnIndex,
  }) {
    final candidates = independentSpeeches
        .where((Speech s) => s.speakerId != memberId && !s.isUser)
        .toList(growable: false);
    if (candidates.isEmpty) return null;
    final own = independentSpeeches
        .where((Speech s) => s.speakerId == memberId)
        .toList(growable: false);
    final ownStance = own.isEmpty ? null : own.first.stance;
    final different = candidates
        .where((Speech s) => ownStance != null && s.stance != ownStance)
        .toList(growable: false);
    final pool = different.isEmpty ? candidates : different;
    return pool[turnIndex % pool.length];
  }

  /// 提前结束只能由用户显式触发；这里只给出安全边界提示，
  /// 绝不自动伪造议长总结或把未完成的会议标成成功。
  static const String earlyEndNote =
      '你提前结束了本次议事；已产生的发言与表决全部保留，未生成议长总结。';
}
