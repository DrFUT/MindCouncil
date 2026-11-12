import 'package:flutter/material.dart';

import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/speech_card.dart';
import 'package:mind_council/widgets/vote_card.dart';

/// 会议结束后的两层内容：① 决议报告（摘要）② 完整会议档案（原文）。
///
/// 两层都直接读取既有的 `CouncilSession` 持久化结构，不建立第二套数据源；
/// 旧会议没有 `chairReport` / `votes` 时走兼容展示，绝不补造内容。
/// 「决议」在这里只是 AI 议长的建议汇总，**不等于执行**，也不替用户裁定。
class RoundtableDecisionSheet extends StatelessWidget {
  const RoundtableDecisionSheet({
    super.key,
    required this.session,
    required this.onOpenDetail,
  });

  final CouncilSession session;
  final VoidCallback onOpenDetail;

  static const String decisionBoundary =
      '本页只是议会生成的建议与记录，不等于执行；系统不会自动付款、发送消息或改动任何现实数据。'
      '最终决定与裁定权始终属于你。';

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.86;
    return DefaultTabController(
      length: 2,
      child: SizedBox(
        height: height,
        child: Column(
          children: <Widget>[
            const SizedBox(height: 8),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                '会议结束 · 决议报告与完整档案',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: InfoBanner(decisionBoundary, color: AppColors.amber),
            ),
            const TabBar(
              labelColor: AppColors.accent,
              unselectedLabelColor: AppColors.textMuted,
              indicatorColor: AppColors.accent,
              tabs: <Widget>[
                Tab(text: '决议报告'),
                Tab(text: '完整会议档案'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: <Widget>[
                  _ReportTab(session: session),
                  _ArchiveTab(session: session, onOpenDetail: onOpenDetail),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportTab extends StatelessWidget {
  const _ReportTab({required this.session});

  final CouncilSession session;

  @override
  Widget build(BuildContext context) {
    final report = session.chairReport;
    if (report == null) {
      return ListView(
        padding: const EdgeInsets.all(18),
        children: <Widget>[
          const Text(
            '本场没有生成议长报告',
            style: TextStyle(color: AppColors.coral, fontSize: 14),
          ),
          const SizedBox(height: 8),
          Text(
            session.failureNote ??
                '议事未完成或被提前结束；已产生的发言与表决仍完整保留在会议档案里。',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Text(
            '已保留 ${session.speeches.length} 条发言 / ${session.votes.length} 条结构化表决。',
            style: const TextStyle(color: AppColors.textFaint, fontSize: 11.5),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        _Block('概述', <String>[report.overview]),
        _Block('建议（条件式，不替你决定）', <String>[report.recommendation]),
        _Block('已形成的共识', report.consensus),
        _Block('主要争议', report.disputes),
        _Block('未解决的分歧', report.unresolved),
        _Block('关键风险', report.risks),
        _Block('证据与信息缺口', report.evidenceGaps),
        for (final option in report.options)
          _Block(
            '方案：${option.title}',
            <String>[
              ...option.pros.map((String e) => '优点：$e'),
              ...option.cons.map((String e) => '缺点：$e'),
            ],
          ),
        _Block(
          '可信程度',
          <String>['${report.confidence} · ${report.confidenceBasis}'],
        ),
        if (report.voteReferences.isNotEmpty)
          _Block(
            '议长引用的正式表决',
            report.voteReferences.map((e) => e.line).toList(),
          ),
        if (report.speculations.isNotEmpty)
          _Block('待验证 / 推测', report.speculations, color: AppColors.violet),
        _Block(
          '核心观点',
          report.coreViews.map((e) => '${e.member}：${e.view}').toList(),
        ),
        const SizedBox(height: 6),
        Text(
          report.sourceNote,
          style: const TextStyle(
            color: AppColors.textFaint,
            fontSize: 11,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          '决议 ≠ 执行：以上均为模型生成的建议，最终裁定仍由你在会议详情中完成。',
          style: TextStyle(color: AppColors.amber, fontSize: 11.5, height: 1.5),
        ),
      ],
    );
  }
}

class _ArchiveTab extends StatelessWidget {
  const _ArchiveTab({required this.session, required this.onOpenDetail});

  final CouncilSession session;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 28),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '${session.title}\n'
            '${session.speeches.length} 条发言 · ${session.votes.length} 条结构化表决 · '
            '${session.chairLabel}',
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              height: 1.6,
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (session.votes.isNotEmpty) ...<Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Text(
              '结构化表决（可展开完整论证）',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final v in session.votes) VoteCard(record: v),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
          child: Text(
            '完整议事记录（原始发言，不做删减）',
            style: TextStyle(
              color: AppColors.accent,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final s in session.speeches) SpeechCard(speech: s),
        if (session.judgment != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: InfoBanner(
              '你的裁定：${session.judgment!.type.label} · ${session.judgment!.note}',
              color: AppColors.accent,
            ),
          ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: OutlinedButton.icon(
            onPressed: onOpenDetail,
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('在会议详情中查看 / 裁定'),
          ),
        ),
      ],
    );
  }
}

class _Block extends StatelessWidget {
  const _Block(this.title, this.lines, {this.color = AppColors.textMuted});

  final String title;
  final List<String> lines;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '· $line',
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 12.5,
                  height: 1.55,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
