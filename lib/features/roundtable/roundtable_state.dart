import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';

/// 圆桌角色姿态。独立于既有的 [MemberVisualState]：
/// 旧枚举与像素素材一一对应、被其它页面与持久化使用，这里不改动它，
/// 由 `roundtable_actor.dart` 把新姿态映射到既有素材状态。
enum RoundtablePose {
  seated,
  thinking,
  walking,
  speaking,
  listening,
  returning,
  voting,
  absent,
  warning,
}

extension RoundtablePoseX on RoundtablePose {
  String get label => switch (this) {
    RoundtablePose.seated => '在席',
    RoundtablePose.thinking => '思考中',
    RoundtablePose.walking => '走向发言区',
    RoundtablePose.speaking => '发言中',
    RoundtablePose.listening => '聆听',
    RoundtablePose.returning => '回席',
    RoundtablePose.voting => '表决',
    RoundtablePose.absent => '缺席',
    RoundtablePose.warning => '警示',
  };

  bool get atFloor => switch (this) {
    RoundtablePose.walking ||
    RoundtablePose.speaking ||
    RoundtablePose.returning => true,
    _ => false,
  };
}

/// 圆桌议事阶段。与 `SessionRunStatus` 分开：这里只描述**场景表现**，
/// 会议流程状态仍以持久化的 `session.runStatus` 为唯一事实来源。
enum RoundtablePhase {
  idle,
  preparing,
  independent,
  crossExam,
  followUp,
  research,
  summarizing,
  voting,
  finished,
  failed,
}

extension RoundtablePhaseX on RoundtablePhase {
  String get label => switch (this) {
    RoundtablePhase.idle => '议会待命',
    RoundtablePhase.preparing => '分析议题 · 调度议员',
    RoundtablePhase.independent => '第一轮 · 独立陈述',
    RoundtablePhase.crossExam => '第二轮 · 交叉质询',
    RoundtablePhase.followUp => '第三轮 · 回应与补充',
    RoundtablePhase.research => '追加研究轮',
    RoundtablePhase.summarizing => '议长汇总',
    RoundtablePhase.voting => '全体表决',
    RoundtablePhase.finished => '议事完成 · 待你裁定',
    RoundtablePhase.failed => '议事中断',
  };
}

RoundtablePhase phaseOf(SessionRunStatus status) => switch (status) {
  SessionRunStatus.draft => RoundtablePhase.idle,
  SessionRunStatus.preparing => RoundtablePhase.preparing,
  SessionRunStatus.independent => RoundtablePhase.independent,
  SessionRunStatus.crossExam => RoundtablePhase.crossExam,
  SessionRunStatus.followUp => RoundtablePhase.followUp,
  SessionRunStatus.research => RoundtablePhase.research,
  SessionRunStatus.summarizing => RoundtablePhase.summarizing,
  SessionRunStatus.completed => RoundtablePhase.finished,
  SessionRunStatus.failed => RoundtablePhase.failed,
  SessionRunStatus.cancelled => RoundtablePhase.failed,
};

/// 互动关系的**证据来源**。
///
/// 任务书硬规则：不能仅凭文本里出现另一个议员的名字就认定互动。
/// 因此每条互动都必须标注它来自哪一种可核验的事实：
/// - [eventTarget]：执行器挑中的真实发言对象（ID 级，不是名字匹配）；
/// - [structuredVote]：结构化表决记录（vote 字段）之间的立场变化；
/// - [modelProtocol]：模型输出的结构化字段；
/// - [phaseRule]：议事阶段 + 程序化立场（来自模型输出的解析结果）；
/// - [userDirective]：用户主动介入形成的会议事件。
enum InteractionEvidence {
  none,
  eventTarget,
  structuredVote,
  modelProtocol,
  phaseRule,
  userDirective,
}

enum InteractionKind {
  none,
  question,
  response,
  quote,
  rebut,
  agree,
  supplement,
  revise,
  research,
}

extension InteractionKindX on InteractionKind {
  String get label => switch (this) {
    InteractionKind.none => '独立陈述',
    InteractionKind.question => '质询',
    InteractionKind.response => '回应',
    InteractionKind.quote => '引用',
    InteractionKind.rebut => '反驳',
    InteractionKind.agree => '赞同',
    InteractionKind.supplement => '补充',
    InteractionKind.revise => '观点修正',
    InteractionKind.research => '补充研究',
  };
}

/// 一条结构化互动关系。旧会议记录不含这些字段时一律是 `none`，不臆造关系。
class RoundtableInteraction {
  const RoundtableInteraction({
    this.kind = InteractionKind.none,
    this.targetMemberId,
    this.sourceSpeechId,
    this.targetName,
    this.evidence = InteractionEvidence.none,
    this.note = '',
  });

  final InteractionKind kind;
  final String? targetMemberId;
  final String? sourceSpeechId;

  /// 仅供展示。判定关系时**绝不**用它做文本匹配。
  final String? targetName;
  final InteractionEvidence evidence;
  final String note;

  bool get hasTarget => targetMemberId != null && targetMemberId!.isNotEmpty;

  static const RoundtableInteraction none = RoundtableInteraction();
}

/// 一个席位：身份固定、姿态可变。`index` 决定物理位置，永不随发言顺序重排。
class RoundtableSeat {
  const RoundtableSeat({
    required this.index,
    required this.memberId,
    required this.name,
    required this.role,
    required this.artId,
    this.pose = RoundtablePose.seated,
    this.present = true,
    this.stance,
    this.interaction = RoundtableInteraction.none,
    this.spoke = false,
  });

  final int index;
  final String memberId;
  final String name;
  final String role;
  final String artId;
  final RoundtablePose pose;
  final bool present;
  final VoteStance? stance;
  final RoundtableInteraction interaction;
  final bool spoke;

  RoundtableSeat copyWith({
    RoundtablePose? pose,
    VoteStance? stance,
    RoundtableInteraction? interaction,
    bool? spoke,
    bool? present,
  }) => RoundtableSeat(
    index: index,
    memberId: memberId,
    name: name,
    role: role,
    artId: artId,
    pose: pose ?? this.pose,
    present: present ?? this.present,
    stance: stance ?? this.stance,
    interaction: interaction ?? this.interaction,
    spoke: spoke ?? this.spoke,
  );
}

/// 时间线里的一「拍」。会议逻辑（模型调用 / 落盘）与它完全解耦：
/// 跳过某一拍只改变呈现进度，不会删除发言、不会越过裁定节点。
enum RtCueKind {
  stage,
  thinking,
  walking,
  speaking,
  returning,
  chairReport,
  voteReveal,
  voteSummary,
  userIntervention,
  finished,
  failed,
  research,
}

class RoundtableCue {
  const RoundtableCue({
    required this.kind,
    required this.hold,
    this.memberId,
    this.seatIndex,
    this.speech,
    this.vote,
    this.label,
    this.interaction = RoundtableInteraction.none,
    this.phase = RoundtablePhase.idle,
    this.gated = false,
    this.revealCount = 0,
  });

  final RtCueKind kind;
  final Duration hold;
  final String? memberId;
  final int? seatIndex;
  final Speech? speech;
  final VoteRecord? vote;
  final String? label;
  final RoundtableInteraction interaction;
  final RoundtablePhase phase;

  /// 授权 / 决策 / 结果节点：用户必须显式动作才能越过，跳过动画不得越过。
  final bool gated;

  /// `voteReveal` 亮起的票数（从 1 开始递增）。
  final int revealCount;

  bool get isAnimationOnly => switch (kind) {
    RtCueKind.walking || RtCueKind.returning || RtCueKind.thinking => true,
    _ => false,
  };

  bool get isSpeech => switch (kind) {
    RtCueKind.speaking || RtCueKind.userIntervention => true,
    _ => false,
  };
}

/// 圆桌场景对外暴露的只读快照。每次时间线推进都整体重建，避免状态漂移。
class RoundtableSceneState {
  const RoundtableSceneState({
    required this.seats,
    required this.phase,
    required this.cue,
    required this.revealedVotes,
    required this.votes,
    required this.paused,
    required this.speed,
    required this.queueLength,
    required this.cursor,
    required this.progress,
    required this.history,
    this.hasDecisionGate = false,
    this.activeSpeakerId,
    this.currentSpeech,
    this.currentInteraction = RoundtableInteraction.none,
    this.statusLine = '',
    this.failureNote,
  });

  final List<RoundtableSeat> seats;
  final RoundtablePhase phase;
  final RoundtableCue? cue;
  final int revealedVotes;
  final List<VoteRecord> votes;
  final bool paused;
  final double speed;
  final int queueLength;
  final int cursor;
  final double progress;
  final List<Speech> history;

  /// 队列里是否已经存在结果 / 失败门。历史会议一开始就能打开两层内容，
  /// 不必把整场发言重播一遍才看到决议报告。
  final bool hasDecisionGate;
  final String? activeSpeakerId;
  final Speech? currentSpeech;
  final RoundtableInteraction currentInteraction;
  final String statusLine;
  final String? failureNote;

  RoundtableSeat? seatOf(String? memberId) {
    if (memberId == null) return null;
    for (final seat in seats) {
      if (seat.memberId == memberId) return seat;
    }
    return null;
  }

  bool get atDecisionGate => cue?.gated ?? false;
}
