import 'package:mind_council/models/interaction_mode.dart';
import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/app/navigation.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/archive/decision_detail_page.dart';
import 'package:mind_council/features/council/session_detail_page.dart';
import 'package:mind_council/features/proposals/proposals_page.dart';
import 'package:mind_council/features/settings/backup_page.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

enum _ArchiveTab { decisions, sessions, proposals }

/// 档案：历史会议、决议、用户裁定与已处理提案，均可查看详情。
class ArchivePage extends StatefulWidget {
  const ArchivePage({super.key});

  @override
  State<ArchivePage> createState() => _ArchivePageState();
}

class _ArchivePageState extends State<ArchivePage> {
  _ArchiveTab _tab = _ArchiveTab.decisions;

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final state = council.state;
    return Scaffold(
      appBar: AppBar(title: const Text('档案')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: InfoBanner(
                '所有会议、议题、决议与用户裁定只保存在本机。关闭或重启 App 后仍可查看，本版本不上传云端。',
                color: AppColors.accent,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: Row(
                children: <Widget>[
                  _Tab(
                    label: '决议',
                    selected: _tab == _ArchiveTab.decisions,
                    onTap: () => setState(() => _tab = _ArchiveTab.decisions),
                  ),
                  const SizedBox(width: 8),
                  _Tab(
                    label: '会议',
                    selected: _tab == _ArchiveTab.sessions,
                    onTap: () => setState(() => _tab = _ArchiveTab.sessions),
                  ),
                  const SizedBox(width: 8),
                  _Tab(
                    label: '提案',
                    selected: _tab == _ArchiveTab.proposals,
                    onTap: () => setState(() => _tab = _ArchiveTab.proposals),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_tab == _ArchiveTab.decisions) ...<Widget>[
              SectionHeader(
                '决议 · ${state.decisions.length}',
                subtitle: '会议结论 + 用户裁定的完整快照',
              ),
              if (state.decisions.isEmpty)
                const EmptyView(
                  icon: Icons.gavel_outlined,
                  title: '暂无决议',
                  subtitle: '在会议详情中作出裁定后，决议会自动写入档案。',
                )
              else
                for (final decision in state.decisions) ...<Widget>[
                  _DecisionTile(decision: decision),
                  const Hairline(),
                ],
            ],
            if (_tab == _ArchiveTab.sessions) ...<Widget>[
              SectionHeader(
                '历史会议 · ${state.sessions.length}',
                subtitle: '包含待裁定与已裁定的全部会议',
              ),
              if (state.sessions.isEmpty)
                const EmptyView(title: '暂无会议', subtitle: '发起议题后会自动归档。')
              else
                for (final session in state.sessions) ...<Widget>[
                  _SessionArchiveTile(session: session),
                  const Hairline(),
                ],
            ],
            if (_tab == _ArchiveTab.proposals) ...<Widget>[
              const SectionHeader('提案处理记录', subtitle: '已采纳、已拒绝与暂缓处理的提案'),
              ..._proposalRecords(state.proposals),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
              child: Text(
                '共 ${state.sessions.length} 场会议 · ${state.decisions.length} 项决议 · ${state.proposals.length} 项提案',
                style: const TextStyle(
                  color: AppColors.textFaint,
                  fontSize: 11,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () => _confirmReset(context),
                icon: const Icon(Icons.restart_alt, size: 17),
                label: const Text('重置为示例数据'),
              ),
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              '数据',
              subtitle: '加密备份、恢复与签名迁移前的准备',
            ),
            ListTile(
              key: const Key('archive_backup_entry'),
              onTap: () => openBackup(context),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 6,
              ),
              leading: const Icon(
                Icons.lock_outline,
                size: 19,
                color: AppColors.textMuted,
              ),
              title: const Text(
                '数据备份',
                style: TextStyle(color: AppColors.text, fontSize: 13.5),
              ),
              subtitle: const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Text(
                  '导出加密备份 · 从备份恢复 · 换签名版本前必读',
                  style: TextStyle(color: AppColors.textFaint, fontSize: 11),
                ),
              ),
              trailing: const Icon(
                Icons.chevron_right,
                color: AppColors.textFaint,
                size: 18,
              ),
            ),
            const Hairline(),
            const SizedBox(height: 18),
            const SectionHeader(
              '关于',
              subtitle: '版本信息、软件更新与数据边界',
            ),
            ListTile(
              key: const Key('archive_about_entry'),
              onTap: () => openAbout(context),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 6,
              ),
              leading: const Icon(
                Icons.info_outline,
                size: 19,
                color: AppColors.textMuted,
              ),
              title: const Text(
                '关于主脑议会',
                style: TextStyle(color: AppColors.text, fontSize: 13.5),
              ),
              subtitle: const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Text(
                  'v${AppConstants.version} · 软件更新 · 隐私说明',
                  style: TextStyle(color: AppColors.textFaint, fontSize: 11),
                ),
              ),
              trailing: const Icon(
                Icons.chevron_right,
                color: AppColors.textFaint,
                size: 18,
              ),
            ),
            const Hairline(),
          ],
        ),
      ),
    );
  }

  List<Widget> _proposalRecords(List<Proposal> proposals) {
    final records = proposals
        .where(
          (Proposal p) =>
              p.status == ProposalStatus.adopted ||
              p.status == ProposalStatus.rejected ||
              p.status == ProposalStatus.deferred,
        )
        .toList();
    if (records.isEmpty) {
      return <Widget>[
        const EmptyView(title: '暂无已处理提案', subtitle: '在「提案」中接受、拒绝或暂缓后会出现在这里。'),
      ];
    }
    return <Widget>[
      for (final proposal in records) ...<Widget>[
        ListTile(
          onTap: () => openProposal(context, proposal.id),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 6,
          ),
          leading: Icon(
            proposal.status == ProposalStatus.adopted
                ? Icons.check_circle_outline
                : proposal.status == ProposalStatus.rejected
                ? Icons.cancel_outlined
                : Icons.pause_circle_outline,
            color: proposalColor(proposal.status),
            size: 20,
          ),
          title: Text(
            proposal.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.text, fontSize: 13.5),
          ),
          subtitle: Text(
            '${proposal.status.label} · ${proposal.source} · ${formatDay(proposal.createdAt)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
          ),
          trailing: const Icon(
            Icons.chevron_right,
            color: AppColors.textFaint,
            size: 18,
          ),
        ),
        const Hairline(),
      ],
    ];
  }

  Future<void> _confirmReset(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text(
          '重置为示例数据',
          style: TextStyle(color: AppColors.text, fontSize: 16),
        ),
        content: const Text(
          '这会清除本机保存的会议、裁定、议员修改与提案状态，并恢复初始示例数据。此操作不可撤销。',
          style: TextStyle(
            color: AppColors.textMuted,
            fontSize: 12.5,
            height: 1.6,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认重置', style: TextStyle(color: AppColors.coral)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final council = CouncilScope.of(context);
    await council.resetAll();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已恢复初始示例数据')));
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.12)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.55)
                : AppColors.line,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.accent : AppColors.textMuted,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    ),
  );
}

class _DecisionTile extends StatelessWidget {
  const _DecisionTile({required this.decision});

  final Decision decision;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: () => Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DecisionDetailPage(decisionId: decision.id),
      ),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    leading: Icon(
      decision.judgment.type == JudgmentType.adopt
          ? Icons.check_circle_outline
          : decision.judgment.type == JudgmentType.reject
          ? Icons.cancel_outlined
          : Icons.pause_circle_outline,
      color: decision.judgment.type == JudgmentType.adopt
          ? AppColors.accent
          : decision.judgment.type == JudgmentType.reject
          ? AppColors.coral
          : AppColors.amber,
      size: 21,
    ),
    title: Text(
      decision.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: AppColors.text,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Text(
        '${decision.judgment.type.shortLabel} · ${decision.mode.label} · ${formatWhen(decision.decidedAt)} · ${decision.dissent.length} 条保留意见',
        style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
      ),
    ),
    trailing: const Icon(
      Icons.chevron_right,
      color: AppColors.textFaint,
      size: 18,
    ),
  );
}

class _SessionArchiveTile extends StatelessWidget {
  const _SessionArchiveTile({required this.session});

  final CouncilSession session;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: () => Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SessionDetailPage(sessionId: session.id),
      ),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    title: Text(
      session.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: AppColors.text, fontSize: 13.5),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Text(
        '${session.mode.label} · ${session.complexity.shortLabel} · ${session.status.label} · ${formatWhen(session.createdAt)}',
        style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
      ),
    ),
    trailing: const Icon(
      Icons.chevron_right,
      color: AppColors.textFaint,
      size: 18,
    ),
  );
}
