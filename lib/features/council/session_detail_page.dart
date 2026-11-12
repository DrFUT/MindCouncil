import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/roundtable/roundtable_page.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';
import 'package:mind_council/widgets/speech_card.dart';
import 'package:mind_council/widgets/vote_card.dart';

String _expertName(CouncilController council, String expertId) {
  for (final expert in council.state.experts) {
    if (expert.id == expertId) return expert.name;
  }
  return '临时专家';
}

/// 会议详情：完整走通「独立分析 → 交叉质疑 → 议长总结 → 分歧 → 建议 → 用户裁定」。
class SessionDetailPage extends StatefulWidget {
  const SessionDetailPage({super.key, required this.sessionId});

  final String sessionId;

  @override
  State<SessionDetailPage> createState() => _SessionDetailPageState();
}

class _SessionDetailPageState extends State<SessionDetailPage> {
  /// null = 全部展开；数字 = 逐条重播时可见的辩论发言数。
  int? _revealed;
  final TextEditingController _inputController = TextEditingController();
  SpeechStance _stance = SpeechStance.neutral;
  bool _busy = false;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final session = council.sessionById(widget.sessionId);
    if (session == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('会议详情')),
        body: const Center(
          child: Text('会议记录不存在', style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }

    // v0.2.1：结构化表决单独用紧凑卡展示，完整论证默认折叠。
    // 旧版 / 模拟会议没有 votes 字段，走 LegacyVoteCard 兼容显示，
    // 立场沿用原记录标注，不重新推断、不改写、不丢原文。
    final votes = session.votes;
    final hasStructuredVotes = votes.isNotEmpty;
    final voteBySpeechId = <String, VoteRecord>{
      for (final VoteRecord v in votes) v.speechId: v,
    };
    final independentSpeeches = session.speeches
        .where((Speech s) => s.phase == SpeechPhase.independent)
        .toList();
    // 表决区已经完整覆盖的独立分析，不再在议事记录里重复铺开长篇全文。
    final shownInVoteSection = <String>{
      for (final Speech s in independentSpeeches)
        if (!hasStructuredVotes || voteBySpeechId.containsKey(s.id)) s.id,
    };
    final debate = session.speeches
        .where(
          (Speech s) =>
              s.phase != SpeechPhase.chairSummary &&
              !shownInVoteSection.contains(s.id),
        )
        .toList();
    Speech? chairSpeech;
    for (final speech in session.speeches) {
      if (speech.phase == SpeechPhase.chairSummary) {
        chairSpeech = speech;
        break;
      }
    }
    final visible = _revealed ?? debate.length;
    final participants = session.participantIds
        .map(council.memberById)
        .whereType<CouncilMember>()
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('会议详情'),
        actions: <Widget>[
          IconButton(
            tooltip: '在圆桌议会中查看这场会议',
            icon: const Icon(Icons.groups_2_outlined),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => RoundtablePage(
                  sessionId: widget.sessionId,
                  openDetail: (BuildContext c, String id) =>
                      Navigator.of(c).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => SessionDetailPage(sessionId: id),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: TinyTag(
                session.status.label,
                color: session.status == SessionStatus.judged
                    ? AppColors.accent
                    : AppColors.amber,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 44),
          children: <Widget>[
            _RunStatusBlock(session: session, council: council),
            // ── 议题与元信息 ──────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SimulationBadge(
                    full: true,
                    isSimulated: session.isSimulated,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    session.title,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      TinyTag(session.mode.label, color: AppColors.violet),
                      TinyTag(session.complexity.label, color: AppColors.blue),
                      TinyTag(
                        '${session.rounds} 轮审议',
                        color: AppColors.graphite,
                      ),
                      TinyTag(
                        formatWhen(session.createdAt),
                        color: AppColors.textFaint,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '主持：${session.chairLabel}　·　${session.speeches.length} 条议事记录',
                    style: const TextStyle(
                      color: AppColors.textFaint,
                      fontSize: 11.5,
                    ),
                  ),
                  if (session.committeeName != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        '承办：${session.committeeName}（模拟组织）',
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // ── 议程 ─────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                  childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  title: Text(
                    '会议议程 · ${session.agenda.length} 项',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                  ),
                  iconColor: AppColors.textFaint,
                  collapsedIconColor: AppColors.textFaint,
                  children: <Widget>[
                    for (final item in session.agenda)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '0${item.index}',
                              style: const TextStyle(
                                color: AppColors.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    item.title,
                                    style: const TextStyle(
                                      color: AppColors.text,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  if (item.note.isNotEmpty)
                                    Text(
                                      item.note,
                                      style: const TextStyle(
                                        color: AppColors.textFaint,
                                        fontSize: 11,
                                        height: 1.5,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // ── 参与议员 ──────────────────────────────────
            const SectionHeader('参与议员', subtitle: '议会根据议题动态召集，被暂停的议员不会发言'),
            SizedBox(
              height: 78,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: <Widget>[
                  for (final member in participants)
                    Padding(
                      padding: const EdgeInsets.only(right: 14),
                      child: Column(
                        children: <Widget>[
                          MindlingAvatar(artId: member.artId, size: 42),
                          const SizedBox(height: 4),
                          Text(
                            member.name,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (session.expertIds.isNotEmpty)
                    for (final expertId in session.expertIds)
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Column(
                          children: <Widget>[
                            const MindlingAvatar(artId: 'expert', size: 42),
                            const SizedBox(height: 4),
                            Text(
                              _expertName(council, expertId),
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            // ── 议员表决（v0.2.1 紧凑、统一、可纵向比较） ──────
            SectionHeader(
              hasStructuredVotes ? '议员表决' : '议员表决与独立观点',
              subtitle: hasStructuredVotes
                  ? '先读立场与一句话理由；完整论证按需展开'
                  : '旧式记录兼容显示：立场沿用原记录，原文可展开',
            ),
            if (hasStructuredVotes)
              for (final VoteRecord record in votes)
                VoteCard(
                  key: ValueKey<String>(record.speechId),
                  record: record,
                )
            else
              for (final Speech speech in independentSpeeches)
                LegacyVoteCard(
                  key: ValueKey<String>(speech.id),
                  speech: speech,
                ),
            if (!hasStructuredVotes && independentSpeeches.isEmpty)
              const EmptyView(title: '暂无表决', subtitle: '该会议没有生成议员发言。'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Text(
                session.isSimulated
                    ? AppConstants.voteDisclaimer
                    : AppConstants.realVoteDisclaimer,
                style: const TextStyle(
                  color: AppColors.textFaint,
                  fontSize: 10.5,
                  height: 1.5,
                ),
              ),
            ),
            // ── 议事记录 ──────────────────────────────────
            SectionHeader(
              '议事记录',
              action: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (_revealed != null)
                    TextButton(
                      onPressed: () => setState(() => _revealed = null),
                      child: const Text('展开全部', style: TextStyle(fontSize: 12)),
                    )
                  else
                    TextButton(
                      onPressed: debate.isEmpty
                          ? null
                          : () => setState(() => _revealed = 1),
                      child: const Text('逐条重播', style: TextStyle(fontSize: 12)),
                    ),
                ],
              ),
              subtitle: '独立观点已在上方表决区紧凑展示；此处保留质疑、回应与补充分析',
            ),
            if (debate.isEmpty)
              const EmptyView(
                title: '暂无额外辩论发言',
                subtitle: '议员观点见上方表决区；本场没有交叉质疑或回应记录。',
              )
            else ...<Widget>[
              for (int i = 0; i < visible && i < debate.length; i++)
                SpeechCard(speech: debate[i]),
              if (_revealed != null && visible < debate.length)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _revealed = visible + 1),
                    icon: const Icon(Icons.keyboard_arrow_down, size: 18),
                    label: Text('继续 · $visible / ${debate.length}'),
                  ),
                ),
            ],
            // ── 议长总结 ──────────────────────────────────
            const SectionHeader('议长总结', subtitle: '归纳共识与分歧，不替用户作决定'),
            _ChairSummaryBlock(
              chairLabel: session.chairLabel,
              content: chairSpeech?.content ?? session.chairSummary,
              artId: 'core',
            ),
            if (session.chairReport != null)
              _ChairReportBlock(report: session.chairReport!),
            // ── 保留的不同意见 ────────────────────────────
            SectionHeader(
              '保留的不同意见',
              subtitle: session.hasDissent ? '议会未强行达成一致，以下意见一并归档' : '本次未记录少数意见',
            ),
            if (!session.hasDissent)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  '无',
                  style: TextStyle(color: AppColors.textFaint, fontSize: 12),
                ),
              )
            else
              for (final note in session.dissentNotes)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Icon(
                        Icons.error_outline,
                        color: AppColors.coral,
                        size: 15,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          note,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12.5,
                            height: 1.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            // ── 最终建议 ──────────────────────────────────
            const SectionHeader('最终建议', subtitle: '仅供参考，等待你的裁定'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border(
                    left: BorderSide(
                      color: AppColors.accent.withValues(alpha: 0.85),
                      width: 3,
                    ),
                  ),
                ),
                child: Text(
                  session.recommendation,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 13.5,
                    height: 1.68,
                  ),
                ),
              ),
            ),
            // ── 权力边界 ──────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (final caution in session.cautions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        '· $caution',
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 10.5,
                          height: 1.5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // ── 模式交互 ──────────────────────────────────
            _ParticipationBlock(
              session: session,
              controller: _inputController,
              stance: _stance,
              onStanceChanged: (SpeechStance s) => setState(() => _stance = s),
              busy: _busy,
              onSubmit: (String text) async {
                setState(() => _busy = true);
                if (session.mode == InteractionMode.commander) {
                  await council.issueDirective(session.id, text);
                } else if (session.mode == InteractionMode.speaker) {
                  await council.addUserSpeech(
                    session.id,
                    text,
                    stance: SpeechStance.summary,
                    asChair: true,
                  );
                } else {
                  await council.addUserSpeech(
                    session.id,
                    text,
                    stance: _stance,
                  );
                }
                if (!mounted) return;
                _inputController.clear();
                setState(() {
                  _busy = false;
                  _revealed = null;
                });
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('已写入会议记录并保存到本机')));
              },
            ),
            // ── 用户裁定 ──────────────────────────────────
            _JudgmentBlock(
              session: session,
              onJudge: (JudgmentType type, String note) async {
                await council.judgeSession(session.id, type, note);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('已保存裁定：${type.shortLabel}。可在「档案」查看')),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ChairSummaryBlock extends StatelessWidget {
  const _ChairSummaryBlock({
    required this.chairLabel,
    required this.content,
    required this.artId,
  });

  final String chairLabel;
  final String content;
  final String artId;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(
            color: AppColors.violet.withValues(alpha: 0.8),
            width: 3,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              MindlingAvatar(artId: artId, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      chairLabel,
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Text(
                      '议长 · 归纳',
                      style: TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const TinyTag('议长总结', color: AppColors.violet),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            content,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              height: 1.68,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ParticipationBlock extends StatelessWidget {
  const _ParticipationBlock({
    required this.session,
    required this.controller,
    required this.stance,
    required this.onStanceChanged,
    required this.onSubmit,
    required this.busy,
  });

  final CouncilSession session;
  final TextEditingController controller;
  final SpeechStance stance;
  final ValueChanged<SpeechStance> onStanceChanged;
  final Future<void> Function(String text) onSubmit;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final isCommander = session.mode == InteractionMode.commander;
    final isSpeaker = session.mode == InteractionMode.speaker;
    final title = isCommander
        ? '下达补充任务'
        : isSpeaker
        ? '以议长身份主持'
        : '以议员身份发言';
    final hint = isCommander
        ? '例如：请补充核查长期维护成本'
        : isSpeaker
        ? '例如：请监察议员先说明口径，再进入下一项议程'
        : '例如：我更看重便携性，请各位回应';
    final description = isCommander
        ? '你下达研究 / 调查任务，议会由委派议长组织一轮补充核查（本地模拟，不调用真实模型或外部数据）。'
        : isSpeaker
        ? '你确定议程与发言顺序；系统只提供纪要草稿，不替你主持，也不会默认你的观点正确。'
        : '你与 AI 议员平等讨论，可以表达倾向；AI 议员不会默认你的观点正确。';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SectionHeader(title, subtitle: description),
        if (!isCommander && !isSpeaker)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Wrap(
              spacing: 7,
              children:
                  <SpeechStance>[
                        SpeechStance.support,
                        SpeechStance.oppose,
                        SpeechStance.neutral,
                        SpeechStance.question,
                      ]
                      .map(
                        (SpeechStance s) => ChoiceChip(
                          label: Text(
                            s.label,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: stance == s,
                          selectedColor: AppColors.accentDim,
                          onSelected: (bool _) => onStanceChanged(s),
                        ),
                      )
                      .toList(),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: TextField(
            controller: controller,
            maxLines: 3,
            minLines: 2,
            style: const TextStyle(color: AppColors.text, fontSize: 13),
            decoration: InputDecoration(hintText: hint),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (BuildContext context, TextEditingValue value, _) =>
                OutlinedButton.icon(
                  onPressed: busy || value.text.trim().isEmpty
                      ? null
                      : () => onSubmit(value.text.trim()),
                  icon: const Icon(Icons.send_outlined, size: 16),
                  label: Text(isCommander ? '下达任务' : '写入会议记录'),
                ),
          ),
        ),
      ],
    );
  }
}

class _JudgmentBlock extends StatelessWidget {
  const _JudgmentBlock({required this.session, required this.onJudge});

  final CouncilSession session;
  final Future<void> Function(JudgmentType type, String note) onJudge;

  @override
  Widget build(BuildContext context) {
    final judged = session.status == SessionStatus.judged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SectionHeader('你的裁定', subtitle: '议会只有建议权；你可以随时修改裁定，决定永远可撤回'),
        if (judged && session.judgment != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      TinyTag(
                        session.judgment!.type.shortLabel,
                        color: session.judgment!.type == JudgmentType.adopt
                            ? AppColors.accent
                            : session.judgment!.type == JudgmentType.reject
                            ? AppColors.coral
                            : AppColors.amber,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatWhen(session.judgment!.decidedAt),
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  if (session.judgment!.note.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    Text(
                      session.judgment!.note,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                        height: 1.6,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    '裁定已写入档案。${AppConstants.acceptanceNotice}',
                    style: const TextStyle(
                      color: AppColors.textFaint,
                      fontSize: 10.5,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _JudgeButton(
                label: '采纳建议',
                icon: Icons.check_circle_outline,
                color: AppColors.accent,
                type: JudgmentType.adopt,
                onJudge: onJudge,
              ),
              _JudgeButton(
                label: '拒绝建议',
                icon: Icons.cancel_outlined,
                color: AppColors.coral,
                type: JudgmentType.reject,
                onJudge: onJudge,
              ),
              _JudgeButton(
                label: '暂缓处理',
                icon: Icons.pause_circle_outline,
                color: AppColors.amber,
                type: JudgmentType.defer,
                onJudge: onJudge,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _JudgeButton extends StatelessWidget {
  const _JudgeButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.type,
    required this.onJudge,
  });

  final String label;
  final IconData icon;
  final Color color;
  final JudgmentType type;
  final Future<void> Function(JudgmentType type, String note) onJudge;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () async {
      final note = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _JudgmentSheet(type: type, color: color),
      );
      if (note != null) await onJudge(type, note);
    },
    style: OutlinedButton.styleFrom(
      side: BorderSide(color: color.withValues(alpha: 0.6)),
      foregroundColor: color,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    ),
    icon: Icon(icon, size: 16),
    label: Text(label, style: const TextStyle(fontSize: 12.5)),
  );
}

class _JudgmentSheet extends StatefulWidget {
  const _JudgmentSheet({required this.type, required this.color});

  final JudgmentType type;
  final Color color;

  @override
  State<_JudgmentSheet> createState() => _JudgmentSheetState();
}

class _JudgmentSheetState extends State<_JudgmentSheet> {
  final TextEditingController _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.of(context).viewInsets.bottom + 24,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          widget.type.label,
          style: TextStyle(
            color: widget.color,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '写下你的理由（可选）。裁定只保存在本机，代表你对该建议的态度，不会触发任何现实操作。',
          style: TextStyle(
            color: AppColors.textMuted,
            fontSize: 12,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _note,
          maxLines: 3,
          minLines: 2,
          style: const TextStyle(color: AppColors.text, fontSize: 13),
          decoration: const InputDecoration(hintText: '例如：先补齐预算与候选清单，暂不执行'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_note.text.trim()),
          child: const Text('确认裁定并归档'),
        ),
      ],
    ),
  );
}

/// 真实 AI 会议的运行状态：阶段、模型用量、调度依据、失败恢复。
/// 议长报告未生成或议事失败时，明确标注「未完成」，绝不伪装成功。
class _RunStatusBlock extends StatelessWidget {
  const _RunStatusBlock({required this.session, required this.council});

  final CouncilSession session;
  final CouncilController council;

  @override
  Widget build(BuildContext context) {
    if (session.isSimulated) return const SizedBox.shrink();
    final active = session.runStatus.isActive;
    final failed =
        session.runStatus == SessionRunStatus.failed ||
        session.runStatus == SessionRunStatus.cancelled;
    final meta = session.aiMeta;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: failed
                ? AppColors.coral.withValues(alpha: 0.55)
                : AppColors.line,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  active ? Icons.graphic_eq_rounded : Icons.auto_awesome_outlined,
                  size: 16,
                  color: failed ? AppColors.coral : AppColors.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '议事阶段：${session.runStatus.label}',
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TinyTag(AppConstants.realAiShort, color: AppColors.accent),
              ],
            ),
            if (active)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (meta != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '模型：${meta.display} · 服务 ${meta.baseUrlHost} · '
                  '调用 ${meta.calls} 次 · 约 ${meta.tokens} Token',
                  style: const TextStyle(
                    color: AppColors.textFaint,
                    fontSize: 10.5,
                    height: 1.5,
                  ),
                ),
              ),
            if (session.planReasons.isNotEmpty)
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                // 状态块带底色，给 ListTile 独立的透明 Material 祖先。
                child: Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 6),
                    title: const Text(
                      '本次调度依据',
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                    ),
                    children: <Widget>[
                      for (final reason in session.planReasons)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Text(
                            '· $reason',
                            style: const TextStyle(
                              color: AppColors.textFaint,
                              fontSize: 11,
                              height: 1.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (failed && session.failureNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: InfoBanner(session.failureNote!, color: AppColors.coral),
              ),
            if (failed)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => council.retrySession(session.id),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('重新议事'),
                ),
              ),
            if (active)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => council.cancelRun(),
                  icon: const Icon(Icons.close, size: 16),
                  label: const Text('取消本次议事'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 结构化议长报告：共识 / 分歧 / 风险 / 证据缺口 / 方案 / 可信程度分开展示。
class _ChairReportBlock extends StatelessWidget {
  const _ChairReportBlock({required this.report});

  final ChairReport report;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      SectionHeader('结构化议长报告', subtitle: report.sourceNote),
      _ReportLines('议题概述', <String>[report.overview]),
      // v0.2.1：议长依据的是结构化 vote 字段，不是从发言摘要推断的立场。
      if (report.voteReferences.isNotEmpty)
        _ReportLines(
          '议长依据的正式表决结果',
          report.voteReferences.map((VoteReference v) => v.line).toList(),
          color: AppColors.accent,
        )
      else
        _ReportLines(
          '议长依据的正式表决结果',
          const <String>[
            '（旧式报告没有结构化表决字段；立场来自发言文本推断，未做任何改写）',
          ],
          color: AppColors.textFaint,
        ),
      _ReportLines(
        '各议员核心观点',
        report.coreViews
            .map((ChairView v) => '${v.member}：${v.view}')
            .toList(),
      ),
      _ReportLines('主要争议', report.disputes, color: AppColors.amber),
      _ReportLines('已形成的共识', report.consensus, color: AppColors.accent),
      _ReportLines('未解决的分歧', report.unresolved, color: AppColors.coral),
      _ReportLines('关键风险', report.risks, color: AppColors.coral),
      _ReportLines('证据与信息缺口（待验证）', report.evidenceGaps),
      _ReportLines(
        '可选方案及优缺点',
        report.options
            .map(
              (ChairOption o) =>
                  '${o.title}｜优点：${o.pros.join('；')}｜缺点：${o.cons.join('；')}',
            )
            .toList(),
      ),
      _ReportLines(
        '建议可信程度及依据',
        <String>['${report.confidence} · ${report.confidenceBasis}'],
      ),
      if (report.speculations.isNotEmpty)
        _ReportLines(
          '推测 / 待验证判断',
          report.speculations,
          color: AppColors.amber,
        ),
      const SizedBox(height: 8),
    ],
  );
}

class _ReportLines extends StatelessWidget {
  const _ReportLines(this.title, this.lines, {this.color});

  final String title;
  final List<String> lines;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final tone = color ?? AppColors.textMuted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              color: tone,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '· $line',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.55,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
