import 'package:flutter/material.dart';

import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

/// All 表决画面。
///
/// 六位议员**同时**保持固定席位可见（圆桌场景不切页、不换成列表），
/// 这里只把每席的表决灯按 `vote` 字段依次点亮，最后给出全体结果。
/// 结构化表决信息全部来自 `VoteRecord`，不重新推断、不改写、不伪造。
///
/// 硬规则：AI 议员的多数立场只是模型生成的观点，**不是用户的最终决定**。
class RoundtableVoteBoard extends StatelessWidget {
  const RoundtableVoteBoard({super.key, required this.scene});

  final RoundtableSceneState scene;

  static const String disclaimer =
      '以上为 AI 议员的模型生成立场与结构化表决，不是统计投票，更不是你的最终决定；'
      '最终裁定权始终属于你，系统不会据此执行任何现实操作。';

  @override
  Widget build(BuildContext context) {
    final revealed = <String>{
      for (final v in scene.votes.take(scene.revealedVotes)) v.memberId,
    };
    final byMember = <String, VoteRecord>{
      for (final v in scene.votes) v.memberId: v,
    };
    final complete = scene.votes.isNotEmpty &&
        scene.revealedVotes >= scene.votes.length;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: complete ? AppColors.accentDim : AppColors.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.how_to_vote_outlined, size: 15, color: AppColors.accent),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '全体表决 · 六席固定席位',
                  style: TextStyle(
                    color: AppColors.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TinyTag(
                complete
                    ? '已全部亮起 ${scene.votes.length}/${scene.votes.length}'
                    : '依次亮起 ${scene.revealedVotes}/${scene.votes.length}',
                color: complete ? AppColors.accent : AppColors.amber,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final seat in scene.seats)
                _SeatVoteChip(
                  name: seat.name,
                  present: seat.present,
                  lit: revealed.contains(seat.memberId),
                  stance: byMember[seat.memberId]?.vote,
                  hasRecord: byMember.containsKey(seat.memberId),
                ),
            ],
          ),
          if (complete) ...<Widget>[
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: <Widget>[
                _Tally('支持', _count(VoteBucket.support), AppColors.green),
                _Tally('反对', _count(VoteBucket.oppose), AppColors.coral),
                _Tally('弃权', _count(VoteBucket.abstain), AppColors.textMuted),
                _Tally('保留意见', _count(VoteBucket.reserved), AppColors.violet),
              ],
            ),
          ],
          const SizedBox(height: 8),
          const Text(
            disclaimer,
            style: TextStyle(
              color: AppColors.textFaint,
              fontSize: 10.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  int _count(VoteBucket bucket) => scene.votes
      .where((VoteRecord v) => bucketOf(v.vote) == bucket)
      .length;
}

enum VoteBucket { support, oppose, abstain, reserved }

/// 六立场归并为任务书要求的四类显示，但显示归并**不改写**原始 `vote` 字段。
VoteBucket bucketOf(VoteStance? stance) => switch (stance) {
  VoteStance.support || VoteStance.conditionalSupport => VoteBucket.support,
  VoteStance.oppose || VoteStance.conditionalOpposition => VoteBucket.oppose,
  VoteStance.abstain => VoteBucket.abstain,
  VoteStance.uncertain || null => VoteBucket.reserved,
};

class _SeatVoteChip extends StatelessWidget {
  const _SeatVoteChip({
    required this.name,
    required this.present,
    required this.lit,
    required this.stance,
    required this.hasRecord,
  });

  final String name;
  final bool present;
  final bool lit;
  final VoteStance? stance;
  final bool hasRecord;

  @override
  Widget build(BuildContext context) {
    final label = !hasRecord
        ? '无表决记录'
        : !lit
            ? '待亮起'
            : stance?.label ?? '未形成结构化表决';
    final color = !lit || stance == null
        ? AppColors.line
        : bucketColor(bucketOf(stance));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: lit ? color.withValues(alpha: 0.16) : AppColors.bgDeep,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: lit ? color : AppColors.lineSoft),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            lit ? Icons.brightness_1 : Icons.brightness_1_outlined,
            size: 8,
            color: lit ? color : AppColors.textFaint,
          ),
          const SizedBox(width: 5),
          Text(
            present ? name : '$name · 缺席',
            style: TextStyle(
              color: present ? AppColors.text : AppColors.textFaint,
              fontSize: 11,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: lit ? color : AppColors.textFaint,
              fontSize: 10.5,
              fontWeight: lit ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

Color bucketColor(VoteBucket bucket) => switch (bucket) {
  VoteBucket.support => AppColors.green,
  VoteBucket.oppose => AppColors.coral,
  VoteBucket.abstain => AppColors.textMuted,
  VoteBucket.reserved => AppColors.violet,
};

class _Tally extends StatelessWidget {
  const _Tally(this.label, this.count, this.color);

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: color.withValues(alpha: 0.55)),
    ),
    child: Text(
      '$label $count',
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}
