import 'dart:math' as math;

/// 纯几何点。刻意不使用 dart:ui，方便逻辑层在无 Flutter 绑定的测试里验证布局。
class RtPoint {
  const RtPoint(this.x, this.y);

  final double x;
  final double y;

  RtPoint lerp(RtPoint other, double t) =>
      RtPoint(x + (other.x - x) * t, y + (other.y - y) * t);

  double distanceTo(RtPoint other) {
    final dx = x - other.x;
    final dy = y - other.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  @override
  String toString() => 'RtPoint(${x.toStringAsFixed(1)}, ${y.toStringAsFixed(1)})';
}

/// 2.5D 圆桌大厅的确定性布局。
///
/// 设计约束（来自任务书）：
/// - 中央椭圆圆桌，六位常设议员按六边形均匀分布在桌边，席位固定不轮换；
/// - 圆桌前方是**开放式发言区**，不是讲台、不是主席座、也不是第七个席位；
/// - 用户不在圆桌内，因此 [seatCount] 恒为 6，不提供第七席坐标；
/// - 斜俯视用「椭圆压扁 + 前后大小差」表达，不引入 3D 引擎或游戏框架。
///
/// 所有坐标都是相对画布的像素值，由 [width] / [height] 一次性推导，
/// 屏幕适配只发生在这里，场景绘制与角色动画都不再各自算比例。
class RoundtableGeometry {
  const RoundtableGeometry({required this.width, required this.height});

  final double width;
  final double height;

  /// 常设席位数。任务书明确「六位常设议员固定席位」，不要改成可配置。
  static const int seatCount = 6;

  /// 六个席位的角度（度）。画布 y 向下，因此 60°/120° 在近端、
  /// 240°/300° 在远端、0°/180° 在左右两侧；正前方 90° 刻意空出来，
  /// 留给开放发言区（那里不是第七席）。
  static const List<double> seatAngles = <double>[
    0,
    60,
    120,
    180,
    240,
    300,
  ];

  /// 画布过小的时候依然保证角色不互相重叠、不越界。
  static const double minWidth = 280;
  static const double minHeight = 240;

  double get _w => math.max(width, minWidth);
  double get _h => math.max(height, minHeight);

  /// 全局缩放：以 400×360 的设计稿为基准，宽高分别约束，避免平板被拉爆。
  double get scale {
    final s = math.min(_w / 400, _h / 360);
    return s.clamp(0.65, 1.55).toDouble();
  }

  RtPoint get tableCenter => RtPoint(_w * 0.5, _h * 0.43);

  double get tableRx => math.min(_w * 0.315, 152 * scale);
  double get tableRy => math.min(_h * 0.155, 76 * scale);

  /// 桌面厚度（2.5D 立体感），与缩放同步。
  double get tableThickness => 15 * scale;

  /// 席位中心：在椭圆外一圈，避免角色坐在桌面上。
  RtPoint seat(int index) {
    final angle = seatAngles[index % seatCount] * math.pi / 180;
    return RtPoint(
      tableCenter.x + math.cos(angle) * tableRx * 1.28,
      tableCenter.y + math.sin(angle) * tableRy * 1.62,
    );
  }

  List<RtPoint> get seats =>
      List<RtPoint>.generate(seatCount, (int i) => seat(i), growable: false);

  /// 开放发言区：圆桌正前方，离桌沿有一段距离。
  RtPoint get floorSpot => RtPoint(_w * 0.5, _h * 0.79);

  /// 发言者从席位走到发言区的中途点（一个轻微的弧线控制点，
  /// 角色动画用 [walkPoint] 做两段插值，避免穿过桌面）。
  RtPoint walkPoint(int seatIndex, double t) {
    final from = seat(seatIndex);
    final to = floorSpot;
    final detour = RtPoint(
      from.x + (to.x - from.x) * 0.5,
      math.max(from.y, to.y) + 12 * scale,
    );
    if (t <= 0.5) return from.lerp(detour, t * 2);
    return detour.lerp(to, (t - 0.5) * 2);
  }

  /// 近端角色略大、远端略小，形成斜俯视纵深；不随机、不随状态抖动。
  double avatarSize(int seatIndex) {
    final angle = seatAngles[seatIndex % seatCount] * math.pi / 180;
    final depth = (math.sin(angle) + 1) / 2; // 0 = 远端, 1 = 近端
    return (46 + depth * 14) * scale;
  }

  /// 发言区角色尺寸：比任何席位都大一点，作为当前焦点。
  double get floorAvatarSize => 62 * scale;

  /// 席位是否在桌子前半侧（用于绘制顺序：后半侧角色在桌面之下）。
  bool isFrontSeat(int seatIndex) =>
      math.sin(seatAngles[seatIndex % seatCount] * math.pi / 180) > 0;

  /// 用于测试与调试：所有关键点都落在画布内，且不产生第七席。
  bool get fitsCanvas {
    bool inside(RtPoint p) =>
        p.x >= 0 && p.x <= _w && p.y >= 0 && p.y <= _h;
    return seats.every(inside) && inside(floorSpot) && inside(tableCenter);
  }
}
