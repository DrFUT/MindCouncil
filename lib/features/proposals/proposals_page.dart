import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/app/navigation.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

Color proposalColor(ProposalStatus status) => switch (status) {
  ProposalStatus.pending => AppColors.amber,
  ProposalStatus.discussing => AppColors.blue,
  ProposalStatus.adopted => AppColors.accent,
  ProposalStatus.rejected => AppColors.coral,
  ProposalStatus.deferred => AppColors.graphite,
};

/// 议会主动提案（本原型为模拟数据，未连接外部服务）。
class ProposalsPage extends StatefulWidget {
  const ProposalsPage({super.key});

  @override
  State<ProposalsPage> createState() => _ProposalsPageState();
}

class _ProposalsPageState extends State<ProposalsPage> {
  ProposalStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final proposals =
        council.state.proposals
            .where((Proposal p) => _filter == null || p.status == _filter)
            .toList()
          ..sort(
            (Proposal a, Proposal b) => b.createdAt.compareTo(a.createdAt),
          );

    return Scaffold(
      appBar: AppBar(title: const Text('提案')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: InfoBanner(
                '议会主动提出的建议。${AppConstants.simulationLabel}；未连接天气、日历、账单或票务等外部服务。',
                color: AppColors.accent,
              ),
            ),
            const SectionHeader('按状态筛选'),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: <Widget>[
                  _FilterChip(
                    label: '全部',
                    selected: _filter == null,
                    onTap: () => setState(() => _filter = null),
                  ),
                  for (final status in ProposalStatus.values)
                    _FilterChip(
                      label: status.label,
                      selected: _filter == status,
                      onTap: () => setState(() => _filter = status),
                    ),
                ],
              ),
            ),
            if (proposals.isEmpty)
              const EmptyView(
                icon: Icons.lightbulb_outline,
                title: '这个状态下没有提案',
                subtitle: '切换筛选条件，或到「档案」查看已处理的提案记录。',
              )
            else
              for (final proposal in proposals) ...<Widget>[
                _ProposalTile(proposal: proposal, council: council),
                const Hairline(),
              ],
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.14)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.6)
                : AppColors.line,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.accent : AppColors.textMuted,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    ),
  );
}

class _ProposalTile extends StatelessWidget {
  const _ProposalTile({required this.proposal, required this.council});

  final Proposal proposal;
  final CouncilController council;

  @override
  Widget build(BuildContext context) {
    final members = proposal.memberIds
        .map((String id) => council.memberById(id))
        .whereType<CouncilMember>()
        .toList();
    return ListTile(
      onTap: () => openProposal(context, proposal.id),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      title: Text(
        proposal.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.text,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                TinyTag(
                  proposal.status.label,
                  color: proposalColor(proposal.status),
                ),
                Text(
                  '可信程度 ${proposal.confidenceLabel}',
                  style: const TextStyle(
                    color: AppColors.textFaint,
                    fontSize: 11,
                  ),
                ),
                Text(
                  relativeWhen(proposal.createdAt, DateTime.now()),
                  style: const TextStyle(
                    color: AppColors.textFaint,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              proposal.source,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: <Widget>[
                for (final member in members.take(4))
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: MindlingAvatar(artId: member.artId, size: 24),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    members.isEmpty
                        ? '未指定议员'
                        : members.map((CouncilMember m) => m.name).join('、'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textFaint,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right,
        color: AppColors.textFaint,
        size: 18,
      ),
    );
  }
}
