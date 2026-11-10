import 'package:flutter/material.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/theme/app_colors.dart';

String _two(int n) => n.toString().padLeft(2, '0');

String formatWhen(DateTime t) =>
    '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}';

String formatDay(DateTime t) => '${t.month}月${t.day}日';

String relativeWhen(DateTime t, DateTime now) {
  final diff = now.difference(t);
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 8) return '${diff.inDays} 天前';
  return formatDay(t);
}

/// 分区标题：靠排版和留白组织层级，而不是给每个元素套卡片。
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.subtitle});

  final String title;
  final Widget? action;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              if (action != null) action!,
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                subtitle!,
                style: const TextStyle(
                  color: AppColors.textFaint,
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class Hairline extends StatelessWidget {
  const Hairline({super.key, this.indent = 20});

  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: indent),
    child: const Divider(height: 1, thickness: 1),
  );
}

class TinyTag extends StatelessWidget {
  const TinyTag(this.label, {super.key, this.color = AppColors.textMuted});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: color.withValues(alpha: 0.32)),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// 议事来源标识：模拟与真实 AI 必须一眼可辨，不允许混用文案。
class SimulationBadge extends StatelessWidget {
  const SimulationBadge({
    super.key,
    this.full = false,
    this.isSimulated = true,
  });

  final bool full;

  /// false = 本场会议确实调用了真实大模型。
  final bool isSimulated;

  @override
  Widget build(BuildContext context) {
    final color = isSimulated ? AppColors.textFaint : AppColors.accent;
    final label = isSimulated
        ? (full ? AppConstants.simulationLabel : AppConstants.simulationShort)
        : (full ? AppConstants.realAiLabel : AppConstants.realAiShort);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(
          isSimulated ? Icons.science_outlined : Icons.auto_awesome_outlined,
          size: 13,
          color: color,
        ),
        const SizedBox(width: 5),
        Text(label, style: TextStyle(color: color, fontSize: 11)),
      ],
    );
  }
}

/// 侧向色条说明条，不用大面积卡片。
class InfoBanner extends StatelessWidget {
  const InfoBanner(this.text, {super.key, this.color = AppColors.accent});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.055),
      borderRadius: BorderRadius.circular(9),
      border: Border(
        left: BorderSide(color: color.withValues(alpha: 0.75), width: 2.5),
      ),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: AppColors.textMuted.withValues(alpha: 0.95),
        fontSize: 12,
        height: 1.55,
      ),
    ),
  );
}

class EmptyView extends StatelessWidget {
  const EmptyView({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon = Icons.inbox_outlined,
  });

  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 32),
    child: Column(
      children: <Widget>[
        Icon(icon, color: AppColors.textFaint, size: 32),
        const SizedBox(height: 14),
        Text(
          title,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.textFaint,
            fontSize: 12,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

/// 三模式切换：同一套系统的三种交互规则。
class ModeSelector extends StatelessWidget {
  const ModeSelector({
    super.key,
    required this.current,
    required this.onChanged,
    this.compact = false,
  });

  final InteractionMode current;
  final ValueChanged<InteractionMode> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: InteractionMode.values.map((mode) {
        final selected = mode == current;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: GestureDetector(
              onTap: () => onChanged(mode),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: EdgeInsets.symmetric(
                  vertical: compact ? 10 : 13,
                  horizontal: 6,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withValues(alpha: 0.13)
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: selected
                        ? AppColors.accent.withValues(alpha: 0.65)
                        : AppColors.line,
                  ),
                ),
                child: Column(
                  children: <Widget>[
                    Text(
                      mode.shortLabel,
                      style: TextStyle(
                        color: selected ? AppColors.accent : AppColors.text,
                        fontSize: compact ? 13 : 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (!compact) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        mode.userRole,
                        style: const TextStyle(
                          color: AppColors.textFaint,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
