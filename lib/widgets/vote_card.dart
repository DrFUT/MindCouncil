import 'package:flutter/material.dart';

import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';
import 'package:mind_council/widgets/speech_card.dart';

/// 表决立场对应的语义色与角色状态（沿用主脑议会既有视觉语言）。
Color voteColor(VoteStance? stance) => switch (stance) {
  VoteStance.support => AppColors.green,
  VoteStance.conditionalSupport => AppColors.accent,
  VoteStance.abstain => AppColors.textMuted,
  VoteStance.conditionalOpposition => AppColors.amber,
  VoteStance.oppose => AppColors.coral,
  VoteStance.uncertain => AppColors.violet,
  null => AppColors.textMuted,
};

MemberVisualState voteVisual(VoteStance? stance) => switch (stance) {
  VoteStance.support => MemberVisualState.agreeing,
  VoteStance.conditionalSupport => MemberVisualState.speaking,
  VoteStance.abstain => MemberVisualState.idle,
  VoteStance.conditionalOpposition => MemberVisualState.warning,
  VoteStance.oppose => MemberVisualState.disagreeing,
  VoteStance.uncertain => MemberVisualState.thinking,
  null => MemberVisualState.idle,
};

/// v0.2.1 结构化表决卡。
///
/// 默认只显示头像 / 姓名 / 专业、表决立场、一句话核心理由、可选保留意见与
/// 信心程度；完整论证默认折叠，用户主动点击才展开。所有卡的字段位置一致，
/// 便于纵向比较，不会变成 600 字的大型卡片。
class VoteCard extends StatefulWidget {
  const VoteCard({super.key, required this.record});

  final VoteRecord record;

  @override
  State<VoteCard> createState() => _VoteCardState();

  /// 供测试与布局约束复用的按钮文案。
  static const String expandLabel = '展开完整论证';
  static const String collapseLabel = '收起完整论证';
}

class _VoteCardState extends State<VoteCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final color = voteColor(record.vote);
    final label = record.vote?.label ?? '未形成结构化表决';

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        decoration: BoxDecoration(
          color: AppColors.surface.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: AppColors.lineSoft),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // ── 第一行：头像 / 姓名 / 专业 / 立场 ─────────────────
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                MindlingAvatar(
                  artId: record.artId,
                  state: voteVisual(record.vote),
                  size: 38,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        record.memberName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        record.domainLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TinyTag(label, color: color),
              ],
            ),
            const SizedBox(height: 9),
            // ── 第二行：简短立场说明 + 信心程度 ──────────────────
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(
                    record.displayPosition.isEmpty
                        ? '（未填写立场说明）'
                        : record.displayPosition,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (record.hasConfidence) ...<Widget>[
                  const SizedBox(width: 8),
                  TinyTag('信心 · ${record.confidence}', color: AppColors.blue),
                ],
              ],
            ),
            const SizedBox(height: 6),
            // ── 第三行：一句话核心理由（超长兜底，不删风险信息） ──
            Text(
              record.displayReason.isEmpty ? '（未填写核心理由）' : record.displayReason,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 12.8,
                height: 1.55,
              ),
            ),
            if (record.isReasonTruncated)
              const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Text(
                  '理由较长，展开可查看完整内容与风险信息',
                  style: TextStyle(color: AppColors.textFaint, fontSize: 10.5),
                ),
              ),
            if (record.hasReservation)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Icon(
                      Icons.error_outline,
                      size: 13,
                      color: AppColors.amber,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '保留：${record.reservation}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.amber,
                          fontSize: 11.2,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (record.vote == VoteStance.uncertain &&
                record.missingInfo.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '仍缺：${record.missingInfo}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.violet,
                    fontSize: 11.2,
                  ),
                ),
              ),
            // ── 折叠：完整论证 / 完整理由 / 原始响应 ──────────────
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('vote_expand_toggle'),
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                ),
                label: Text(
                  _expanded ? VoteCard.collapseLabel : VoteCard.expandLabel,
                  style: const TextStyle(fontSize: 11.5),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textMuted,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
            if (_expanded)
              _DetailedBlock(record: record),
          ],
        ),
      ),
    );
  }
}

class _DetailedBlock extends StatelessWidget {
  const _DetailedBlock({required this.record});

  final VoteRecord record;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Divider(height: 1, thickness: 1),
        const SizedBox(height: 10),
        const Text(
          '核心理由（完整）',
          style: TextStyle(color: AppColors.textFaint, fontSize: 10.5),
        ),
        const SizedBox(height: 4),
        Text(
          record.reason,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 12.5,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          '完整论证 · 详细分析阶段',
          style: TextStyle(color: AppColors.textFaint, fontSize: 10.5),
        ),
        const SizedBox(height: 4),
        Text(
          record.detailedReasoning.isEmpty
              ? record.rawResponse
              : record.detailedReasoning,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 12.5,
            height: 1.68,
          ),
        ),
        const SizedBox(height: 10),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          // 表决卡带底色：给 ListTile 一个自己的透明 Material 祖先，
          // 避免 Flutter 判定 ink splashes 被外层 DecoratedBox 遮挡。
          child: Material(
            type: MaterialType.transparency,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 6),
              title: const Text(
                '查看原始模型响应',
                style: TextStyle(color: AppColors.textFaint, fontSize: 11),
              ),
              iconColor: AppColors.textFaint,
              collapsedIconColor: AppColors.textFaint,
              children: <Widget>[
                Text(
                  record.rawResponse,
                  style: const TextStyle(
                    color: AppColors.textFaint,
                    fontSize: 11.5,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// 旧版会议记录 / 模拟会议的兼容卡。
///
/// 没有结构化表决字段时，立场**直接沿用原记录的 `Speech.stance`**，
/// 不从摘要重新推断或改写投票；默认只显示一句话摘要，点击可查看完整原文。
class LegacyVoteCard extends StatefulWidget {
  const LegacyVoteCard({super.key, required this.speech});

  final Speech speech;

  @override
  State<LegacyVoteCard> createState() => _LegacyVoteCardState();

  static const String expandLabel = '查看完整发言';
  static const String collapseLabel = '收起完整发言';
}

class _LegacyVoteCardState extends State<LegacyVoteCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final speech = widget.speech;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        decoration: BoxDecoration(
          color: AppColors.surface.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: AppColors.lineSoft),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                MindlingAvatar(
                  artId: speech.artId,
                  state: visualForSpeech(speech),
                  size: 38,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        speech.speakerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        speech.speakerRole,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TinyTag(speech.stance.label, color: stanceColor(speech.stance)),
              ],
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: <Widget>[
                TinyTag(speech.phase.label, color: AppColors.violet),
                const TinyTag('旧式记录', color: AppColors.graphite),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              _summary(speech.content),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 12.8,
                height: 1.55,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('legacy_expand_toggle'),
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                ),
                label: Text(
                  _expanded
                      ? LegacyVoteCard.collapseLabel
                      : LegacyVoteCard.expandLabel,
                  style: const TextStyle(fontSize: 11.5),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textMuted,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
            if (_expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Divider(height: 1, thickness: 1),
                    const SizedBox(height: 8),
                    const Text(
                      '该记录没有结构化表决字段；立场沿用原记录标注，未做任何推断或改写。',
                      style: TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 10.5,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      speech.content,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                        height: 1.68,
                      ),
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

/// 只做展示层摘要，原文完整保留在 Speech.content 中。
String _summary(String content) {
  final clean = content.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return '（无内容）';
  return clean.length <= 46 ? clean : '${clean.substring(0, 46)}…';
}
