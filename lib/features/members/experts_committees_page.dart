import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

/// 临时专家与专项委员会：独立入口 + 模拟数据。
class ExpertsCommitteesPage extends StatelessWidget {
  const ExpertsCommitteesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final state = council.state;
    return Scaffold(
      appBar: AppBar(title: const Text('临时专家与委员会')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 34),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: InfoBanner(
                '议会根据议题邀请临时专家；复杂议题由专项委员会承办。本页为模拟数据，未连接任何外部服务。',
                color: AppColors.accent,
              ),
            ),
            SectionHeader(
              '临时专家 · ${state.experts.length} 位',
              subtitle: '不占常设席位，按议题加入',
            ),
            for (final expert in state.experts) _ExpertTile(expert: expert),
            SectionHeader(
              '专项委员会 · ${state.committees.length} 个',
              subtitle: '由常设议员与临时专家组成',
            ),
            for (final committee in state.committees)
              _CommitteeTile(committee: committee, council: council),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _ExpertTile extends StatelessWidget {
  const _ExpertTile({required this.expert});

  final Expert expert;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const MindlingAvatar(artId: 'expert', size: 46),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                expert.name,
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                expert.field,
                style: const TextStyle(color: AppColors.accent, fontSize: 11.5),
              ),
              const SizedBox(height: 6),
              Text(
                expert.reason,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 5,
                children: expert.relatedTopics
                    .map((String t) => TinyTag(t, color: AppColors.graphite))
                    .toList(),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CommitteeTile extends StatelessWidget {
  const _CommitteeTile({required this.committee, required this.council});

  final Committee committee;
  final CouncilController council;

  @override
  Widget build(BuildContext context) {
    final members = committee.memberIds
        .map(council.memberById)
        .whereType<CouncilMember>()
        .toList();
    final experts = council.state.experts
        .where((Expert e) => committee.expertIds.contains(e.id))
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.groups_outlined,
                color: AppColors.violet,
                size: 17,
              ),
              const SizedBox(width: 8),
              Text(
                committee.name,
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            committee.purpose,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              for (final member in members)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: MindlingAvatar(artId: member.artId, size: 26),
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${members.map((CouncilMember m) => m.name).join('、')}'
                  '${experts.isEmpty ? '' : ' ＋ ${experts.map((Expert e) => e.name).join('、')}'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textFaint,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Hairline(indent: 0),
        ],
      ),
    );
  }
}
