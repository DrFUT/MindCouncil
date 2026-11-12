import 'dart:async';

import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/roundtable/roundtable_decision.dart';
import 'package:mind_council/features/roundtable/roundtable_scene.dart';
import 'package:mind_council/features/roundtable/roundtable_seats.dart';
import 'package:mind_council/features/roundtable/roundtable_speech_panel.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/features/roundtable/roundtable_timeline.dart';
import 'package:mind_council/features/roundtable/roundtable_vote_view.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/roundtable_interaction.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/speech_card.dart';
import 'package:mind_council/widgets/vote_card.dart';

/// 圆桌议会主页面：把**现有**真实 AI 会议系统以 2.5D 圆桌方式呈现。
///
/// 不是独立 Demo：会议创建、模型调用、发言落盘、结构化表决、议长报告、
/// 用户裁定与档案全部复用 `CouncilController` / `CouncilSession`。
/// 本页只负责：事件 → 场景表现、用户控制、以及会后的两层内容入口。
class RoundtablePage extends StatefulWidget {
  const RoundtablePage({
    super.key,
    required this.sessionId,
    this.openDetail,
  });

  final String sessionId;

  /// 打开既有会议详情页的回调，由路由层注入，避免页面之间互相依赖。
  final Future<void> Function(BuildContext context, String sessionId)? openDetail;

  @override
  State<RoundtablePage> createState() => _RoundtablePageState();
}

class _RoundtablePageState extends State<RoundtablePage> {
  late CouncilController _council;
  late RoundtableTimeline _timeline;
  Timer? _pacer;
  bool _initialized = false;
  final TextEditingController _intervention = TextEditingController();

  static const Duration _tick = Duration(milliseconds: 100);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _council = CouncilScope.of(context);
    final session = _council.sessionById(widget.sessionId);
    final seats = RoundtableSeating.assign(
      participantIds: session?.participantIds ?? const <String>[],
      members: _council.state.members,
    );
    _timeline = RoundtableTimeline(seats: seats);
    if (session != null) _timeline.loadSession(session);
    _council.addRunEventListener(_onEvent);
    // 10fps 的呈现心跳。真实会议流程由模型事件驱动，与此 Timer 无关；
    // 暂停时 tick 直接返回，会议流程也由 Controller 真正暂停订阅。
    _pacer = Timer.periodic(_tick, (_) {
      if (mounted) _timeline.tick(_tick);
    });
  }

  void _onEvent(DeliberationEvent event) {
    if (event.sessionId != widget.sessionId || !mounted) return;
    _timeline.ingest(event);
  }

  @override
  void dispose() {
    _pacer?.cancel();
    _council.removeRunEventListener(_onEvent);
    _intervention.dispose();
    _timeline.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _council.sessionById(widget.sessionId);
    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('圆桌议会')),
        body: const Center(
          child: Text('这场会议已不存在', style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }

    final scene = _timeline.scene;
    final screenH = MediaQuery.of(context).size.height;
    final sceneH = (screenH * 0.40).clamp(240.0, 430.0).toDouble();
    final showVotes = scene.phase == RoundtablePhase.voting ||
        (scene.phase == RoundtablePhase.finished && scene.votes.isNotEmpty) ||
        scene.cue?.kind == RtCueKind.voteReveal;

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      appBar: AppBar(
        title: const Text('圆桌议会'),
        actions: <Widget>[
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TinyTag(
                session.isSimulated
                    ? AppConstants.simulationShort
                    : AppConstants.realAiShort,
                color: session.isSimulated
                    ? AppColors.textFaint
                    : AppColors.accent,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _timeline,
          builder: (BuildContext context, _) {
            final s = _timeline.scene;
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _Header(session: session, scene: s, paused: _timeline.paused),
                  SizedBox(
                    height: sceneH,
                    child: RoundtableScene(
                      scene: s,
                      onSeatTap: (RoundtableSeat seat) => _showSeat(seat),
                    ),
                  ),
                  if (showVotes)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: RoundtableVoteBoard(scene: s),
                    ),
                  const SizedBox(height: 8),
                  RoundtableSpeechPanel(
                    timeline: _timeline,
                    votes: session.votes,
                    onHistory: _openHistory,
                    onFullReasoning: _openFullReasoning,
                  ),
                  _Controls(
                    session: session,
                    scene: s,
                    timeline: _timeline,
                    onTogglePause: _togglePause,
                    onSpeed: _timeline.cycleSpeed,
                    onSkip: _timeline.skipVisual,
                    onIntervene: () => _openIntervention(session),
                    onExtraResearch: () => _requestExtraResearch(session),
                    onEnd: () => _confirmEnd(session),
                    onDecision: () => _openDecision(session),
                    onRetry: () => _retry(session),
                    canRetry: !session.isSimulated &&
                        (session.runStatus == SessionRunStatus.failed ||
                            session.runStatus == SessionRunStatus.cancelled),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  void _togglePause() {
    if (_timeline.paused) {
      _timeline.resume();
      _council.resumeRun();
    } else {
      _timeline.pause();
      _council.pauseRun();
    }
  }

  void _requestExtraResearch(CouncilSession session) {
    if (_council.runningSessionId != session.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('只有进行中的真实 AI 会议才能追加研究轮')),
      );
      return;
    }
    _council.requestExtraResearch(session.id);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已请求追加研究轮：将在议长汇总前再调用一次真实模型')),
    );
  }

  Future<void> _openIntervention(CouncilSession session) async {
    _intervention.clear();
    final text = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('主动介入议事'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              '你的话会作为一条会议发言写入这场会议的记录，并立即在圆桌上呈现。'
              '它不会替你作最终裁定，也不会自动修改 AI 议员的观点。',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _intervention,
              maxLines: 3,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '例如：请先核实预算上限，再讨论方案',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(_intervention.text),
            child: const Text('写入会议记录'),
          ),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    await _council.recordIntervention(session.id, text);
  }

  Future<void> _confirmEnd(CouncilSession session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('提前结束本次议事？'),
        content: const Text(
          '会议流程会真正停止；已产生的发言与表决全部保留。'
          '不会伪造议长总结，也不会把这场会议标记为成功。',
          style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续开会'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('提前结束'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _council.cancelRun(note: DeliberationRules.earlyEndNote);
    // 这是用户动作产生的真实会议状态变化，不是伪造的模型输出。
    _timeline.ingest(
      DeliberationEvent(
        kind: DeliberationEventKind.failed,
        sessionId: session.id,
        stage: SessionRunStatus.cancelled,
        message: DeliberationRules.earlyEndNote,
      ),
    );
    _timeline.pause();
  }

  void _showSeat(RoundtableSeat seat) {
    final speeches = _timeline.history
        .where((s) => s.speakerId == seat.memberId)
        .toList();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (BuildContext ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${seat.name} · 第 ${seat.index + 1} 席',
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '${seat.role} · ${seat.pose.label}'
                '${seat.stance == null ? '' : ' · ${seat.stance!.label}'}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              Text(
                speeches.isEmpty
                    ? '本场暂无发言'
                    : '本场 ${speeches.length} 条发言（完整内容见「历史发言」）',
                style: const TextStyle(color: AppColors.textFaint, fontSize: 11.5),
              ),
              if (seat.interaction.kind != InteractionKind.none)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TinyTag(
                    '当前互动：${seat.interaction.kind.label}',
                    color: AppColors.violet,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openHistory() {
    final height = MediaQuery.of(context).size.height * 0.72;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bg,
      isScrollControlled: true,
      builder: (BuildContext ctx) => SizedBox(
        height: height,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: <Widget>[
                  const Text(
                    '历史发言（全部保留）',
                    style: TextStyle(
                      color: AppColors.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  TinyTag(
                    '${_timeline.history.length} 条',
                    color: AppColors.graphite,
                  ),
                ],
              ),
            ),
            const Hairline(),
            Expanded(
              child: _timeline.history.isEmpty
                  ? const Center(
                      child: Text(
                        '暂无发言',
                        style: TextStyle(color: AppColors.textFaint),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _timeline.history.length,
                      itemBuilder: (BuildContext c, int i) =>
                          SpeechCard(speech: _timeline.history[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _openFullReasoning() {
    final session = _council.sessionById(widget.sessionId);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bg,
      isScrollControlled: true,
      builder: (BuildContext ctx) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '完整论证（默认折叠，点开可看全文）',
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const Hairline(),
            Expanded(
              child: session == null || session.votes.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          '本场没有结构化表决记录（旧会议或模拟脚本）。'
                          '原始发言仍完整保留在「历史发言」里，不会被改写。',
                          style: TextStyle(color: AppColors.textMuted),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : ListView(
                      children: <Widget>[
                        for (final v in session.votes) VoteCard(record: v),
                        const SizedBox(height: 18),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _retry(CouncilSession session) async {
    _timeline.reset();
    await _council.retrySession(session.id);
    _timeline.resume();
  }

  void _openDecision(CouncilSession session) {
    _timeline.confirmGate();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bg,
      isScrollControlled: true,
      builder: (BuildContext ctx) => RoundtableDecisionSheet(
        session: session,
        onOpenDetail: () {
          Navigator.of(ctx).pop();
          widget.openDetail?.call(context, widget.sessionId);
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.session,
    required this.scene,
    required this.paused,
  });

  final CouncilSession session;
  final RoundtableSceneState scene;
  final bool paused;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          session.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 5,
          children: <Widget>[
            TinyTag(session.mode.label, color: AppColors.violet),
            TinyTag(session.complexity.shortLabel, color: AppColors.blue),
            TinyTag('${session.rounds} 轮审议', color: AppColors.graphite),
            TinyTag(scene.phase.label, color: AppColors.accent),
            if (paused) const TinyTag('已暂停', color: AppColors.amber),
            if (!session.isSimulated)
              TinyTag(session.runStatus.label, color: AppColors.textMuted),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: scene.progress,
          minHeight: 2,
          backgroundColor: AppColors.lineSoft,
        ),
        if (!session.isSimulated)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              AppConstants.aiDisclosure,
              style: TextStyle(color: AppColors.textFaint, fontSize: 10),
            ),
          ),
      ],
    ),
  );
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.session,
    required this.scene,
    required this.timeline,
    required this.onTogglePause,
    required this.onSpeed,
    required this.onSkip,
    required this.onIntervene,
    required this.onExtraResearch,
    required this.onEnd,
    required this.onDecision,
    required this.onRetry,
    required this.canRetry,
  });

  final CouncilSession session;
  final RoundtableSceneState scene;
  final RoundtableTimeline timeline;
  final VoidCallback onTogglePause;
  final VoidCallback onSpeed;
  final VoidCallback onSkip;
  final VoidCallback onIntervene;
  final VoidCallback onExtraResearch;
  final VoidCallback onEnd;
  final VoidCallback onDecision;
  final VoidCallback onRetry;
  final bool canRetry;

  @override
  Widget build(BuildContext context) {
    final running = !session.runStatus.isTerminal &&
        session.status == SessionStatus.deliberating;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 22),
      color: AppColors.bgDeep,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: <Widget>[
              _Btn(
                icon: timeline.paused ? Icons.play_arrow : Icons.pause,
                label: timeline.paused ? '继续' : '暂停',
                onTap: onTogglePause,
                primary: true,
              ),
              _Btn(
                icon: Icons.fast_forward,
                label: '${timeline.speed.toStringAsFixed(0)}×',
                onTap: onSpeed,
              ),
              _Btn(
                icon: Icons.skip_next,
                label: '跳过视觉',
                onTap: onSkip,
              ),
              _Btn(
                icon: Icons.record_voice_over,
                label: '主动介入',
                onTap: onIntervene,
              ),
              _Btn(
                icon: Icons.science_outlined,
                label: '追加研究轮',
                onTap: running && !session.isSimulated ? onExtraResearch : null,
              ),
              _Btn(
                icon: Icons.stop_circle_outlined,
                label: '提前结束',
                onTap: running ? onEnd : null,
                danger: true,
              ),
              if (scene.atDecisionGate ||
                  scene.hasDecisionGate ||
                  scene.phase == RoundtablePhase.finished)
                _Btn(
                  icon: Icons.description_outlined,
                  label: '决议报告 / 档案',
                  onTap: onDecision,
                  primary: true,
                ),
              if (canRetry)
                _Btn(
                  icon: Icons.refresh,
                  label: '重新议事',
                  onTap: onRetry,
                ),
            ],
          ),
          const SizedBox(height: 7),
          const Text(
            '暂停会真正停止议事流程；跳过只快进画面，不删除发言、不越过裁定节点。'
            '点席位可查看该议员本场发言。',
            style: TextStyle(color: AppColors.textFaint, fontSize: 10, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _Btn extends StatelessWidget {
  const _Btn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null
        ? AppColors.textFaint
        : danger
            ? AppColors.coral
            : primary
                ? AppColors.accent
                : AppColors.textMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(color: color, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}
