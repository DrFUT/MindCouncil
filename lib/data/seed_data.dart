import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/proposal.dart';

/// 初始种子数据。
///
/// 所有内容为本地模拟：提案来源均标注「模拟」，明确不连接天气、日历、
/// 账单、票务等任何外部服务。议员名单可被用户修改，并非写死的系统结构。
class SeedData {
  static List<CouncilMember> members() => <CouncilMember>[
    CouncilMember(
      id: 'core',
      name: '零',
      role: '主脑核心 · 议长',
      domains: <String>['议题拆解', '议程编排', '分歧归纳'],
      personality: '平和、聪明，像一团安静的光。很少第一个表态，习惯先把问题重新描述一遍，让争论回到同一件事上。',
      thinkingBias: '先界定问题，再比较方案；不把共识当成正确，也不把分歧当成失败。',
      currentStatus: '待机 · 编排议程',
      artId: 'core',
      isCore: true,
      memorySummary: '本地模拟记忆：你偏好先看分歧，再看建议；不喜欢被替你做决定。',
      historyQuotes: <String>['「在回答之前，先确认我们问的是同一个问题。」', '「多数意见是记录，不是事实。」'],
    ),
    CouncilMember(
      id: 'finance',
      name: '衡',
      role: '财政议员',
      domains: <String>['预算', '消费', '账单', '财务规划'],
      personality: '谨慎、理性，几何晶体般棱角分明。对含糊的数字极不宽容，常说「先给区间」。不反对花钱，只反对不知道为什么花。',
      thinkingBias: '总成本优先于单价；把一次性支出折算到使用周期里比较。',
      currentStatus: '待机 · 复核成本口径',
      artId: 'finance',
      memorySummary: '本地模拟记忆：曾多次提醒把初期成本与长期维护分开计算。',
      historyQuotes: <String>['「没有预算上限的比较，只是聊天。」', '「便宜不等于省，贵也不等于浪费，要看用多久。」'],
    ),
    CouncilMember(
      id: 'strategy',
      name: '辰',
      role: '战略议员',
      domains: <String>['长期目标', '规划', '发展方向'],
      personality: '冷静、深远，像一颗缓慢自转的星体。总把问题放到半年、三年之后再看，偶尔因此显得不够关心眼前的麻烦。',
      thinkingBias: '以长期收益与可逆转性为先；优先保留未来选择权。',
      currentStatus: '待机 · 推演长期影响',
      artId: 'strategy',
      memorySummary: '本地模拟记忆：倾向把「可逆决定」和「难回头决定」分开处理。',
      historyQuotes: <String>['「这个决定三年后还成立吗？」', '「能撤回的选择，不必开三次会。」'],
    ),
    CouncilMember(
      id: 'life',
      name: '绒',
      role: '生活议员',
      domains: <String>['日常体验', '生活偏好', '可持续节奏'],
      personality: '温和、活泼，轮廓总是软软的。关心方案在真实一天里是什么感觉：会不会累、会不会烦、愿不愿意一直用下去。',
      thinkingBias: '可执行性与主观体验优先；反对把人当成能满负荷运转的机器。',
      currentStatus: '待机 · 观察日常负担',
      artId: 'life',
      memorySummary: '本地模拟记忆：多次主张给计划留出缓冲，避免「断一次就全放弃」。',
      historyQuotes: <String>['「参数表不会写背着他走二十分钟有多烦。」', '「能坚持六成的计划，胜过满档三天的计划。」'],
    ),
    CouncilMember(
      id: 'tech',
      name: '枢',
      role: '科技议员',
      domains: <String>['设备', '软件', '技术研究'],
      personality: '好奇、敏捷，身体里像有电流在跑。喜欢把笼统的说法拆成可测量的维度，也容易一头扎进细节忘记预算。',
      thinkingBias: '先区分可测量指标与营销表述；对未经验证的参数保持怀疑。',
      currentStatus: '待机 · 比对技术维度',
      artId: 'tech',
      memorySummary: '本地模拟记忆：习惯要求给出候选清单，而不是直接给结论。',
      historyQuotes: <String>['「宣传的主频不是体验，散热和屏幕才是。」', '「先列两三个候选，再谈哪个更好。」'],
    ),
    CouncilMember(
      id: 'inspector',
      name: '棱',
      role: '监察议员',
      domains: <String>['风险', '质疑', '逻辑漏洞'],
      personality: '严谨、挑剔，形状天生不对称，一只眼总盯着论证的缺口。不为了反对而反对，但绝不因为大家同意就放过没证据的部分。',
      thinkingBias: '区分已知、假设与预测；优先指出信息缺口与口径错误。',
      currentStatus: '待机 · 标记不确定项',
      artId: 'inspector',
      memorySummary: '本地模拟记忆：反复强调模拟数据不能当作现实依据。',
      historyQuotes: <String>['「这句结论的证据在哪里？」', '「把假设写成事实，是最常见的漏洞。」'],
    ),
    CouncilMember(
      id: 'social',
      name: '双',
      role: '社交议员',
      domains: <String>['人际关系', '沟通策略', '协作成本'],
      personality: '敏锐，两瓣身体一瓣听内容、一瓣听情绪。擅长发现「谁会被这个决定影响」，也擅长把冷冰冰的方案翻译成别人能接受的说法。',
      thinkingBias: '把受影响的人、协作成本与承诺机制纳入判断。',
      currentStatus: '待机 · 梳理相关人',
      artId: 'social',
      memorySummary: '本地模拟记忆：常提醒把「自己决定」与「需要配合的人」分开。',
      historyQuotes: <String>['「这个方案需要谁配合？他愿意吗？」', '「说清楚，比说服更容易。」'],
    ),
  ];

  static List<Expert> experts() => <Expert>[
    Expert(
      id: 'exp_device',
      name: '消费电子顾问',
      field: '参数核查 · 保修与残值',
      reason: '涉及设备选型时被邀请，负责把可核查项与推测项分开。',
      relatedTopics: <String>['电脑', '手机', '设备', '购买', '数码'],
    ),
    Expert(
      id: 'exp_study',
      name: '学习方法顾问',
      field: '目标拆分 · 输出训练',
      reason: '涉及学习与技能计划时被邀请，负责区分输入训练与输出训练。',
      relatedTopics: <String>['学习', '英语', '备考', '复习', '课程'],
    ),
    Expert(
      id: 'exp_travel',
      name: '旅行与城市顾问',
      field: '行程强度 · 交通结构',
      reason: '涉及出行决策时被邀请，负责把「想去哪」拆成可比较的约束。',
      relatedTopics: <String>['旅行', '度假', '出行', '假期'],
    ),
  ];

  static List<Committee> committees() => <Committee>[
    Committee(
      id: 'com_purchase',
      name: '采购委员会',
      purpose: '设备与大宗消费：预算上限、总持有成本、保修与残值。',
      memberIds: <String>['finance', 'tech', 'inspector'],
      expertIds: <String>['exp_device'],
      createdAt: DateTime.now().subtract(const Duration(days: 12)),
    ),
    Committee(
      id: 'com_study',
      name: '学习委员会',
      purpose: '学习规划：目标验收、节奏缓冲、输入与输出配比。',
      memberIds: <String>['strategy', 'life', 'tech'],
      expertIds: <String>['exp_study'],
      createdAt: DateTime.now().subtract(const Duration(days: 9)),
    ),
    Committee(
      id: 'com_life',
      name: '生活规划委员会',
      purpose: '生活决策：预算、体力、同行者与日常节奏的平衡。',
      memberIds: <String>['life', 'finance', 'social'],
      expertIds: <String>['exp_travel'],
      createdAt: DateTime.now().subtract(const Duration(days: 6)),
    ),
  ];

  static List<Proposal> proposals() {
    final now = DateTime.now();
    return <Proposal>[
      Proposal(
        id: 'prop_1',
        title: '本月设备类支出接近自设阈值，建议延迟非必要采购',
        source: '财政议员 · 定期巡查（模拟）',
        memberIds: <String>['finance', 'inspector'],
        reason: '基于本地模拟支出记录，设备类支出已接近示例阈值。注意：本原型未连接任何账单或银行数据，这是演示用的模拟记录。',
        confidence: 0.72,
        suggestedAction: '在下一次采购议题中先写入预算上限，再比较候选。',
        createdAt: now.subtract(const Duration(hours: 5)),
        status: ProposalStatus.pending,
      ),
      Proposal(
        id: 'prop_2',
        title: '把口语练习拆成每天 15 分钟的可完成单元',
        source: '学习委员会 · 周期复盘（模拟）',
        memberIds: <String>['life', 'strategy'],
        reason: '模拟复盘认为「整块时间」的完成率偏低，建议降低单次门槛。未读取你的日历或作息，时间估算为假设。',
        confidence: 0.65,
        suggestedAction: '发起一场学习规划议题，确认可用时间下限。',
        createdAt: now.subtract(const Duration(days: 1, hours: 3)),
        status: ProposalStatus.pending,
      ),
      Proposal(
        id: 'prop_3',
        title: '下月出行先设预算上限，再选目的地',
        source: '战略议员 · 事件触发（模拟）',
        memberIds: <String>['strategy', 'finance', 'inspector'],
        reason: '模拟事件：你在示例中提到过出行意向。本原型没有连接天气、票务或日历，事件本身也是模拟数据。',
        confidence: 0.81,
        suggestedAction: '进入讨论：用「约束 → 方向 → 城市」的顺序收敛。',
        createdAt: now.subtract(const Duration(days: 2)),
        status: ProposalStatus.discussing,
        sessionId: null,
      ),
      Proposal(
        id: 'prop_4',
        title: '建立每周一次的账单核对习惯',
        source: '财政议员 · 定期巡查（模拟）',
        memberIds: <String>['finance'],
        reason: '模拟复盘建议用固定节奏降低遗漏风险。',
        confidence: 0.88,
        suggestedAction: '由你自行决定是否设置提醒；系统不会代你创建提醒或读取账单。',
        createdAt: now.subtract(const Duration(days: 5)),
        status: ProposalStatus.adopted,
        note: '用户已认可该建议（仅代表认可，不代表系统已执行任何现实操作）。',
      ),
      Proposal(
        id: 'prop_5',
        title: '更换主力设备前，先评估保修与二手残值',
        source: '采购委员会（模拟）',
        memberIds: <String>['finance', 'tech', 'inspector'],
        reason: '缺少真实价格与保修数据，委员会建议暂缓形成结论。',
        confidence: 0.58,
        suggestedAction: '补齐候选型号清单后再议。',
        createdAt: now.subtract(const Duration(days: 7)),
        status: ProposalStatus.deferred,
      ),
    ];
  }
}
