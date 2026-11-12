import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:mind_council/features/roundtable/roundtable_actor.dart';
import 'package:mind_council/features/roundtable/roundtable_geometry.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/mindling_meta.dart';

/// 2.5D Pixel Art 议会大厅。
///
/// 纯 Flutter `CustomPaint` 绘制：斜俯视地板、椭圆圆桌的侧面厚度、
/// 六个固定席位的座位环、开放式发言区光环。没有游戏引擎、没有 3D 依赖、
/// 没有网络素材，也不需要新增 pubspec 依赖或图片资源。
///
/// [revision] 只在场景语义变化时改变，时间线的每帧 tick 不会触发重绘。
class RoundtableScene extends StatelessWidget {
  const RoundtableScene({
    super.key,
    required this.scene,
    this.onSeatTap,
  });

  final RoundtableSceneState scene;
  final void Function(RoundtableSeat seat)? onSeatTap;

  String get revision => <Object?>[
    scene.phase,
    scene.activeSpeakerId,
    scene.revealedVotes,
    for (final s in scene.seats) <Object?>[s.pose, s.stance, s.present],
  ].toString();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final geometry = RoundtableGeometry(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
        );
        final seats = List<RoundtableSeat>.from(scene.seats)
          ..sort((a, b) => geometry.seat(a.index).y.compareTo(geometry.seat(b.index).y));

        return ClipRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned.fill(
                child: CustomPaint(
                  painter: _HallPainter(geometry: geometry, scene: scene, revision: revision),
                  isComplex: false,
                  willChange: false,
                ),
              ),
              // 席位角色：按 y 排序绘制，远端先画，近端后画，形成前后遮挡。
              for (final seat in seats)
                RoundtableActor(
                  key: ValueKey<String>('roundtable-seat-${seat.memberId}'),
                  seat: seat,
                  geometry: geometry,
                  active: scene.activeSpeakerId == seat.memberId,
                  onTap: onSeatTap == null ? null : () => onSeatTap!(seat),
                ),
              // 圆桌前沿：覆盖近端角色下半身，强化斜俯视纵深。
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _FrontRimPainter(geometry: geometry),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: geometry.floorSpot.y + geometry.floorAvatarSize * 0.55,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.bgDeep.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.accentDim),
                      ),
                      child: Text(
                        '开放发言区 · 不设第七席',
                        style: TextStyle(
                          color: AppColors.accent.withValues(alpha: 0.82),
                          fontSize: (10 * geometry.scale).clamp(8.5, 12.0),
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HallPainter extends CustomPainter {
  const _HallPainter({
    required this.geometry,
    required this.scene,
    required this.revision,
  });

  final RoundtableGeometry geometry;
  final RoundtableSceneState scene;
  final String revision;

  @override
  void paint(Canvas canvas, Size size) {
    final w = geometry.width;
    final h = geometry.height;
    if (w <= 0 || h <= 0) return;

    // ── 墙面与渐变底色 ──────────────────────────────────────────
    final wall = Rect.fromLTWH(0, 0, w, h * 0.36);
    canvas.drawRect(
      wall,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF070C12), Color(0xFF101C26)],
        ).createShader(wall),
    );

    // 像素风壁柱与竖窗：硬边矩形，不用抗锯齿，保持像素感。
    final pillar = Paint()..isAntiAlias = false;
    final pillarCount = 7;
    for (var i = 0; i <= pillarCount; i++) {
      final x = w * i / pillarCount;
      pillar.color = const Color(0xFF172632);
      canvas.drawRect(Rect.fromLTWH(x - 4, h * 0.04, 8, h * 0.28), pillar);
      pillar.color = const Color(0xFF1E3442);
      canvas.drawRect(Rect.fromLTWH(x - 1, h * 0.06, 2, h * 0.23), pillar);
      if (i < pillarCount) {
        pillar.color = const Color(0xFF223C4A);
        final cx = x + w / pillarCount / 2;
        canvas.drawRect(Rect.fromLTWH(cx - 3, h * 0.09, 6, h * 0.13), pillar);
        pillar.color = const Color(0xFF2C5560);
        canvas.drawRect(Rect.fromLTWH(cx - 2, h * 0.10, 4, h * 0.11), pillar);
      }
    }

    // ── 地板：梯形透视网格 ─────────────────────────────────────
    final horizon = h * 0.34;
    final floor = Rect.fromLTWH(0, horizon, w, h - horizon);
    canvas.drawRect(
      floor,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF101A23), Color(0xFF0A121A)],
        ).createShader(floor),
    );
    final grid = Paint()
      ..color = const Color(0xFF1C2D38)
      ..strokeWidth = 1
      ..isAntiAlias = false;
    for (var i = 1; i <= 7; i++) {
      final t = i / 7;
      final y = horizon + (h - horizon) * t * t;
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }
    for (var i = -4; i <= 4; i++) {
      final bottomX = w / 2 + i * w * 0.17;
      canvas.drawLine(
        Offset(w / 2 + i * w * 0.035, horizon),
        Offset(bottomX, h),
        grid,
      );
    }

    // ── 圆桌投影与地毯 ─────────────────────────────────────────
    final center = Offset(geometry.tableCenter.x, geometry.tableCenter.y);
    final rx = geometry.tableRx;
    final ry = geometry.tableRy;
    final thick = geometry.tableThickness;

    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx, center.dy + thick + 12 * geometry.scale),
        width: rx * 2.55,
        height: ry * 2.35,
      ),
      Paint()..color = const Color(0xFF060A0F).withValues(alpha: 0.72),
    );
    final carpet = Paint()
      ..color = const Color(0xFF162A31)
      ..isAntiAlias = false;
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2.9, height: ry * 3.1),
      carpet,
    );
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2.7, height: ry * 2.9),
      Paint()
        ..color = const Color(0xFF1E3C43)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // ── 圆桌侧面（2.5D 厚度） ─────────────────────────────────
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx, center.dy + thick),
        width: rx * 2,
        height: ry * 2,
      ),
      Paint()..color = const Color(0xFF20303A),
    );
    canvas.drawRect(
      Rect.fromLTWH(center.dx - rx, center.dy, rx * 2, thick),
      Paint()..color = const Color(0xFF263945),
    );

    // ── 桌面：低饱和石质 / 木质渐变 + 内圈刻线 ────────────────
    final topRect = Rect.fromCenter(center: center, width: rx * 2, height: ry * 2);
    canvas.drawOval(
      topRect,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0xFF2C4650), Color(0xFF1B2C35)],
        ).createShader(topRect),
    );
    canvas.drawOval(
      topRect,
      Paint()
        ..color = const Color(0xFF4A6A70)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 1.55, height: ry * 1.55),
      Paint()
        ..color = const Color(0xFF3A5A60).withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // 桌面中央六边形徽记（六席，不含第七席）。
    final emblem = Paint()..color = AppColors.accent.withValues(alpha: 0.36);
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = -math.pi / 2 + i * math.pi / 3;
      final p = Offset(
        center.dx + math.cos(a) * rx * 0.26,
        center.dy + math.sin(a) * ry * 0.42,
      );
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, emblem..style = PaintingStyle.fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.accent.withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    // ── 六个席位环：固定位置，按姿态/表决亮色 ──────────────────
    for (final seat in scene.seats) {
      final p = geometry.seat(seat.index);
      final ring = Rect.fromCenter(
        center: Offset(p.x, p.y + 4 * geometry.scale),
        width: geometry.avatarSize(seat.index) * 1.5,
        height: geometry.avatarSize(seat.index) * 0.72,
      );
      final color = _seatColor(seat);
      canvas.drawOval(
        ring,
        Paint()..color = color.withValues(alpha: 0.16),
      );
      canvas.drawOval(
        ring,
        Paint()
          ..color = color.withValues(alpha: seat.present ? 0.85 : 0.32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = seat.pose == RoundtablePose.speaking ? 2.4 : 1.4,
      );
      // 席位编号（1–6），像素风小方块而不是文字，避免缩放失真。
      final dot = Paint()..isAntiAlias = false;
      dot.color = color.withValues(alpha: 0.8);
      for (var d = 0; d <= seat.index; d++) {
        canvas.drawRect(
          Rect.fromLTWH(
            p.x - 9 * geometry.scale + d * 3.6 * geometry.scale,
            p.y + geometry.avatarSize(seat.index) * 0.42,
            2.2 * geometry.scale,
            2.2 * geometry.scale,
          ),
          dot,
        );
      }
    }

    // ── 开放发言区光环 + 当前发言者聚光 ────────────────────────
    final floorPoint = geometry.floorSpot;
    final spot = Rect.fromCenter(
      center: Offset(floorPoint.x, floorPoint.y),
      width: geometry.floorAvatarSize * 2.5,
      height: geometry.floorAvatarSize * 1.05,
    );
    final hasSpeaker = scene.activeSpeakerId != null;
    canvas.drawOval(
      spot,
      Paint()
        ..color = (hasSpeaker ? AppColors.accent : AppColors.accentDim)
            .withValues(alpha: hasSpeaker ? 0.20 : 0.10),
    );
    canvas.drawOval(
      spot,
      Paint()
        ..color = (hasSpeaker ? AppColors.accent : AppColors.line)
            .withValues(alpha: hasSpeaker ? 0.9 : 0.6)
        ..style = PaintingStyle.stroke
        ..strokeWidth = hasSpeaker ? 2.2 : 1.2,
    );
    if (hasSpeaker) {
      final glow = Rect.fromCenter(
        center: Offset(floorPoint.x, floorPoint.y),
        width: geometry.floorAvatarSize * 4.4,
        height: geometry.floorAvatarSize * 2.6,
      );
      canvas.drawOval(
        glow,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              AppColors.accent.withValues(alpha: 0.18),
              AppColors.accent.withValues(alpha: 0),
            ],
          ).createShader(glow),
      );
    }
  }

  Color _seatColor(RoundtableSeat seat) {
    if (!seat.present) return AppColors.line;
    return switch (seat.pose) {
      RoundtablePose.speaking => AppColors.accent,
      RoundtablePose.thinking => AppColors.violet,
      RoundtablePose.warning => AppColors.coral,
      RoundtablePose.voting => RoundtableActor.voteGlow(seat.stance),
      RoundtablePose.listening => AppColors.blue,
      _ => MindlingMeta.accentOf(seat.artId),
    };
  }

  @override
  bool shouldRepaint(covariant _HallPainter old) =>
      old.revision != revision ||
      old.geometry.width != geometry.width ||
      old.geometry.height != geometry.height;
}

/// 圆桌前沿：单独一层，盖住近端角色下缘，制造「坐在桌后」的遮挡。
class _FrontRimPainter extends CustomPainter {
  const _FrontRimPainter({required this.geometry});

  final RoundtableGeometry geometry;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(geometry.tableCenter.x, geometry.tableCenter.y);
    final rx = geometry.tableRx;
    final ry = geometry.tableRy;
    final band = Rect.fromCenter(
      center: Offset(c.dx, c.dy + geometry.tableThickness * 0.5),
      width: rx * 2,
      height: ry * 2,
    );
    // 只重绘椭圆下半部的一条弧，不遮住桌面徽记与远端角色。
    final arc = Path()
      ..addArc(band, 0.12 * math.pi, 0.76 * math.pi);
    canvas.drawPath(
      arc,
      Paint()
        ..color = const Color(0xFF33505A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5 * geometry.scale,
    );
    canvas.drawPath(
      arc,
      Paint()
        ..color = const Color(0xFF1A2A33)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * geometry.scale,
    );
  }

  @override
  bool shouldRepaint(covariant _FrontRimPainter old) =>
      old.geometry.width != geometry.width ||
      old.geometry.height != geometry.height;
}
