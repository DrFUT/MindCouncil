import 'package:flutter/material.dart';

import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

Color stanceColor(SpeechStance stance) => switch (stance) {
  SpeechStance.support => AppColors.green,
  SpeechStance.oppose => AppColors.coral,
  SpeechStance.question => AppColors.amber,
  SpeechStance.supplement => AppColors.blue,
  SpeechStance.summary => AppColors.violet,
  SpeechStance.neutral => AppColors.textMuted,
};

MemberVisualState visualForSpeech(Speech speech) {
  if (speech.phase == SpeechPhase.chairSummary) {
    return MemberVisualState.idle;
  }
  return switch (speech.stance) {
    SpeechStance.support => MemberVisualState.agreeing,
    SpeechStance.oppose => MemberVisualState.disagreeing,
    SpeechStance.question => MemberVisualState.warning,
    SpeechStance.supplement => MemberVisualState.speaking,
    SpeechStance.summary => MemberVisualState.thinking,
    SpeechStance.neutral => MemberVisualState.idle,
  };
}

/// 议事发言：角色像素形象 + 姓名 / 职位 / 阶段 / 立场 / 质疑对象 / 内容。
/// 不是「聊天气泡换头像」，而是能读出议事结构的记录行。
class SpeechCard extends StatelessWidget {
  const SpeechCard({super.key, required this.speech});

  final Speech speech;

  bool get _isChair => speech.phase == SpeechPhase.chairSummary;

  @override
  Widget build(BuildContext context) {
    final color = stanceColor(speech.stance);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            MindlingAvatar(
              artId: speech.artId,
              state: visualForSpeech(speech),
              size: 46,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    speech.speakerName,
                    style: TextStyle(
                      color: speech.isUser ? AppColors.accent : AppColors.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    speech.speakerRole,
                    style: const TextStyle(
                      color: AppColors.textFaint,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: <Widget>[
            TinyTag(speech.phase.label, color: AppColors.violet),
            TinyTag(speech.stance.label, color: color),
            if (speech.targetName != null)
              TinyTag('质疑 → ${speech.targetName}', color: AppColors.amber),
          ],
        ),
        const SizedBox(height: 9),
        Text(
          speech.content,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 13.5,
            height: 1.62,
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: EdgeInsets.fromLTRB(
          _isChair ? 14 : 0,
          14,
          _isChair ? 14 : 0,
          16,
        ),
        decoration: _isChair
            ? BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(12),
                border: Border(
                  left: BorderSide(
                    color: AppColors.violet.withValues(alpha: 0.8),
                    width: 3,
                  ),
                ),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            content,
            if (!_isChair)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Divider(height: 1, thickness: 1),
              ),
          ],
        ),
      ),
    );
  }
}
