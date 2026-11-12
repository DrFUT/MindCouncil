import 'package:flutter/foundation.dart';

import 'package:mind_council/features/roundtable/roundtable_seats.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/roundtable_interaction.dart';

/// 圆桌议事的时间线（会议事件管理 + 场景流程状态）。
///
/// 与会议业务逻辑的关键边界：
/// - 真实模型调用、落盘、裁定仍由 `CouncilController` / `StorageService` 负责；
/// - 这里只把已经发生的 `DeliberationEvent` 排成可播放的「拍」，
///   **动画时长完全不参与会议流程判断**（跳过、加速、暂停都只改呈现）；
/// - 发言内容一旦入队就进入 `history`，跳过动画不会删除任何一条发言；
/// - `gated` 的节点（结果 / 失败 / 裁定入口）只能由用户显式确认越过。
///
/// 状态用「从头重放到 cursor」的方式整体重建，因此跳过、回看、乱序事件
/// 都不会造成席位姿态漂移。
class RoundtableTimeline extends ChangeNotifier {
  RoundtableTimeline({
    required List<RoundtableSeat> seats,
    RoundtableInteractionResolver resolver =
        const RoundtableInteractionResolver(),
  }) : _baseSeats = List<RoundtableSeat>.unmodifiable(seats),
       _resolver = resolver;

  final List<RoundtableSeat> _baseSeats;
  final RoundtableInteractionResolver _resolver;
  final List<RoundtableCue> _cues = <RoundtableCue>[];
  final List<VoteRecord> _votes = <VoteRecord>[];
  final List<Speech> _history = <Speech>[];
  final Map<String, VoteRecord> _initialVotes = <String, VoteRecord>{};
  final Map<String, String> _questionerByTarget = <String, String>{};
  final Map<String, String> _questionSpeechByTarget = <String, String>{};
  final Map<String, Speech> _speechById = <String, Speech>{};

  int _cursor = -1;
  Duration _elapsed = Duration.zero;
  double _speed = 1;
  bool _paused = false;
  bool _gateConfirmed = false;
  bool _voteRevealInserted = false;
  String? _failureNote;

  late RoundtableSceneState _scene = _rebuild();

  RoundtableSceneState get scene => _scene;
  List<RoundtableCue> get cues => List<RoundtableCue>.unmodifiable(_cues);
  List<Speech> get history => List<Speech>.unmodifiable(_history);
  List<VoteRecord> get votes => List<VoteRecord>.unmodifiable(_votes);
  bool get paused => _paused;
  bool get gateConfirmed => _gateConfirmed;
  double get speed => _speed;
  int get cursor => _cursor;
  Duration get elapsed => _elapsed;

  static const List<double> speeds = <double>[1, 2, 4];

  InteractionContext get _context => InteractionContext(
    initialVotes: Map<String, VoteRecord>.unmodifiable(_initialVotes),
    questionerByTarget: Map<String, String>.unmodifiable(_questionerByTarget),
    questionSpeechByTarget: Map<String, String>.unmodifiable(
      _questionSpeechByTarget,
    ),
    speechById: Map<String, Speech>.unmodifiable(_speechById),
  );

  /// 把一条真实会议事件接入时间线。
  void ingest(DeliberationEvent event) {
    switch (event.kind) {
      case DeliberationEventKind.stage:
        _push(
          RoundtableCue(
            kind: RtCueKind.stage,
            hold: const Duration(milliseconds: 560),
            phase: phaseOf(event.stage),
            label: event.stage.label,
          ),
        );
        break;

      case DeliberationEventKind.memberState:
        _push(
          RoundtableCue(
            kind: RtCueKind.thinking,
            hold: const Duration(milliseconds: 680),
            memberId: event.memberId,
            seatIndex: event.memberId == null
                ? null
                : RoundtableSeating.seatIndexOf(event.memberId!),
            phase: phaseOf(event.stage),
            label: '正在思考',
          ),
        );
        break;

      case DeliberationEventKind.vote:
        if (event.vote != null) {
          final vote = event.vote!;
          final i = _votes.indexWhere((VoteRecord v) => v.memberId == vote.memberId);
          if (i < 0) {
            _votes.add(vote);
          } else {
            _votes[i] = vote;
          }
          _initialVotes[vote.memberId] = vote;
        }
        break;

      case DeliberationEventKind.speech:
      case DeliberationEventKind.userIntervention:
        if (event.speech != null) _ingestSpeech(event, event.speech!);
        break;

      case DeliberationEventKind.chairReport:
        _push(
          const RoundtableCue(
            kind: RtCueKind.chairReport,
            hold: Duration(milliseconds: 1200),
            phase: RoundtablePhase.summarizing,
            label: '议长正在汇总结构化报告',
          ),
        );
        _insertVoteReveal();
        break;

      case DeliberationEventKind.finished:
        _insertVoteReveal();
        _push(
          const RoundtableCue(
            kind: RtCueKind.finished,
            hold: Duration.zero,
            phase: RoundtablePhase.finished,
            label: '议事完成 · 查看决议报告与完整档案',
            gated: true,
          ),
        );
        break;

      case DeliberationEventKind.failed:
        _failureNote = event.message ?? '议事未完成。';
        _push(
          RoundtableCue(
            kind: RtCueKind.failed,
            hold: Duration.zero,
            phase: RoundtablePhase.failed,
            label: _failureNote,
            gated: true,
          ),
        );
        break;
    }
    _refresh();
  }

  void _ingestSpeech(DeliberationEvent event, Speech speech) {
    _speechById[speech.id] = speech;
    if (!_history.any((Speech s) => s.id == speech.id)) {
      _history.add(speech);
    }
    if (speech.phase == SpeechPhase.crossExam &&
        event.targetMemberId != null &&
        event.targetMemberId != speech.speakerId) {
      _questionerByTarget.putIfAbsent(
        event.targetMemberId!,
        () => speech.speakerId,
      );
      _questionSpeechByTarget.putIfAbsent(event.targetMemberId!, () => speech.id);
    }

    final interaction = _resolver.resolve(
      speech: speech,
      event: event,
      context: _context,
    );
    final seatIndex = RoundtableSeating.seatIndexOf(speech.speakerId);
    final phase = phaseOf(event.stage);

    if (speech.isUser || event.kind == DeliberationEventKind.userIntervention) {
      _push(
        RoundtableCue(
          kind: RtCueKind.userIntervention,
          hold: _holdFor(speech.content),
          memberId: speech.speakerId,
          speech: speech,
          interaction: interaction,
          phase: phase,
          label: '你主动介入了议事',
        ),
      );
      return;
    }

    if (speech.isChair || speech.phase == SpeechPhase.chairSummary) {
      _push(
        RoundtableCue(
          kind: RtCueKind.chairReport,
          hold: _holdFor(speech.content, min: 1600),
          speech: speech,
          interaction: interaction,
          phase: RoundtablePhase.summarizing,
          label: '议长总结',
        ),
      );
      return;
    }

    // 离席 → 移动 → 发言 → 回席：四个可单独跳过的视觉拍。
    _push(
      RoundtableCue(
        kind: RtCueKind.walking,
        hold: const Duration(milliseconds: 520),
        memberId: speech.speakerId,
        seatIndex: seatIndex,
        speech: speech,
        interaction: interaction,
        phase: phase,
        label: '${speech.speakerName} 走向发言区',
      ),
    );
    _push(
      RoundtableCue(
        kind: RtCueKind.speaking,
        hold: _holdFor(speech.content),
        memberId: speech.speakerId,
        seatIndex: seatIndex,
        speech: speech,
        interaction: interaction,
        phase: phase,
        label: speech.phase.label,
      ),
    );
    _push(
      RoundtableCue(
        kind: RtCueKind.returning,
        hold: const Duration(milliseconds: 420),
        memberId: speech.speakerId,
        seatIndex: seatIndex,
        phase: phase,
        label: '${speech.speakerName} 回席',
      ),
    );
  }

  /// 全体表决：六席同时可见，逐席亮起，最后给出全体结果。
  /// 票数来自结构化 `VoteRecord`，没有表决记录时明确显示「无结构化表决」。
  void _insertVoteReveal() {
    if (_voteRevealInserted) return;
    _voteRevealInserted = true;
    if (_votes.isEmpty) {
      _push(
        const RoundtableCue(
          kind: RtCueKind.voteReveal,
          hold: Duration(milliseconds: 900),
          phase: RoundtablePhase.voting,
          label: '本场没有结构化表决记录（旧记录 / 未解析）',
          revealCount: 0,
        ),
      );
      return;
    }
    for (var i = 0; i < _votes.length; i++) {
      _push(
        RoundtableCue(
          kind: RtCueKind.voteReveal,
          hold: const Duration(milliseconds: 820),
          memberId: _votes[i].memberId,
          seatIndex: RoundtableSeating.seatIndexOf(_votes[i].memberId),
          vote: _votes[i],
          phase: RoundtablePhase.voting,
          label: _votes[i].vote?.label ?? '未形成结构化表决',
          revealCount: i + 1,
        ),
      );
    }
    _push(
      RoundtableCue(
        kind: RtCueKind.voteSummary,
        hold: const Duration(milliseconds: 1100),
        phase: RoundtablePhase.voting,
        label: '全体表决结果 · AI 议员的模型生成立场，不是你的决定',
        revealCount: _votes.length,
      ),
    );
  }

  /// 从已落盘的会议重建时间线：历史会议、旧记录、以及中途进入圆桌页面都走这里。
  void loadSession(CouncilSession session) {
    for (final v in session.votes) {
      _initialVotes.putIfAbsent(v.memberId, () => v);
      if (!_votes.any((VoteRecord e) => e.memberId == v.memberId)) {
        _votes.add(v);
      }
    }
    for (final s in session.speeches) {
      _ingestSpeech(
        DeliberationEvent(
          kind: s.isUser
              ? DeliberationEventKind.userIntervention
              : DeliberationEventKind.speech,
          sessionId: session.id,
          stage: _stageFor(s),
          memberId: s.speakerId,
          speech: s,
          // 旧记录的 targetName 只是展示文字，绝不据此反推互动关系。
          targetMemberId: s.targetMemberId,
          targetSpeechId: s.sourceSpeechId,
          interaction: s.interaction,
        ),
        s,
      );
    }
    if (session.chairReport != null) {
      _push(
        const RoundtableCue(
          kind: RtCueKind.chairReport,
          hold: Duration(milliseconds: 900),
          phase: RoundtablePhase.summarizing,
          label: '议长结构化报告',
        ),
      );
    }
    // 正在进行的会议不能提前亮票：等 chairReport / finished 事件到达再插入。
    if (session.runStatus.isTerminal ||
        session.status != SessionStatus.deliberating ||
        session.chairReport != null) {
      _insertVoteReveal();
    }
    if (session.runStatus.isTerminal || session.status != SessionStatus.deliberating) {
      if (session.runStatus == SessionRunStatus.failed ||
          session.runStatus == SessionRunStatus.cancelled) {
        _failureNote = session.failureNote ?? '议事未完成。';
        _push(
          RoundtableCue(
            kind: RtCueKind.failed,
            hold: Duration.zero,
            phase: RoundtablePhase.failed,
            label: _failureNote,
            gated: true,
          ),
        );
      } else {
        _push(
          const RoundtableCue(
            kind: RtCueKind.finished,
            hold: Duration.zero,
            phase: RoundtablePhase.finished,
            label: '议事完成 · 查看决议报告与完整档案',
            gated: true,
          ),
        );
      }
    }
    _refresh();
  }

  SessionRunStatus _stageFor(Speech s) => switch (s.phase) {
    SpeechPhase.opening || SpeechPhase.independent => SessionRunStatus.independent,
    SpeechPhase.crossExam => SessionRunStatus.crossExam,
    SpeechPhase.followUp => SessionRunStatus.followUp,
    SpeechPhase.chairSummary => SessionRunStatus.summarizing,
    SpeechPhase.user => SessionRunStatus.followUp,
  };

  /// 由页面按真实帧间隔驱动；不依赖动画控制器，测试可直接调用。
  void tick(Duration delta) {
    if (_paused || _cursor < 0 || _cursor >= _cues.length) return;
    final current = _cues[_cursor];
    if (current.gated || current.hold == Duration.zero) return;
    _elapsed += Duration(
      microseconds: (delta.inMicroseconds * _speed).round(),
    );
    if (_elapsed < current.hold) {
      _refresh();
      return;
    }
    _elapsed = Duration.zero;
    _advance();
    _refresh();
  }

  /// 跳过当前视觉表现：快进到下一拍，并连带跳过纯动画拍；
  /// 绝不越过 gated 决策节点，绝不删除任何发言内容。
  void skipVisual() {
    if (_cursor < 0 || _cursor >= _cues.length) return;
    if (_cues[_cursor].gated) return;
    var target = _cursor + 1;
    while (target < _cues.length &&
        _cues[target].isAnimationOnly &&
        !_cues[target].gated) {
      target++;
    }
    if (target >= _cues.length) return;
    _cursor = target;
    _elapsed = Duration.zero;
    _refresh();
  }

  /// 用户显式确认决策节点（例如点「查看决议报告」）后才允许越门。
  void confirmGate() {
    if (_cursor < 0 || !_cues[_cursor].gated) return;
    _gateConfirmed = true;
    if (_cursor + 1 < _cues.length) _cursor++;
    _elapsed = Duration.zero;
    _refresh();
  }

  /// 重试同一场会议时清空呈现队列。会议数据由 `retrySession` 负责清空，
  /// 这里只重置视觉时间线，避免新旧两轮的发言混在一起播放。
  void reset() {
    _cues.clear();
    _votes.clear();
    _history.clear();
    _initialVotes.clear();
    _questionerByTarget.clear();
    _questionSpeechByTarget.clear();
    _speechById.clear();
    _cursor = -1;
    _elapsed = Duration.zero;
    _paused = false;
    _gateConfirmed = false;
    _voteRevealInserted = false;
    _failureNote = null;
    _refresh();
  }

  void setSpeed(double value) {
    final next = speeds.contains(value) ? value : 1.0;
    if (next == _speed) return;
    _speed = next;
    _refresh();
  }

  void cycleSpeed() {
    final i = speeds.indexOf(_speed);
    setSpeed(speeds[(i + 1) % speeds.length]);
  }

  void pause() {
    if (_paused) return;
    _paused = true;
    _refresh();
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    _refresh();
  }

  void _advance() {
    if (_cursor + 1 >= _cues.length) return;
    _cursor++;
    _elapsed = Duration.zero;
  }

  void _push(RoundtableCue cue) {
    _cues.add(cue);
    if (_cursor < 0) {
      _cursor = 0;
      _elapsed = Duration.zero;
    }
  }

  void _refresh() {
    _scene = _rebuild();
    notifyListeners();
  }

  /// 从头重放到 cursor，得到唯一确定的场景快照。
  RoundtableSceneState _rebuild() {
    final seats = <RoundtableSeat>[
      for (final s in _baseSeats)
        s.copyWith(
          pose: s.present ? RoundtablePose.seated : RoundtablePose.absent,
          stance: null,
          interaction: const RoundtableInteraction(),
          spoke: false,
        ),
    ];
    var phase = RoundtablePhase.idle;
    var revealed = 0;
    Speech? currentSpeech;
    RoundtableInteraction currentInteraction = const RoundtableInteraction();
    var statusLine = '';
    String? activeFloorMember;

    void setPose(String? memberId, RoundtablePose pose,
        {RoundtableInteraction? interaction, bool spoke = false}) {
      if (memberId == null) return;
      final i = seats.indexWhere((RoundtableSeat s) => s.memberId == memberId);
      if (i < 0) return;
      seats[i] = seats[i].copyWith(
        pose: pose,
        interaction: interaction ?? seats[i].interaction,
        spoke: spoke || seats[i].spoke,
      );
    }

    for (var i = 0; i <= _cursor && i < _cues.length; i++) {
      final cue = _cues[i];
      phase = cue.phase;
      statusLine = cue.label ?? statusLine;
      switch (cue.kind) {
        case RtCueKind.stage:
          currentSpeech = null;
          currentInteraction = const RoundtableInteraction();
          activeFloorMember = null;
          break;
        case RtCueKind.thinking:
          setPose(cue.memberId, RoundtablePose.thinking);
          break;
        case RtCueKind.walking:
          activeFloorMember = cue.memberId;
          setPose(cue.memberId, RoundtablePose.walking);
          currentSpeech = cue.speech ?? currentSpeech;
          currentInteraction = cue.interaction;
          break;
        case RtCueKind.speaking:
          activeFloorMember = cue.memberId;
          setPose(
            cue.memberId,
            RoundtablePose.speaking,
            interaction: cue.interaction,
            spoke: true,
          );
          currentSpeech = cue.speech;
          currentInteraction = cue.interaction;
          break;
        case RtCueKind.returning:
          setPose(cue.memberId, RoundtablePose.returning);
          activeFloorMember = null;
          currentSpeech = cue.speech ?? currentSpeech;
          break;
        case RtCueKind.chairReport:
          activeFloorMember = null;
          currentSpeech = cue.speech ?? currentSpeech;
          break;
        case RtCueKind.userIntervention:
          activeFloorMember = null;
          currentSpeech = cue.speech;
          currentInteraction = cue.interaction;
          break;
        case RtCueKind.voteReveal:
          revealed = cue.revealCount;
          for (final v in _votes.take(revealed)) {
            setPose(v.memberId, RoundtablePose.voting);
            final idx = seats.indexWhere((RoundtableSeat s) => s.memberId == v.memberId);
            if (idx >= 0) seats[idx] = seats[idx].copyWith(stance: v.vote);
          }
          break;
        case RtCueKind.voteSummary:
          revealed = _votes.length;
          for (final v in _votes) {
            final idx = seats.indexWhere((RoundtableSeat s) => s.memberId == v.memberId);
            if (idx >= 0) seats[idx] = seats[idx].copyWith(stance: v.vote);
          }
          break;
        case RtCueKind.finished:
          phase = RoundtablePhase.finished;
          activeFloorMember = null;
          for (var s = 0; s < seats.length; s++) {
            seats[s] = seats[s].copyWith(
              pose: seats[s].present
                  ? RoundtablePose.seated
                  : RoundtablePose.absent,
            );
          }
          break;
        case RtCueKind.failed:
          phase = RoundtablePhase.failed;
          activeFloorMember = null;
          break;
        case RtCueKind.research:
          phase = RoundtablePhase.research;
          break;
      }
    }

    // 有人发言时，其余在席议员进入「聆听」，离席者保持缺席。
    if (activeFloorMember != null) {
      for (var i = 0; i < seats.length; i++) {
        if (seats[i].memberId == activeFloorMember || !seats[i].present) continue;
        if (seats[i].pose == RoundtablePose.seated ||
            seats[i].pose == RoundtablePose.listening) {
          seats[i] = seats[i].copyWith(pose: RoundtablePose.listening);
        }
      }
    }

    final String? activeSpeakerId = activeFloorMember;
    final total = _cues.isEmpty ? 1 : _cues.length;
    return RoundtableSceneState(
      seats: List<RoundtableSeat>.unmodifiable(seats),
      phase: phase,
      cue: _cursor >= 0 && _cursor < _cues.length ? _cues[_cursor] : null,
      revealedVotes: revealed,
      votes: List<VoteRecord>.unmodifiable(_votes),
      paused: _paused,
      speed: _speed,
      queueLength: _cues.length,
      cursor: _cursor,
      progress: ((_cursor + 1) / total).clamp(0.0, 1.0).toDouble(),
      history: List<Speech>.unmodifiable(_history),
      hasDecisionGate: _cues.any(
        (RoundtableCue c) =>
            c.gated &&
            (c.kind == RtCueKind.finished || c.kind == RtCueKind.failed),
      ),
      activeSpeakerId: activeSpeakerId,
      currentSpeech: currentSpeech,
      currentInteraction: currentInteraction,
      statusLine: statusLine,
      failureNote: _failureNote,
    );
  }

  static Duration _holdFor(String text, {int min = 1400}) {
    final ms = (850 + text.length * 11).clamp(min, 6500).toInt();
    return Duration(milliseconds: ms);
  }
}
