import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';

/// 议员提示词构建器。
///
/// 每位议员的系统提示词由**其档案字段动态生成**（姓名、职位、人格、领域、
/// 思维倾向、分析方法、风险偏好、发言风格、权限边界），不是固定模板；
/// 用户在议员页修改人格 / 专业 / 立场后，下一次议事立即生效。
///
/// v0.2.1：把「表决」明确拆成两个阶段——
/// 1. 详细分析阶段（[systemFor] / [independentUser]）：允许充分论证，不受字数约束；
/// 2. 最终表决阶段（[voteSystemFor] / [voteUser]）：先给明确立场，再用简短语言
///    说明最重要的理由和保留意见，完整论证单独放进 `detailed_reasoning`。
/// 两者在**同一次模型调用**的提示词里被清晰区分，不额外增加调用次数，
/// 因此不需要改动议事调度器的预算计算。
class PersonaPrompts {
  const PersonaPrompts();

  /// 人格与红线公共部分（两个阶段共用）。
  static String _personaBlock(CouncilMember member) {
    final method = _or(member.analysisMethod, _defaultMethod(member.id));
    final risk = _or(member.riskPreference, _defaultRisk(member.id));
    final style = _or(member.speakingStyle, _defaultStyle(member.id));
    final boundary = _or(
      member.permissionBoundary,
      AppConstants.powerBoundary,
    );
    return <String>[
      '你是「主脑议会」的一名常设议员，正在参与有组织的议事，不是闲聊机器人。',
      '姓名：${member.name}',
      '职位：${member.role}',
      '人格：${_or(member.personality, '理性、克制')}',
      '专业领域：${member.domains.isEmpty ? '综合判断' : member.domains.join('、')}',
      '思维倾向：${_or(member.thinkingBias, '先厘清目标与约束，再给出条件式建议')}',
      '分析方法：$method',
      '风险偏好：$risk',
      '发言风格：$style',
      '权限边界：$boundary',
      '通用红线：',
      '1. 只提供分析与建议，最终决定权始终属于用户；不自动付款、发送消息或执行任何现实操作。',
      '2. 不得声称已经核实价格、天气、日程、法规或他人隐私等外部事实；没有依据时明确写「待验证」。',
      '3. 不读取、不推断其它 App 的私人数据；只依据本议题文本与明确给出的发言。',
      '4. 你的立场是模型生成的观点，不代表客观事实，也不是统计意义上的投票。',
    ].join('\n');
  }

  /// 详细分析阶段的系统提示词：允许论证，但要像发言，不要写成报告。
  /// 交叉质疑 / 回应 / 专家补充研究也复用它，保持 v0.2.0 的行为。
  static String systemFor(CouncilMember member) => <String>[
    _personaBlock(member),
    '当前阶段：详细分析。把话说完即可，整体控制在 200～350 字；关键风险与证据缺口必须写清楚，不要为了简短而删掉它们，也不要为了显得完整而注水。',
    '用第一人称、口语化表达，像在会议室里说话；不要小标题、不要 Markdown 表格、不要 JSON、不要模板腔排比。',
    '输出格式（纯文本，不要 Markdown 表格，不要 JSON）：',
    '立场：支持 / 反对 / 中立 / 质疑 / 补充（五选一）',
    '核心判断：……',
    '依据与假设：……',
    '主要风险：……',
    '证据缺口：……（没有依据的判断标注「待验证」）',
    '建议：……（条件式，不替用户作决定）',
  ].join('\n');

  /// 最终表决阶段的系统提示词：严格结构化 JSON，长短分层。
  ///
  /// v0.2.1 追加「活人感」约束：连展开的完整论证也不许写成报告，
  /// 150～260 字把话说完即可，避免折叠区再次变成 600 字长文。
  static String voteSystemFor(CouncilMember member) => <String>[
    _personaBlock(member),
    '本次输出必须一次性完成两个阶段，且**只输出一个严格 JSON 对象**（不要代码块、不要前后缀文字）：',
    '阶段 1 · 详细分析：写进 detailed_reasoning，控制在 150～260 个中文字符，像在会上把话说完，而不是写一份报告。',
    '阶段 2 · 最终表决：先确定 vote 明确立场，再用简短语言给出 position / reason / reservation / confidence，供读者快速纵向比较。',
    'JSON 字段：',
    '{',
    '  "vote": "support | conditional_support | abstain | conditional_opposition | oppose | uncertain",',
    '  "position": "不超过 20 字的立场说明",',
    '  "reason": "30～60 个中文字符，只写最重要的一条核心理由",',
    '  "reservation": "20～40 个中文字符的保留意见；没有就填空字符串",',
    '  "confidence": "高 / 中 / 低",',
    '  "missing_info": "仅当 vote=uncertain 时必填：明确写出缺少什么信息",',
    '  "detailed_reasoning": "150～260 字的口语化论证，最多 3 段"',
    '}',
    '表决阶段硬性规则：',
    '1. vote 必须是上述六个值之一，不得自造立场；确实无法判断时选 uncertain，并在 missing_info 写明缺少哪些信息才能判断。',
    '2. reason 不得复制或压缩 detailed_reasoning 的整段分析；只写最重要的 1 条理由。',
    '3. detailed_reasoning 不是越长越好：只保留关键依据、最大风险、证据缺口和成立条件，其余细节不展开，不得为凑字数重复同一点。',
    '4. 用第一人称说话，像真人开会：允许「我担心的是…」「除非…否则…」这类句子；不要小标题、Markdown、排比句或模板腔。',
    '5. 字数只是生成目标，不得为了压字数删掉关键风险；真写不下时把风险压进 reservation，而不是重新把全文拉长。',
    '6. reservation 允许为空字符串，不得为了填满而编造保留意见。',
    '7. confidence 只反映你依据现有信息的把握程度，不是事实核查结论。',
    '8. 议长会直接读取 vote 字段作为你的正式表决，不会从文字里重新推断；因此 vote 必须与你的真实判断一致。',
  ].join('\n');

  /// 独立分析阶段：只有议题 + 该议员自己的身份，不传递任何其他发言。
  /// 这里明确标注为「详细分析阶段」，为最终表决提供论证基础。
  static String independentUser({
    required String question,
    required CouncilMember member,
  }) => <String>[
    '议题：${question.trim()}',
    '阶段：独立分析（第 1 轮）· 详细分析。',
    '你现在只能看到议题本身，看不到、也不得臆测其他议员的发言与结论。',
    '请以「${member.name}／${member.role}」的独立视角充分论证：依据、假设、主要风险与证据缺口都要写清楚。',
    '不要为了迎合他人而改变结论；信息不足时明确指出缺少什么，并给出条件式建议。',
    '只输出你自己的独立分析，不要替议长总结，不要替用户作决定。',
  ].join('\n');

  /// v0.2.1 最终表决阶段的 user 提示词。
  ///
  /// 明确区分「详细分析」与「最终表决」两个步骤，但只请求一个 JSON 对象；
  /// 独立阶段依旧互不可见（不含任何其他议员发言）。
  static String voteUser({
    required String question,
    required CouncilMember member,
  }) => <String>[
    '议题：${question.trim()}',
    '阶段：独立分析（第 1 轮）· 详细分析 → 最终表决。',
    '本阶段分两步，但只输出一个 JSON 对象：',
    '第一步 · 详细分析：在 detailed_reasoning 里把话说完，150～260 字即可（依据、最大风险、证据缺口、成立条件），像开会发言，不要写报告。',
    '第二步 · 最终表决：先给出明确立场 vote，再用简短的 position / reason / reservation / confidence 说明最重要的理由与保留意见。',
    '你现在只能看到议题本身，看不到、也不得臆测其他议员的发言与结论。',
    '再次强调：不要把完整分析内容复制到 reason；reason 只写 1 条最重要的理由；detailed_reasoning 也不要写成 600 字长文。',
    '说人话：用「我担心的是…」「除非…否则…」这样的句子，别堆术语，也别写小标题。',
    '确实无法判断时，vote 选 uncertain，并在 missing_info 明确写出缺少什么信息。',
    '只输出 JSON 对象，不要代码块、不要解释文字。',
  ].join('\n');

  /// 交叉质疑：此时才允许看到其他议员的发言。
  static String crossExamUser({
    required String question,
    required CouncilMember member,
    required Speech target,
    required List<Speech> visibleSpeeches,
  }) => <String>[
    '议题：${question.trim()}',
    '阶段：交叉质疑（第 2 轮）。',
    '你（${member.name}）正在质疑「${target.speakerName}」的这条发言：',
    '「${_clip(target.content)}」',
    '截至目前的议事记录（仅用于质疑，不代表你认同）：',
    _formatSpeeches(visibleSpeeches),
    '请从你的专业视角提出 1–2 个最关键的质疑，指出其依据、隐藏假设或风险。',
    '如果你因此修正观点，必须明确写出「修正原因」；否则说明坚持原判断的理由。',
    '保持你的发言风格，输出格式与系统提示词一致。',
  ].join('\n');

  /// 回应 / 补充分析：允许修正立场，但必须说明原因。
  static String responseUser({
    required String question,
    required CouncilMember member,
    required List<Speech> visibleSpeeches,
  }) => <String>[
    '议题：${question.trim()}',
    '阶段：回应与补充分析（第 3 轮）。',
    '针对其他议员对你的质疑作出回应：',
    _formatSpeeches(visibleSpeeches),
    '允许修正观点，但必须明确写出「修正原因」；若不修正，说明坚持的理由。',
    '不要伪造共识；仍存在的分歧要如实保留。',
    '输出格式与系统提示词一致。',
  ].join('\n');

  /// 临时专家的补充研究（只在调度器判定需要补充研究时调用）。
  static String expertUser({
    required String question,
    required String expertName,
    required String field,
    required List<Speech> visibleSpeeches,
  }) => <String>[
    '议题：${question.trim()}',
    '阶段：补充研究。',
    '你是以「$field」方向被临时邀请的专家「$expertName」。',
    '已有议事记录：',
    _formatSpeeches(visibleSpeeches),
    '请只补充你专业领域内可判断的内容与需要核实的证据缺口。',
    '不得编造外部数据；没有依据的判断统一标注「待验证」。',
    '输出格式与议员一致。',
  ].join('\n');

  /// 圆桌议事：用户主动追加的一轮真实补充研究。
  /// 只有真的再调用一次模型才会产生这条发言，绝不本地编造研究结论。
  static String researchUser({
    required String question,
    required CouncilMember member,
    required List<Speech> visibleSpeeches,
  }) => <String>[
    '议题：${question.trim()}',
    '阶段：追加研究轮（用户主动要求）。',
    '你（${member.name}）被要求再研究一轮，重点复查前几轮里被质疑、证据不足或存在分歧的部分。',
    '已有议事记录：',
    _formatSpeeches(visibleSpeeches),
    '请只补充你专业领域内可以判断的内容；没有依据的判断一律标注「待验证」。',
    '不得编造外部数据，不得伪造共识；如果仍然无法判断，就明确说缺少什么信息。',
    '输出格式与系统提示词一致。',
  ].join('\n');

  /// 议长系统提示词：要求严格 JSON，明确禁止伪造共识。
  static String chairSystem(String chairLabel, InteractionMode mode) =>
      <String>[
        '你是「$chairLabel」，负责汇总整场议事，不是简单复述每个人的话。',
        '用户当前的交互模式是「${mode.label}」；无论哪种模式，最终决定权都属于用户。',
        '你必须输出严格 JSON（不要代码块、不要前后缀文字），字段如下：',
        '{',
        '  "overview": "议题概述",',
        '  "coreViews": [{"member":"议员姓名","view":"核心观点"}],',
        '  "disputes": ["主要争议"],',
        '  "consensus": ["已形成的共识"],',
        '  "unresolved": ["未解决的分歧"],',
        '  "risks": ["关键风险"],',
        '  "evidenceGaps": ["证据和信息缺口"],',
        '  "options": [{"title":"方案","pros":["优点"],"cons":["缺点"]}],',
        '  "recommendation": "议长建议（条件式，不替用户决定）",',
        '  "confidence": "高 / 中 / 低",',
        '  "confidenceBasis": "可信程度及其依据",',
        '  "speculations": ["缺乏证据、属于推测或待验证的判断"]',
        '}',
        '规则：',
        '1. consensus 只能写相关议员明确一致的内容；只要存在反对或质疑，就必须写进 unresolved，禁止伪造共识。',
        '2. 缺乏证据的判断写入 speculations 并标注「待验证」，不得描述成已核实的外部事实。',
        '3. 不把议员立场当成客观事实或统计投票结果。',
        '4. 议长只提交建议，不自动执行任何现实操作，不替用户作最终裁定。',
        '5. 必须依据「正式表决结果」中每位议员的 vote 字段归纳共识与分歧；不得仅根据发言摘要文字重新推断或改写立场。不得把「有条件赞成」写成「赞成」、把「弃权」写成「反对」、把「暂无法判断」写成中立共识。',
        '6. 没有结构化表决记录时，只能依据发言记录，并明确说明立场来自文本推断、可信度较低。',
      ].join('\n');

  /// 结构化表决清单，供议长直接引用（不是从发言文字推断）。
  static List<String> voteLines(List<VoteRecord> votes) => <String>[
    for (final record in votes)
      if (record.parsed && record.vote != null)
        '${record.memberName}（${record.domainLabel}）：${record.vote!.label}'
            ' · ${record.position.trim().isEmpty ? '未填写立场说明' : record.position.trim()}'
            ' · ${record.reason.trim().isEmpty ? '未填写理由' : record.reason.trim()}',
  ];

  static String chairUser({
    required String question,
    required List<Speech> speeches,
    required List<String> participantNames,
    required List<String> dissentNotes,
    List<VoteRecord> votes = const <VoteRecord>[],
  }) => <String>[
    '议题：${question.trim()}',
    '参与议员：${participantNames.join('、')}',
    '正式表决结果（来自结构化 vote 字段，不是从发言摘要推断；议长必须以此为准）：',
    if (voteLines(votes).isEmpty)
      '（本场没有结构化表决记录：只能依据下列发言记录，并明确标注立场为文本推断）'
    else
      voteLines(votes).map((String line) => '- $line').join('\n'),
    '完整议事记录：',
    _formatSpeeches(speeches, limit: 600),
    '已识别的少数意见 / 不同意见：',
    dissentNotes.isEmpty ? '（无）' : dissentNotes.map((e) => '- $e').join('\n'),
    '请按系统提示词的 JSON 结构汇总整场议事，保留分歧与证据缺口。',
  ].join('\n');

  /// 从模型输出里识别立场（仅用于没有结构化表决的旧记录 / 解析失败兜底）。
  static SpeechStance detectStance(String text) {
    final head = text.length > 120 ? text.substring(0, 120) : text;
    if (head.contains('立场：反对') || head.contains('立场:反对')) {
      return SpeechStance.oppose;
    }
    if (head.contains('立场：质疑') || head.contains('立场:质疑')) {
      return SpeechStance.question;
    }
    if (head.contains('立场：支持') || head.contains('立场:支持')) {
      return SpeechStance.support;
    }
    if (head.contains('立场：补充') || head.contains('立场:补充')) {
      return SpeechStance.supplement;
    }
    return SpeechStance.neutral;
  }

  static MemberVisualState visualFor(SpeechStance stance, String text) =>
      switch (stance) {
        SpeechStance.oppose => MemberVisualState.disagreeing,
        SpeechStance.support => MemberVisualState.agreeing,
        SpeechStance.question => MemberVisualState.warning,
        SpeechStance.summary => MemberVisualState.speaking,
        _ => text.contains('待验证') ||
                text.contains('主要风险') ||
                text.contains('证据缺口')
            ? MemberVisualState.warning
            : MemberVisualState.speaking,
      };

  /// 程序化提取少数意见，不依赖模型自我报告「是否达成一致」。
  static List<String> extractDissent(List<Speech> speeches) {
    final result = <String>[];
    for (final s in speeches) {
      if (s.isUser || s.isChair) continue;
      if (s.stance != SpeechStance.oppose &&
          s.stance != SpeechStance.question &&
          s.stance != SpeechStance.supplement) {
        continue;
      }
      final brief = _clip(s.content, 120);
      result.add('${s.speakerName}（${s.stance.label}）：$brief');
    }
    return result;
  }

  static String _formatSpeeches(List<Speech> speeches, {int limit = 320}) {
    if (speeches.isEmpty) return '（暂无）';
    return speeches
        .where((s) => !s.isUser)
        .map(
          (s) =>
              '[${s.phase.label}/${s.stance.label}] ${s.speakerName}'
              '${s.targetName == null ? '' : ' → 质疑 ${s.targetName}'}：'
              '${_clip(s.content, limit)}',
        )
        .join('\n');
  }

  static String _clip(String text, [int max = 420]) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= max ? clean : '${clean.substring(0, max)}…';
  }

  static String _or(String value, String fallback) =>
      value.trim().isEmpty ? fallback : value.trim();

  static String _defaultMethod(String id) => switch (id) {
    'finance' => '成本 / 长期支出 / 机会成本 / 财务风险四维核算',
    'strategy' => '目标 → 路径 → 未来变化 → 战略风险推演',
    'life' => '实际体验 / 时间成本 / 生活质量 / 执行难度评估',
    'tech' => '技术可行性 / 技术债 / 系统复杂度 / 替代方案比较',
    'inspector' => '逻辑漏洞 / 证据不足 / 隐藏假设 / 潜在风险排查',
    'social' => '沟通方式 / 人际关系 / 情绪影响 / 长期关系成本评估',
    _ => '先厘清目标与约束，再给出条件式判断',
  };

  static String _defaultRisk(String id) => switch (id) {
    'finance' => '偏保守，优先避免不可逆的支出',
    'strategy' => '可接受可控的长期不确定性',
    'life' => '厌恶过度消耗与执行负担',
    'tech' => '警惕复杂度与维护成本',
    'inspector' => '对证据不足高度敏感，宁可暂缓',
    'social' => '重视关系成本，避免情绪性决策',
    _ => '中性',
  };

  static String _defaultStyle(String id) => switch (id) {
    'finance' => '简洁、数字化、给出明确约束条件',
    'strategy' => '结构化、分阶段、关注长期',
    'life' => '平实、具体、贴近日常执行',
    'tech' => '精确、列举权衡与替代方案',
    'inspector' => '挑剔、直指假设与证据缺口',
    'social' => '温和、顾及感受与表达方式',
    _ => '克制、清楚',
  };
}
