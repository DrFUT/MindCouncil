import 'package:mind_council/models/speech.dart';

/// 一条脚本发言：绑定到议员 id、立场与内容，可指向被质疑的对象。
class ScriptLine {
  const ScriptLine(
    this.memberId,
    this.stance,
    this.content, {
    this.targetName,
    this.isExpert = false,
    this.expertName,
    this.expertRole,
  });

  final String memberId;
  final SpeechStance stance;
  final String content;
  final String? targetName;
  final bool isExpert;
  final String? expertName;
  final String? expertRole;
}

/// 一个完整的模拟议题脚本。
class IssueScript {
  const IssueScript({
    required this.key,
    required this.title,
    required this.question,
    required this.category,
    required this.agendaTitles,
    required this.agendaNotes,
    required this.opening,
    required this.crossExam,
    required this.followUp,
    required this.chairSummary,
    required this.dissentNotes,
    required this.recommendation,
    required this.preferredMemberIds,
    required this.keywords,
    this.expertId,
    this.committeeName,
  });

  final String key;
  final String title;
  final String question;
  final String category;
  final List<String> agendaTitles;
  final List<String> agendaNotes;
  final List<ScriptLine> opening;
  final List<ScriptLine> crossExam;
  final List<ScriptLine> followUp;
  final String chairSummary;
  final List<String> dissentNotes;
  final String recommendation;
  final List<String> preferredMemberIds;
  final List<String> keywords;
  final String? expertId;
  final String? committeeName;
}

/// 三个完整案例：购买设备类、学习规划类、生活决策类。
/// 内容按议员职责撰写，立场互相制衡，质疑有明确对象，且始终保留少数意见。
class MockScripts {
  static const String purchase = 'purchase';
  static const String study = 'study';
  static const String life = 'life';
  static const String generic = 'generic';

  static final Map<String, IssueScript> all = <String, IssueScript>{
    purchase: _purchase,
    study: _study,
    life: _life,
  };

  static String classify(String question) {
    final q = question.toLowerCase();
    bool hit(List<String> words) => words.any((w) => q.contains(w));
    // 强特征词优先：避免「去哪里旅行，但预算还没定」被「预算」误判成购买议题。
    if (hit(_lifeStrong)) return life;
    if (hit(_studyStrong)) return study;
    if (hit(_purchaseStrong)) return purchase;
    if (hit(_studyWords)) return study;
    if (hit(_lifeWords)) return life;
    if (hit(_purchaseWords)) return purchase;
    return generic;
  }

  static const List<String> _lifeStrong = <String>[
    '旅行', '旅游', '去哪', '度假', '出行', '搬家', '作息', '去哪里'
  ];
  static const List<String> _studyStrong = <String>[
    '学习', '英语', '口语', '备考', '复习', '课程', '考试', '考研', '背单词'
  ];
  static const List<String> _purchaseStrong = <String>[
    '电脑', '手机', '设备', '购买', '买', '相机', '数码', '笔记本', '采购', '换机'
  ];

  static const List<String> _purchaseWords = <String>[
    '电脑',
    '手机',
    '设备',
    '购买',
    '买',
    '消费',
    '预算',
    '价格',
    '笔记本',
    '相机',
    '数码',
    '性价比',
    '账单',
    '支出',
    '换机',
    '下单',
    '采购',
  ];
  static const List<String> _studyWords = <String>[
    '学习',
    '计划',
    '英语',
    '口语',
    '备考',
    '复习',
    '课程',
    '考试',
    '读书',
    '技能',
    '时间管理',
    '考研',
    '背单词',
    '练',
  ];
  static const List<String> _lifeWords = <String>[
    '旅行',
    '旅游',
    '去哪',
    '度假',
    '生活',
    '搬家',
    '作息',
    '健康',
    '假期',
    '周末',
    '饮食',
    '休息',
    '去哪里',
    '出行',
  ];

  static IssueScript forQuestion(String question, List<String> memberIds) {
    final key = classify(question);
    if (key != generic) return all[key]!;
    return buildGeneric(question, memberIds);
  }

  /// 通用流程：用户输入任意议题时，仍可完整体验一次议事。
  /// 内容基于各议员固定的思维倾向 + 议题关键词生成，不是随机拼接无意义文本；
  /// 同时坦白说明「没有外部数据」，避免伪装成真实调研。
  static IssueScript buildGeneric(String question, List<String> memberIds) {
    final topic = question.trim().isEmpty ? '这个议题' : question.trim();
    final short = topic.length > 24 ? '${topic.substring(0, 24)}…' : topic;
    final opening = <ScriptLine>[];
    final templates = <String, List<dynamic>>{
      'strategy': <dynamic>[
        SpeechStance.support,
        '先把「$short」放到更长的时间尺度里看：它会影响未来几个月的安排吗？如果是可逆的小决定，不必反复权衡；如果难回头，建议先写下验收标准再行动。',
      ],
      'finance': <dynamic>[
        SpeechStance.oppose,
        '目前缺少可比较的约束：预算、时间或资源上限都没有给出。建议先把「$short」折算成可量化的投入，再谈哪个方案更好。没有上限的比较无法落到决定。',
      ],
      'life': <dynamic>[
        SpeechStance.neutral,
        '关心它在真实一天里是什么感觉：执行「$short」会不会占用休息、会不会三天后就烦了。可持续比最优更重要，请给计划留出缓冲。',
      ],
      'tech': <dynamic>[
        SpeechStance.supplement,
        '建议把「$short」拆成可核查的维度与不可核查的说法。工具、参数、流程可以比；感受类断言需要单独标注为假设，不要混在一起。',
      ],
      'inspector': <dynamic>[
        SpeechStance.question,
        '提醒：本原型没有连接任何外部数据，关于「$short」的所有现状描述都来自题面本身。请区分已知信息、假设与预测，不要把推测写成结论。',
      ],
      'social': <dynamic>[
        SpeechStance.supplement,
        '还需要确认「$short」会牵涉到谁：是否需要别人配合、会不会影响已有承诺。把相关人和沟通成本写进方案，比只优化方案本身更稳。',
      ],
      'core': <dynamic>[
        SpeechStance.summary,
        '先把「$short」重新描述成一个可以回答的问题：目标是什么、约束是什么、什么情况下算完成。',
      ],
    };
    for (final id in memberIds) {
      final t = templates[id];
      if (t == null) continue;
      opening.add(ScriptLine(id, t[0] as SpeechStance, t[1] as String));
    }
    if (opening.isEmpty) {
      opening.add(
        const ScriptLine(
          'core',
          SpeechStance.summary,
          '当前没有可用的常设议员参与，建议先在「议员」页恢复至少一位议员，再重新发起议题。',
        ),
      );
    }

    final crossExam = <ScriptLine>[
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '以上发言大多基于题面推断，缺少可核查依据。请明确哪些是事实、哪些只是议员的倾向。',
        targetName: '全体议员',
      ),
      ScriptLine(
        'finance',
        SpeechStance.question,
        '如果按最坏情况估算投入，这个建议还成立吗？请给出可承受的上限，而不是理想值。',
        targetName: '战略议员',
      ),
      ScriptLine(
        'life',
        SpeechStance.oppose,
        '把方案排得太满会让「$short」在第一周中断后就整个作废。建议允许只完成一部分也算完成。',
        targetName: '战略议员',
      ),
    ].where((l) => memberIds.contains(l.memberId)).toList();

    return IssueScript(
      key: generic,
      title: topic,
      question: topic,
      category: '自定义议题',
      agendaTitles: <String>[
        '界定问题与验收标准',
        '列出约束与可用资源',
        '比较候选方向并标记信息缺口',
        '形成条件式建议并保留分歧',
      ],
      agendaNotes: <String>[
        '先把「$short」改写成可回答的问题',
        '预算、时间、精力与他人配合',
        '区分已知信息与假设',
        '议长只归纳，用户裁定',
      ],
      opening: opening,
      crossExam: crossExam,
      followUp: <ScriptLine>[
        ScriptLine(
          'inspector',
          SpeechStance.question,
          '再次强调：这是本地脚本生成的模拟议事，没有调用任何模型、网络或外部服务，结论不能当作现实调研结果。',
        ),
        ScriptLine(
          'core',
          SpeechStance.summary,
          '若信息仍不足，建议把议题拆小后重新提交，而不是在缺数据的情况下强行选一个答案。',
        ),
      ],
      chairSummary:
          '议长归纳：议员对「$short」在目标口径、资源上限与可执行性上给出了不同视角，但未形成一致结论；也没有取得题面之外的任何事实。本次只输出条件式建议与待核查清单，不输出确定答案。以上为模拟议事纪要。',
      dissentNotes: <String>[
        '监察议员保留意见：缺少外部数据，任何确定性结论都不成立。',
        '生活议员保留意见：过于紧凑的方案可能损害长期坚持。',
        '财政议员保留意见：未给出资源上限前，不建议采纳具体行动。',
      ],
      recommendation:
          '建议先把「$short」写成一句带约束的问题（目标 / 上限 / 验收标准），补齐最关键的 1–2 项信息后再决定；在信息不足时，优先选择可撤回的小步尝试。这只是议事建议，最终由你裁定，系统不会执行任何现实操作。',
      preferredMemberIds: memberIds,
      keywords: _purchaseWords,
    );
  }

  static const IssueScript _purchase = IssueScript(
    key: purchase,
    title: '我应该购买哪台电脑？',
    question: '我应该购买哪台电脑？主要用来写代码和日常办公，偶尔带出门。',
    category: '购买设备类',
    agendaTitles: <String>[
      '明确使用场景与预算上限',
      '比较候选方案的总持有成本',
      '评估保修、残值与便携体验',
      '形成建议并保留分歧',
    ],
    agendaNotes: <String>[
      '没有上限的比较无法落到决定',
      '按 3 年折算，而不是只看标价',
      '把假设与已知分开标注',
      '议长只归纳，最终由用户裁定',
    ],
    preferredMemberIds: <String>[
      'finance',
      'tech',
      'strategy',
      'life',
      'inspector',
      'social',
    ],
    keywords: _purchaseWords,
    expertId: 'exp_device',
    committeeName: '采购委员会',
    opening: <ScriptLine>[
      ScriptLine(
        'finance',
        SpeechStance.oppose,
        '反对现在就谈型号。题面只给了用途，没有预算区间和使用年限。按 3 年折旧，高价机型的月均成本可能反而更低，但初期现金压力更大；请先把上限写进议题。',
      ),
      ScriptLine(
        'strategy',
        SpeechStance.support,
        '支持先定标准。把「写代码 / 办公 / 偶尔带出门」和三年内的使用目标写清楚，避免为一年只用两次的场景长期背着多余性能。长期适配优先于参数峰值。',
      ),
      ScriptLine(
        'tech',
        SpeechStance.supplement,
        '技术维度需要区分：内存与散热决定持续负载表现，接口与屏幕决定日常体验，宣传主频反而最不重要。建议先列 2–3 个候选型号，再逐项比对。',
      ),
      ScriptLine(
        'life',
        SpeechStance.neutral,
        '别漏掉每天要面对的部分：重量、风扇噪音、充电方式。参数表不会写「背着走二十分钟会不会烦」，但这决定你实际上会不会用它。',
      ),
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '以上分析都缺一块：保修条款、维修周期与二手残值。如果「性价比」只算购买价，口径就是错的；另外目前没有任何真实价格数据。',
      ),
      ScriptLine(
        'social',
        SpeechStance.supplement,
        '如果主要用于和同事协作，还要确认软件生态与文件兼容。买完之后每次开会都在传文件，是一种没人写进预算的成本。',
      ),
    ],
    crossExam: <ScriptLine>[
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '财政议员的 3 年折旧没有计入电池衰减与意外维修，请说明这个口径排除了什么。',
        targetName: '财政议员',
      ),
      ScriptLine(
        'finance',
        SpeechStance.question,
        '科技议员建议列候选，但没给价格带。没有价格带的候选清单无法与预算对齐，比较会停留在参数层面。',
        targetName: '科技议员',
      ),
      ScriptLine(
        'life',
        SpeechStance.oppose,
        '反对把体验当成短期偏好。一天用八小时的设备，手感和噪音是长期成本；「长期目标」不应该等于「长期忍耐」。',
        targetName: '战略议员',
      ),
      ScriptLine(
        'tech',
        SpeechStance.question,
        '监察议员提到残值，但残值依赖品牌与发售周期，属于预测而不是已知数据，建议在结论里单独标注为不确定项。',
        targetName: '监察议员',
      ),
    ],
    followUp: <ScriptLine>[
      ScriptLine(
        'exp_device',
        SpeechStance.supplement,
        '补充三项可核查信息：同系列上一代机型的常见故障点、官方保修是否覆盖电池、以及官方翻新或教育优惠渠道。这些是待查证项，不是采购结论。',
        isExpert: true,
        expertName: '消费电子顾问',
        expertRole: '临时专家 · 参数核查',
      ),
      ScriptLine(
        'finance',
        SpeechStance.support,
        '若议会同意，把候选收敛为三条硬约束：预算内、至少 3 年保修、重量低于 1.5kg；具体型号留给用户自己选。',
      ),
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '最后提醒：本议题没有接入任何真实价格、库存或评测数据，因此「哪台更划算」只能是模拟推演，不能作为购买依据。',
      ),
    ],
    chairSummary: '议长归纳：议会未形成一致结论。共识是先把使用场景、预算上限与三年总持有成本写成硬约束，再比较候选；分歧在于生活议员与战略议员对「体验是否属于长期成本」权重不同，监察议员认为现有信息不足以支持任何具体型号推荐。因此本次输出条件式建议，不输出单一机型结论。以上为模拟议事纪要。',
    dissentNotes: <String>[
      '生活议员保留意见：只按成本与参数筛选，可能选出用户并不愿意每天使用的设备。',
      '监察议员保留意见：缺少真实价格、保修与残值数据，不应给出「某型号更划算」的结论。',
      '科技议员保留意见：未拿到候选型号清单，散热与接口对比无法完成。',
    ],
    recommendation: '建议先补齐三项信息（预算上限、主要使用场景、2–3 个候选型号），再以「三年总持有成本 + 便携体验 + 保修」三条标准比较；信息补齐前不建议立即下单。此建议仅供参考，最终由你决定，系统不会代为购买或付款。',
  );

  static const IssueScript _study = IssueScript(
    key: study,
    title: '如何安排下个月的学习计划？',
    question: '如何安排下个月的学习计划？想提高英语口语，但工作日时间不固定。',
    category: '学习规划类',
    agendaTitles: <String>[
      '明确目标与可投入时间下限',
      '拆分输入与输出训练',
      '处理执行风险与缓冲',
      '形成建议并保留分歧',
    ],
    agendaNotes: <String>[
      '用可验证目标替代「多学点」',
      '口语是输出技能，不能只靠复习',
      '按最忙的一周排，不按理想周排',
      '议长只归纳，最终由用户裁定',
    ],
    preferredMemberIds: <String>[
      'strategy',
      'life',
      'tech',
      'inspector',
      'social',
      'finance',
    ],
    keywords: _studyWords,
    expertId: 'exp_study',
    committeeName: '学习委员会',
    opening: <ScriptLine>[
      ScriptLine(
        'strategy',
        SpeechStance.support,
        '先把「下个月」转成可验证目标：例如每周三次、每次 45 分钟，月底一次自测。没有验收标准，计划无法判断是否完成，也无法调整。',
      ),
      ScriptLine(
        'life',
        SpeechStance.oppose,
        '反对把日程排满。工作日时间不固定，至少留两天缓冲，否则第一周中断之后整月计划就会崩。可执行性比覆盖率重要。',
      ),
      ScriptLine(
        'tech',
        SpeechStance.supplement,
        '口语需要输出训练，不只是背单词。工具层面一个表格或间隔重复应用就够，不必先花两天挑软件；重点是每周至少两次开口。',
      ),
      ScriptLine(
        'finance',
        SpeechStance.neutral,
        '学习计划也有成本：付费课程与资料要设上限。若已有免费材料足够，优先复用，不新增订阅；这项不影响学习质量。',
      ),
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '质疑「每天一小时」这类默认假设：通勤、加班、突发安排都没有计入。请给可用时间的下限，而不是理想值；本模拟也没有读取你的日历。',
      ),
      ScriptLine(
        'social',
        SpeechStance.supplement,
        '口语最终是与人说话。建议加入真人对话或语伴：既能练输出，也用一个轻承诺提高坚持率；独自练输入很难迁移到开口。',
      ),
    ],
    crossExam: <ScriptLine>[
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '「留两天缓冲」的依据是什么？如果每月有固定加班周，缓冲应该按周分布，而不是堆在月末。',
        targetName: '生活议员',
      ),
      ScriptLine(
        'life',
        SpeechStance.oppose,
        '月底自测对一部分人是压力源，反而降低持续率。建议把自测设为可选，不用它当唯一验收方式。',
        targetName: '战略议员',
      ),
      ScriptLine(
        'strategy',
        SpeechStance.question,
        '间隔重复适合记忆类内容，但口语是输出技能。只按复习节奏安排，会不会把目标悄悄换成「背了更多单词」？',
        targetName: '科技议员',
      ),
      ScriptLine(
        'social',
        SpeechStance.question,
        '语伴未必免费，但也未必付费。请区分「成本」与「价格」：时间投入同样要计入预算。',
        targetName: '财政议员',
      ),
    ],
    followUp: <ScriptLine>[
      ScriptLine(
        'exp_study',
        SpeechStance.supplement,
        '可核查建议：把目标拆成输入（听 / 读）与输出（说 / 写）两条线，输出线每周至少两次；用一次录音做基线，月底对比，比主观感觉更可靠。',
        isExpert: true,
        expertName: '学习方法顾问',
        expertRole: '临时专家 · 目标拆分',
      ),
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '再次提醒：本模拟没有读取你的日历、作息或课程记录，所有时间估算都是假设，不应据此排具体日程。',
      ),
      ScriptLine(
        'life',
        SpeechStance.oppose,
        '保留意见：计划应允许「只完成六成也算完成」，否则一次中断就可能导致整月放弃。',
      ),
    ],
    chairSummary: '议长归纳：多数议员同意「先定可验证目标 + 留缓冲」，但在自测是否强制、输出训练占比以及缓冲如何分布上没有达成一致。因此议长建议给出可裁剪的周计划骨架，不给出精确到小时的日程，也不假装掌握你的真实可用时间。以上为模拟议事纪要。',
    dissentNotes: <String>[
      '生活议员保留意见：强制自测与满档日程会损害长期坚持。',
      '战略议员保留意见：若不设验收标准，无法判断是否达成目标。',
      '监察议员保留意见：未接入真实日历，时间估算不可靠。',
    ],
    recommendation: '建议采用「每周 3 次主学习 + 2 次输出练习 + 2 天缓冲」的骨架，目标设为月底一次自我对比（录音或简短自测，可选），并在确认缺口前把付费资料预算设为 0。可按实际忙碌程度裁剪。最终由你决定，系统不会替你安排日程、设置提醒或发送消息。',
  );

  static const IssueScript _life = IssueScript(
    key: life,
    title: '我应该去哪里旅行？',
    question: '我应该去哪里旅行？想找个不太累的地方，但预算还没定。',
    category: '生活决策类',
    agendaTitles: <String>[
      '明确时间、预算与体力约束',
      '比较三类目的地方向',
      '评估风险与同行者偏好',
      '形成建议并保留分歧',
    ],
    agendaNotes: <String>[
      '预算未定之前不谈具体城市',
      '先选方向，再选城市',
      '风险提示要落成可执行动作',
      '议长只归纳，最终由用户裁定',
    ],
    preferredMemberIds: <String>[
      'life',
      'finance',
      'strategy',
      'inspector',
      'social',
      'tech',
    ],
    keywords: _lifeWords,
    expertId: 'exp_travel',
    committeeName: '生活规划委员会',
    opening: <ScriptLine>[
      ScriptLine(
        'life',
        SpeechStance.support,
        '先问体验偏好：这趟是想休息，还是想密集游览？「不太累」需要转成每天移动距离与景点数量，否则每个目的地都能被说成轻松。',
      ),
      ScriptLine(
        'finance',
        SpeechStance.oppose,
        '反对在预算未定的情况下比较目的地。建议先锁定总预算与交通占比上限，再谈方向；不然讨论会一路往更贵的地方滑。',
      ),
      ScriptLine(
        'strategy',
        SpeechStance.support,
        '把这次旅行放进更长节奏：如果下季度安排紧张，近程、低规划成本的目的地更稳，决策可逆性也更高。',
      ),
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '提醒信息缺口：本原型未连接天气、假期安排或票务数据。任何「这个季节适合去」的判断都没有真实依据，必须标为假设。',
      ),
      ScriptLine(
        'social',
        SpeechStance.supplement,
        '若与人同行，需要把同行者的体力与偏好纳入；单人更自由，但安全冗余更低。先确认「和谁去」，再谈「去哪里」。',
      ),
      ScriptLine(
        'tech',
        SpeechStance.neutral,
        '可以准备离线地图与一张简单行程表，但别让工具变成任务清单。行程工具是辅助，不是这趟旅行的目标。',
      ),
    ],
    crossExam: <ScriptLine>[
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '「想休息」是主观偏好，如何转成可比较标准？建议用每日移动距离、换住宿次数与必须预约的项目数量。',
        targetName: '生活议员',
      ),
      ScriptLine(
        'finance',
        SpeechStance.question,
        '近程不等于便宜：节假日的近程住宿溢价可能高于远程交通。请把「距离」与「价格」分开评估。',
        targetName: '战略议员',
      ),
      ScriptLine(
        'life',
        SpeechStance.oppose,
        '预算是约束，不是目标。最低价方案很可能让整趟变成赶路，与「不太累」直接冲突。',
        targetName: '财政议员',
      ),
      ScriptLine(
        'social',
        SpeechStance.question,
        '风险提示需要落成可执行动作，例如备份证件、把行程告知一个人，而不是笼统说「注意安全」。',
        targetName: '监察议员',
      ),
    ],
    followUp: <ScriptLine>[
      ScriptLine(
        'exp_travel',
        SpeechStance.supplement,
        '可核查项：目的地当季公共假期、往返交通总时长、每日步行强度。这些都需要真实数据，本模拟无法提供，请用户自行查证。',
        isExpert: true,
        expertName: '旅行与城市顾问',
        expertRole: '临时专家 · 行程强度',
      ),
      ScriptLine(
        'strategy',
        SpeechStance.support,
        '建议采用「先定约束 → 再定方向 → 最后定城市」三步；城市层面留给用户自行选择，议会不越权替你指定。',
      ),
      ScriptLine(
        'inspector',
        SpeechStance.question,
        '保留意见：缺少真实天气、票务与假期数据，任何具体城市推荐都不成立，结论只能是筛选框架。',
      ),
    ],
    chairSummary: '议长归纳：议会同意决策顺序（约束 → 方向 → 城市），但在「预算优先还是体验优先」上存在明确分歧，且全体承认没有外部数据。因此本次不推荐具体目的地，只输出筛选框架与待核查清单，并完整保留少数意见。以上为模拟议事纪要。',
    dissentNotes: <String>[
      '生活议员保留意见：过度预算导向会让旅行失去意义。',
      '财政议员保留意见：不设上限的讨论容易失控。',
      '监察议员保留意见：无真实天气与票务数据，具体城市推荐不成立。',
    ],
    recommendation: '建议先用三项约束缩小范围：总预算上限、可用天数、希望的每日活动强度；再在「近程休整 / 中程城市 / 远程自然景观」三类中选方向，最后自行决定城市。本模拟不推荐具体目的地，也不会订票、查询天气或发送任何消息。最终由你裁定。',
  );
}
