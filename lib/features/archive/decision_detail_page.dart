import 'package:mind_council/models/interaction_mode.dart';
import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/council/session_detail_page.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

/// 决议详情：归档快照，可回看原会议。
class DecisionDetailPage extends StatelessWidget {
  const DecisionDetailPage({super.key, required this.decisionId});

  final String decisionId;

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    Decision? decision;
    for (final d in council.state.decisions) {
      if (d.id == decisionId) {
        decision = d;
        break;
      }
    }
    if (decision == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('决议详情')),
        body: const Center(
          child: Text('决议不存在', style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }
    final item = decision;
    final color = item.judgment.type == JudgmentType.adopt
        ? AppColors.accent
        : item.judgment.type == JudgmentType.reject
        ? AppColors.coral
        : AppColors.amber;

    return Scaffold(
      appBar: AppBar(title: const Text('决议详情')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SimulationBadge(full: true),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      TinyTag(item.judgment.type.shortLabel, color: color),
                      const SizedBox(width: 8),
                      Text(
                        formatWhen(item.decidedAt),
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
                    '${item.mode.label} · 参与：${item.participantNames.isEmpty ? '未记录' : item.participantNames.join('、')}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader('用户裁定', subtitle: '最终决定权属于用户，裁定可修改'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: InfoBanner(
                item.judgment.note.isEmpty
                    ? '${item.judgment.type.shortLabel}（未填写理由）'
                    : item.judgment.note,
                color: color,
              ),
            ),
            const SectionHeader('议会最终建议'),
            _Body(item.recommendation),
            SectionHeader(
              '保留的不同意见 · ${item.dissent.length}',
              subtitle: '归档时未删除少数意见',
            ),
            if (item.dissent.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  '无',
                  style: TextStyle(color: AppColors.textFaint, fontSize: 12),
                ),
              )
            else
              for (final note in item.dissent)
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: InfoBanner(
                '${AppConstants.acceptanceNotice} ${AppConstants.voteDisclaimer}',
                color: AppColors.amber,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        SessionDetailPage(sessionId: item.sessionId),
                  ),
                ),
                icon: const Icon(Icons.forum_outlined, size: 17),
                label: const Text('查看原会议完整记录'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.text);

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
