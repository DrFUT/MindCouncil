import 'package:flutter/material.dart';

import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/mindling_meta.dart';

/// 本地像素角色。素材随 App 打包，不依赖网络。
/// FilterQuality.none 保证放大后仍是硬边像素，而不是模糊插值。
class MindlingAvatar extends StatelessWidget {
  const MindlingAvatar({
    super.key,
    required this.artId,
    this.state = MemberVisualState.idle,
    this.size = 56,
  });

  final String artId;
  final MemberVisualState state;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      MindlingMeta.asset(artId, state),
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.none,
      gaplessPlayback: true,
      errorBuilder: (context, error, stack) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: AppColors.surfaceRaised,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: MindlingMeta.accentOf(artId)),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.blur_on,
          color: MindlingMeta.accentOf(artId),
          size: size * 0.5,
        ),
      ),
    );
  }
}

/// 首页主脑核心的轻量呼吸动画：只做缓慢缩放，不做花哨特效。
class BreathingMindling extends StatefulWidget {
  const BreathingMindling({
    super.key,
    required this.artId,
    this.state = MemberVisualState.idle,
    this.size = 112,
  });

  final String artId;
  final MemberVisualState state;
  final double size;

  @override
  State<BreathingMindling> createState() => _BreathingMindlingState();
}

class _BreathingMindlingState extends State<BreathingMindling>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: Tween<double>(
        begin: 0.965,
        end: 1.035,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: MindlingAvatar(
        artId: widget.artId,
        state: widget.state,
        size: widget.size,
      ),
    );
  }
}
