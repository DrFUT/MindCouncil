import 'package:mind_council/core/constants.dart';
import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/services/interfaces.dart';

/// 主动提案的 Mock 实现。
///
/// 正式产品可替换为「定期巡查 + 事件触发」引擎，但当前全部为本地模拟数据，
/// 未连接天气、日历、账单、票务或任何其它 App 的私人数据。
class MockProposalService implements ProposalService {
  @override
  List<Proposal> initialProposals() => SeedData.proposals();

  @override
  String statusExplanation(ProposalStatus status) => switch (status) {
    ProposalStatus.pending => '等待你审阅，议会不会自行执行。',
    ProposalStatus.discussing => '已进入模拟议事，会议记录可在「议会 / 档案」查看。',
    ProposalStatus.adopted => '你认可了这项建议。${AppConstants.acceptanceNotice}',
    ProposalStatus.rejected => '你不采纳这项建议，记录已归档，可随时重新发起。',
    ProposalStatus.deferred => '暂时搁置，条件变化时仍可重新讨论。',
  };

  @override
  Proposal? deriveFromSession(CouncilSession session) {
    if (session.status != SessionStatus.judged) return null;
    return null; // 预留：正式版可据此生成后续跟进提案。
  }
}
