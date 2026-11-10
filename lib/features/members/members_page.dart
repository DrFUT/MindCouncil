import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/features/members/add_member_page.dart';
import 'package:mind_council/features/members/experts_committees_page.dart';
import 'package:mind_council/features/members/member_detail_page.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

/// 议员名册：常设议员 + 主脑核心 + 自定义入口。
class MembersPage extends StatelessWidget {
  const MembersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final all = council.state.members;
    final cores = all.where((CouncilMember m) => m.isCore).toList();
    final standing = all.where((CouncilMember m) => !m.isCore).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('议员'),
        actions: <Widget>[
          IconButton(
            tooltip: '临时专家与专项委员会',
            icon: const Icon(Icons.groups_outlined),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => const ExpertsCommitteesPage(),
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 34),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: InfoBanner(
                '议员名单不是写死的系统结构：可以改名、调整人格与领域、暂停、恢复，也可以新增自定义议员。',
                color: AppColors.accent,
              ),
            ),
            const SectionHeader('主脑核心', subtitle: '编排议程、归纳分歧，也可受委派主持会议'),
            for (final member in cores) _MemberTile(member: member),
            SectionHeader(
              '常设议员 · ${standing.length} 席',
              subtitle: '被暂停的议员不会被自动匹配，也不会在会议中发言',
            ),
            for (final member in standing) ...<Widget>[
              _MemberTile(member: member),
              const Hairline(),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const AddMemberPage(),
                  ),
                ),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('新增自定义议员'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => const ExpertsCommitteesPage(),
                  ),
                ),
                icon: const Icon(Icons.groups_outlined, size: 18),
                label: const Text('临时专家与专项委员会'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({required this.member});

  final CouncilMember member;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: () => Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MemberDetailPage(memberId: member.id),
      ),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    leading: MindlingAvatar(
      artId: member.artId,
      state: member.active ? member.visualState : MemberVisualState.sleeping,
      size: 50,
    ),
    title: Row(
      children: <Widget>[
        Text(
          member.name,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          member.role,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        if (!member.active) ...<Widget>[
          const SizedBox(width: 7),
          const TinyTag('已暂停', color: AppColors.graphite),
        ],
      ],
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            member.domains.isEmpty ? '未设定领域' : member.domains.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textFaint, fontSize: 11.5),
          ),
          const SizedBox(height: 4),
          Text(
            member.currentStatus,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: member.active
                  ? AppColors.accent.withValues(alpha: 0.8)
                  : AppColors.textFaint,
              fontSize: 11,
            ),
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
