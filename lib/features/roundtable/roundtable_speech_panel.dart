import 'package:flutter/material.dart';

import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/features/roundtable/roundtable_timeline.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

/// 发言面板：当前阶段、当前发言者、结构化互动关系与正文。
///
/// 正文的逐字显现直接读取时间线已经走过的「有效时长」，不另外启动动画
/// 控制器；因此「跳过当前视觉表现」会立刻显示全文，不会删掉任何内容。
class RoundtableSpeechPanel extends StatelessWidget {
  const RoundtableSpeechPanel({
    super.key,
    required this.timeline,
    required this.votes,
    required this.onHistory,
    required this.onFullReasoning,
  });

  final RoundtableTimeline timeline;
  final List<VoteRecord> votes;
  final VoidCallback onHistory;
  final VoidCallback onFullReasoning;

  @override
  Widget build(BuildContext context) {
    final scene = timeline.scene;
    final speech = scene.currentSpeech;
    final interaction = scene.currentInteraction;
    final speaker = speech == null
        ? (scene.activeSpeakerId == null
            ? '议会'
            : scene.seatOf(scene.activeSpeakerId)?.name ?? '议会')
        : speech.speakerName;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.94),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: const Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  scene.phase.label,
                  style: const TextStyle(
                    color: AppColors.accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TinyTag('${scene.cursor + 1} / ${scene.queueLength}', color: AppColors.graphite),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            scene.statusLine.isEmpty ? '等待会议事件…' : scene.statusLine,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 9),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  speaker,
                  style: TextStyle(
                    color: speech?.isUser ?? false
                        ? AppColors.accent
                        : AppColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (interaction.kind != InteractionKind.none)
                TinyTag(interaction.kind.label, color: AppColors.violet),
              if (interaction.hasTarget &&
                  interaction.targetName != null &&
                  interaction.targetName!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: TinyTag('→ ${interaction.targetName}', color: AppColors.amber),
                ),
            ],
          ),
          if (interaction.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                interaction.note,
                style: const TextStyle(color: AppColors.textFaint, fontSize: 10.5),
              ),
            ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58, maxHeight: 132),
            child: SingleChildScrollView(
              child: Text(
                speech == null ? '（暂无发言内容）' : _visibleText(speech),
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 13,
                  height: 1.58,
                ),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: <Widget>[
              _SmallButton(icon: Icons.history, label: '历史发言', onTap: onHistory),
              const SizedBox(width: 8),
              _SmallButton(
                icon: Icons.unfold_more,
                label: '展开完整论证',
                onTap: onFullReasoning,
              ),
              const Spacer(),
              Text(
                '${timeline.speed.toStringAsFixed(0)}× · ${scene.history.length} 条记录',
                style: const TextStyle(color: AppColors.textFaint, fontSize: 10.5),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _visibleText(Speech speech) {
    final text = _displayText(speech);
    final cue = timeline.scene.cue;
    if (cue == null ||
        cue.speech?.id != speech.id ||
        cue.kind != RtCueKind.speaking ||
        cue.hold.inMicroseconds <= 0) {
      return text;
    }
    final fraction = (timeline.elapsed.inMicroseconds / cue.hold.inMicroseconds)
        .clamp(0.0, 1.0)
        .toDouble();
    final count = (text.length * fraction).floor();
    return count >= text.length ? text : text.substring(0, count);
  }

  /// 独立分析阶段的原始响应是 JSON 表决协议；投票已结构化时改读
  /// `detailedReasoning`，避免把原始 JSON 当成发言朗读。完整原文永不删除。
  String _displayText(Speech speech) {
    if (speech.phase == SpeechPhase.independent) {
      for (final v in votes) {
        if (v.speechId != speech.id) continue;
        final reasoning = v.detailedReasoning.trim();
        if (reasoning.isNotEmpty) return reasoning;
        final parts = <String>[
          v.position.trim(),
          v.reason.trim(),
          v.reservation.trim(),
        ].where((String e) => e.isNotEmpty);
        if (parts.isNotEmpty) return parts.join('。');
      }
    }
    return speech.content;
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(7),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: AppColors.textMuted),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
        ],
      ),
    ),
  );
}
