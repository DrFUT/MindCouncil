import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/proposal.dart';

/// ─────────────────────────────────────────────────────────────
/// 未来接入真实 AI 的替换点。
///
/// 本原型中的 Mock 实现只使用本地脚本。替换时无需改动 UI：
/// 在 CouncilController 构造处注入真实实现即可（依赖倒置）。
/// ─────────────────────────────────────────────────────────────

/// 模型供应商接口。真实实现可为 OpenAI-compatible / 多供应商路由。
abstract class ModelProvider {
  String get displayName;

  /// 是否真的调用了大模型。原型必须为 false。
  bool get isRealAi;

  List<ModelOption> availableModels();

  /// 真实实现返回模型输出；Mock 实现明确拒绝，避免伪装成真实 AI。
  Future<String> complete(String prompt);
}

class ModelOption {
  const ModelOption({required this.id, required this.name, required this.note});

  final String id;
  final String name;
  final String note;
}

/// 议事调度器：匹配议员、评估复杂度、决定轮数、邀请专家、成立委员会。
abstract class CouncilOrchestrator {
  List<String> matchMembers({
    required String question,
    required List<CouncilMember> members,
    required List<String> preferredIds,
    required SessionComplexity complexity,
    required bool autoMatch,
    List<String> manualIds,
  });

  SessionComplexity assessComplexity(String question, String scriptKey);

  int roundsFor(SessionComplexity complexity);

  String chairLabel(InteractionMode mode);

  List<String> pickExperts({
    required String? suggestedExpertId,
    required List<Expert> experts,
    required SessionComplexity complexity,
    required String question,
  });

  Committee? pickCommittee({
    required String? committeeName,
    required List<Committee> committees,
    required SessionComplexity complexity,
  });
}

/// 模拟 / 真实辩论生成服务。
abstract class DeliberationService {
  CouncilSession createSession({
    required String sessionId,
    required String question,
    required InteractionMode mode,
    required List<CouncilMember> members,
    required List<Expert> experts,
    required List<Committee> committees,
    required CouncilOrchestrator orchestrator,
    required bool autoMatch,
    required List<String> manualIds,
    List<String>? matchedIds,
    SessionComplexity? complexityOverride,
    String? title,
    DateTime? createdAt,
  });
}

/// 主动提案服务。未来可替换为定期巡查 / 事件触发引擎。
abstract class ProposalService {
  List<Proposal> initialProposals();

  String statusExplanation(ProposalStatus status);

  /// 由已裁定会议派生一条待审阅提案（原型中未自动调用，仅保留扩展点）。
  Proposal? deriveFromSession(CouncilSession session);
}

/// 议员记忆服务。未来可替换为向量记忆 / 长期档案。
abstract class MemoryService {
  String summaryFor(CouncilMember member);

  /// 汇总该议员在历史会议中的真实发言（本地记录）。
  List<String> historicalQuotes(String memberId, List<CouncilSession> sessions);

  String statusFor(CouncilMember member);
}
