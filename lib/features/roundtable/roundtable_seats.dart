import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';

/// 席位与议员身份的绑定规则。
///
/// 六位常设议员各有一个**固定席位**：席位编号由这份名单决定，
/// 不随参与顺序、发言顺序或议题变化而重排。未参加本场议事的人保留空席
/// （标注「缺席」），自定义议员 / 临时专家属于发言区来宾，不占第七席，
/// 用户也永远不在圆桌内。
class RoundtableSeating {
  const RoundtableSeating._();

  /// 与 [RoundtableGeometry.seatAngles] 一一对应的固定名单。
  static const List<String> standingIds = <String>[
    'finance',
    'strategy',
    'life',
    'tech',
    'inspector',
    'social',
  ];

  static const int seatCount = 6;

  /// 是否常设议员。
  static bool isStanding(String memberId) => standingIds.contains(memberId);

  /// 固定席位编号；非六位常设议员返回 null（来宾，不设席位）。
  static int? seatIndexOf(String memberId) {
    final i = standingIds.indexOf(memberId);
    return i < 0 ? null : i;
  }

  /// 生成六席快照。
  ///
  /// [participantIds] 来自 `CouncilSession.participantIds`（真实会议逻辑的结果），
  /// [members] 来自现有议员档案；两者都不修改。
  static List<RoundtableSeat> assign({
    required List<String> participantIds,
    required List<CouncilMember> members,
  }) {
    final byId = <String, CouncilMember>{
      for (final m in members) m.id: m,
    };
    final participants = participantIds.toSet();
    return List<RoundtableSeat>.generate(seatCount, (int index) {
      final id = standingIds[index];
      final member = byId[id];
      final name = member?.name ?? id;
      final role = member?.role ?? '常设议员';
      final artId = member?.artId ?? id;
      final present =
          participants.contains(id) && (member?.active ?? true) &&
         !(member?.isCore ?? false);
      return RoundtableSeat(
        index: index,
        memberId: id,
        name: name,
        role: role,
        artId: artId,
        present: present,
        pose: present ? RoundtablePose.seated : RoundtablePose.absent,
      );
    }, growable: false);
  }

  /// 本场不占席的来宾（自定义议员 / 临时专家），仅在发言区出现。
  /// 常设议员缺席时不会变成来宾，席位会保持空置以保留圆桌结构。
  static List<CouncilMember> guests({
    required List<String> participantIds,
    required List<CouncilMember> members,
  }) => <CouncilMember>[
    for (final id in participantIds)
      if (!isStanding(id))
        for (final m in members)
          if (m.id == id) m,
  ];
}
