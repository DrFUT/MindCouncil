import 'package:flutter/material.dart';

import 'package:mind_council/features/roundtable/roundtable_geometry.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';
import 'package:mind_council/widgets/mindling_meta.dart';

/// 圆桌角色：把新的 [RoundtablePose] 映射到**既有**像素素材状态。
///
/// 不修改 `MemberVisualState`、不改素材命名、不新增图片资源；
/// 离席 / 行走 / 发言 / 回席用位置与缩放动画表达，素材状态只做语义映射。
/// 这里刻意不使用 `repeat()` 的常驻动画控制器，避免测试里 `pumpAndSettle`
/// 永远无法静止，也避免真实设备上无意义的持续重绘。
class RoundtableActor extends StatelessWidget {
  const RoundtableActor({
    super.key,
    required this.seat,
    required this.geometry,
    required this.active,
    this.onTap,
  });

  final RoundtableSeat seat;
  final RoundtableGeometry geometry;
  final bool active;
  final VoidCallback? onTap;

  static const Duration moveDuration = Duration(milliseconds: 460);

  MemberVisualState get _artState => switch (seat.pose) {
    RoundtablePose.thinking => MemberVisualState.thinking,
    RoundtablePose.speaking ||
    RoundtablePose.walking ||
    RoundtablePose.returning => MemberVisualState.speaking,
    RoundtablePose.warning => MemberVisualState.warning,
    RoundtablePose.absent => MemberVisualState.sleeping,
    RoundtablePose.voting => _voteState(seat.stance),
    RoundtablePose.listening || RoundtablePose.seated => MemberVisualState.idle,
  };

  static MemberVisualState _voteState(VoteStance? stance) => switch (stance) {
    VoteStance.support => MemberVisualState.agreeing,
    VoteStance.conditionalSupport => MemberVisualState.speaking,
    VoteStance.abstain => MemberVisualState.idle,
    VoteStance.conditionalOpposition => MemberVisualState.warning,
    VoteStance.oppose => MemberVisualState.disagreeing,
    VoteStance.uncertain => MemberVisualState.thinking,
    null => MemberVisualState.idle,
  };

  RtPoint get _target {
    if (seat.pose.atFloor) return geometry.floorSpot;
    return geometry.seat(seat.index);
  }

  double get _size => seat.pose == RoundtablePose.speaking
      ? geometry.floorAvatarSize
      : geometry.avatarSize(seat.index);

  Color get _glow => switch (seat.pose) {
    RoundtablePose.speaking => AppColors.accent,
    RoundtablePose.thinking => AppColors.violet,
    RoundtablePose.voting => voteGlow(seat.stance),
    RoundtablePose.warning => AppColors.coral,
    RoundtablePose.absent => AppColors.line,
    _ => MindlingMeta.accentOf(seat.artId),
  };

  static Color voteGlow(VoteStance? stance) => switch (stance) {
    VoteStance.support => AppColors.green,
    VoteStance.conditionalSupport => AppColors.accent,
    VoteStance.abstain => AppColors.textMuted,
    VoteStance.conditionalOpposition => AppColors.amber,
    VoteStance.oppose => AppColors.coral,
    VoteStance.uncertain => AppColors.violet,
    null => AppColors.textMuted,
  };

  @override
  Widget build(BuildContext context) {
    final point = _target;
    final size = _size;
    final dim = !seat.present ||
        (seat.pose == RoundtablePose.listening && !active) ||
        seat.pose == RoundtablePose.absent;
    final accent = _glow;

    return AnimatedPositioned(
      duration: seat.pose.atFloor || seat.pose == RoundtablePose.returning
          ? moveDuration
          : const Duration(milliseconds: 220),
      curve: Curves.easeInOut,
      left: point.x - size / 2,
      top: point.y - size / 2,
      width: size * 1.9,
      height: size * 2.15,
      child: GestureDetector(
        behavior: onTap == null ? HitTestBehavior.translucent : HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: dim ? 0.42 : 1,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AnimatedScale(
                duration: const Duration(milliseconds: 240),
                scale: seat.pose == RoundtablePose.speaking ? 1.06 : 1,
                child: Container(
                  width: size,
                  height: size,
                  decoration: seat.pose == RoundtablePose.speaking ||
                          seat.pose == RoundtablePose.thinking ||
                          seat.pose == RoundtablePose.voting
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: accent.withValues(alpha: 0.42),
                              blurRadius: 14,
                              spreadRadius: 1,
                            ),
                          ],
                        )
                      : null,
                  child: MindlingAvatar(
                    artId: seat.artId,
                    state: _artState,
                    size: size,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                width: size * 1.9,
                child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppColors.bgDeep.withValues(alpha: 0.82),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: active ? accent : AppColors.lineSoft,
                    width: active ? 1.2 : 0.8,
                  ),
                ),
                child: Text(
                  seat.present ? seat.name : '${seat.name} · 缺席',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? accent : AppColors.textMuted,
                    fontSize: (9.5 * geometry.scale).clamp(8.0, 12.0),
                    fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
                ),
              ),
              if (active)
                Text(
                  seat.pose.label,
                  style: TextStyle(
                    color: accent.withValues(alpha: 0.9),
                    fontSize: (8.5 * geometry.scale).clamp(7.5, 10.5),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
