import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/council/session_detail_page.dart';
import 'package:mind_council/features/proposals/proposals_page.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

/// 提案详情：查看、发起讨论、接受 / 拒绝 / 暂缓。
/// 接受建议只代表用户认可，不代表系统执行任何现实操作。
class ProposalDetailPage extends StatelessWidget {
  const ProposalDetailPage({super.key, required this.proposalId});

  final String proposalId;

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    Proposal? proposal;
    for (final p in council.state.proposals) {
      if (p.id == proposalId) {
        proposal = p;
        break;
      }
    }
    if (proposal == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('提案详情')),
        body: const Center(
          child: Text('提案不存在', style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }
    final item = proposal;
    final members = item.memberIds
        .map(council.memberById)
        .whereType<CouncilMember>()
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('提案详情')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SimulationBadge(full: true),
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      TinyTag(
                        item.status.label,
                        color: proposalColor(item.status),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatWhen(item.createdAt),
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    item.title,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '提案来源：${item.source}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader('可信程度', subtitle: '模拟数据中的置信标注，不代表客观概率'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: item.confidence,
                        minHeight: 6,
                        backgroundColor: AppColors.line,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          proposalColor(item.status),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${item.confidenceLabel} · ${(item.confidence * 100).toInt()}%',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader('相关议员'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: <Widget>[
                  for (final member in members)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        MindlingAvatar(artId: member.artId, size: 32),
                        const SizedBox(width: 6),
                        Text(
                          '${member.name} · ${member.role}',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  if (members.isEmpty)
                    const Text(
                      '未指定议员',
                      style: TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            const SectionHeader('提案理由'),
            _TextBlock(item.reason),
            const SectionHeader('建议采取的行动'),
            _TextBlock(item.suggestedAction),
            if (item.note.isNotEmpty) ...<Widget>[
              const SectionHeader('处理备注'),
              _TextBlock(item.note),
            ],
            const SectionHeader('当前状态'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: InfoBanner(
                council.statusExplanation(item.status),
                color: proposalColor(item.status),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: InfoBanner(
                '${AppConstants.acceptanceNotice} 本原型不会自动付款、发送消息、创建提醒或访问其它 App 的私人数据。',
                color: AppColors.amber,
              ),
            ),
            if (item.sessionId != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          SessionDetailPage(sessionId: item.sessionId!),
                    ),
                  ),
                  icon: const Icon(Icons.forum_outlined, size: 17),
                  label: const Text('查看关联会议'),
                ),
              ),
            const SectionHeader('你可以'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  FilledButton.icon(
                    onPressed: () async {
                      final session = await council.discussProposal(item.id);
                      if (!context.mounted) return;
                      await Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              SessionDetailPage(sessionId: session.id),
                        ),
                      );
                    },
                    icon: const Icon(Icons.forum_outlined, size: 18),
                    label: const Text('发起讨论（创建模拟会议）'),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      _ActionButton(
                        label: '接受建议',
                        color: AppColors.accent,
                        status: ProposalStatus.adopted,
                        proposalId: item.id,
                      ),
                      _ActionButton(
                        label: '拒绝建议',
                        color: AppColors.coral,
                        status: ProposalStatus.rejected,
                        proposalId: item.id,
                      ),
                      _ActionButton(
                        label: '暂缓处理',
                        color: AppColors.amber,
                        status: ProposalStatus.deferred,
                        proposalId: item.id,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextBlock extends StatelessWidget {
  const _TextBlock(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.textMuted,
        fontSize: 13,
        height: 1.7,
      ),
    ),
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.color,
    required this.status,
    required this.proposalId,
  });

  final String label;
  final Color color;
  final ProposalStatus status;
  final String proposalId;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(
            label,
            style: const TextStyle(color: AppColors.text, fontSize: 16),
          ),
          content: const Text(
            '这只是记录你对建议的态度，不会触发任何现实操作，之后也可以修改。',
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
              child: const Text('确认'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      final council = CouncilScope.of(context);
      await council.setProposalStatus(
        proposalId,
        status,
        note: status == ProposalStatus.adopted
            ? AppConstants.acceptanceNotice
            : '用户在原型中将该提案标记为「${status.label}」。',
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('提案已更新为「${status.label}」')));
    },
    style: OutlinedButton.styleFrom(
      foregroundColor: color,
      side: BorderSide(color: color.withValues(alpha: 0.55)),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    ),
    child: Text(label, style: const TextStyle(fontSize: 12.5)),
  );
}
