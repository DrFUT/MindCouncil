import 'package:mind_council/core/constants.dart';
import 'package:mind_council/core/json_utils.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/proposal.dart';

/// 应用完整状态。整份状态以单个 JSON 保存到本地，避免多键之间出现不一致。
class AppState {
  AppState({
    required this.currentMode,
    required this.members,
    required this.experts,
    required this.committees,
    required this.sessions,
    required this.proposals,
    required this.decisions,
    required this.lastUpdated,
    this.schemaVersion = AppConstants.schemaVersion,
    this.seeded = false,
    this.engineMode = AiEngineMode.simulation,
  });

  int schemaVersion;
  InteractionMode currentMode;
  List<CouncilMember> members;
  List<Expert> experts;
  List<Committee> committees;
  List<CouncilSession> sessions;
  List<Proposal> proposals;
  List<Decision> decisions;
  DateTime lastUpdated;
  bool seeded;

  /// v0.2.0：默认沿用 v0.1.0 的模拟议事，用户可显式切换到真实 AI。
  AiEngineMode engineMode;

  /// 全新的空状态（随后由 controller 注入种子数据）。
  factory AppState.empty() => AppState(
    currentMode: InteractionMode.councilor,
    members: <CouncilMember>[],
    experts: <Expert>[],
    committees: <Committee>[],
    sessions: <CouncilSession>[],
    proposals: <Proposal>[],
    decisions: <Decision>[],
    lastUpdated: DateTime.now(),
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    'currentMode': currentMode.name,
    'members': members.map((e) => e.toJson()).toList(),
    'experts': experts.map((e) => e.toJson()).toList(),
    'committees': committees.map((e) => e.toJson()).toList(),
    'sessions': sessions.map((e) => e.toJson()).toList(),
    'proposals': proposals.map((e) => e.toJson()).toList(),
    'decisions': decisions.map((e) => e.toJson()).toList(),
    'lastUpdated': lastUpdated.toIso8601String(),
    'seeded': seeded,
    'engineMode': engineMode.name,
  };

  factory AppState.fromJson(Map<String, dynamic> json) => AppState(
    schemaVersion: jsonInt(json['schemaVersion'], 1),
    currentMode: modeFromId(json['currentMode'] as String?),
    members: jsonMapList(json['members']).map(CouncilMember.fromJson).toList(),
    experts: jsonMapList(json['experts']).map(Expert.fromJson).toList(),
    committees: jsonMapList(json['committees'])
        .map(Committee.fromJson)
        .toList(),
    sessions: jsonMapList(json['sessions'])
        .map(CouncilSession.fromJson)
        .toList(),
    proposals: jsonMapList(json['proposals']).map(Proposal.fromJson).toList(),
    decisions: jsonMapList(json['decisions']).map(Decision.fromJson).toList(),
    lastUpdated: jsonDate(json['lastUpdated']),
    seeded: jsonBool(json['seeded']),
    engineMode: engineModeFromId(json['engineMode'] as String?),
  );
}
