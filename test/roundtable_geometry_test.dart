import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/features/roundtable/roundtable_geometry.dart';

void main() {
  group('圆桌几何布局', () {
    test('六个席位均匀分布，且没有第七席', () {
      const g = RoundtableGeometry(width: 400, height: 360);
      expect(RoundtableGeometry.seatCount, 6);
      expect(g.seats.length, 6);
      expect(RoundtableGeometry.seatAngles.length, 6);
      for (var i = 0; i < 6; i++) {
        for (var j = i + 1; j < 6; j++) {
          expect(g.seat(i).distanceTo(g.seat(j)), greaterThan(40),
              reason: '席位不能重叠');
        }
      }
    });

    test('席位固定在椭圆四周，开放发言区在圆桌前方且不占席', () {
      const g = RoundtableGeometry(width: 400, height: 360);
      expect(g.floorSpot.y, greaterThan(g.tableCenter.y + g.tableRy),
          reason: '发言区必须在桌子前沿之外，不是第七个席位');
      expect(g.floorSpot.x, closeTo(g.tableCenter.x, 0.001));
      for (final seat in g.seats) {
        expect(seat.distanceTo(g.floorSpot), greaterThan(30));
      }
    });

    test('行走路径从席位出发、到发言区结束，中途不穿过桌面', () {
      const g = RoundtableGeometry(width: 400, height: 360);
      for (var i = 0; i < 6; i++) {
        expect(g.walkPoint(i, 0).distanceTo(g.seat(i)), lessThan(0.001));
        expect(g.walkPoint(i, 1).distanceTo(g.floorSpot), lessThan(0.001));
        final mid = g.walkPoint(i, 0.5);
        expect(mid.y, greaterThan(g.tableCenter.y), reason: '绕开桌面走前半场');
      }
    });

    test('屏幕适配：不同尺寸都落在画布内，缩放有上下限', () {
      for (final size in <(double, double)>[
        (280, 240),
        (320, 640),
        (390, 844),
        (820, 1180),
        (1600, 900),
      ]) {
        final g = RoundtableGeometry(width: size.$1, height: size.$2);
        expect(g.fitsCanvas, isTrue, reason: '${size.$1}×${size.$2} 越界');
        expect(g.scale, inInclusiveRange(0.65, 1.55));
        expect(g.tableRx, greaterThan(0));
        expect(g.tableRy, greaterThan(0));
      }
    });

    test('近端角色比远端大，形成斜俯视纵深；布局确定不随机', () {
      const a = RoundtableGeometry(width: 400, height: 360);
      const b = RoundtableGeometry(width: 400, height: 360);
      for (var i = 0; i < 6; i++) {
        expect(a.seat(i).x, b.seat(i).x);
        expect(a.seat(i).y, b.seat(i).y);
        expect(a.avatarSize(i), greaterThan(0));
      }
      final front = a.avatarSize(1);
      final back = a.avatarSize(4);
      expect(front, greaterThan(back));
      expect(a.isFrontSeat(1), isTrue);
      expect(a.isFrontSeat(4), isFalse);
      expect(a.floorAvatarSize, greaterThan(front));
    });
  });
}
