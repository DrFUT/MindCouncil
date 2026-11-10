// v0.2.1 议员表决可读性专项测试。
//
// 全部为本地单元测试 + Widget 测试，不依赖真实 API Key、不发起网络请求。
// 覆盖任务书的九项验收点：六种立场、简短理由、保留意见为空、完整论证展开
// 与收起、超长理由兜底、格式错误兜底、旧版历史记录兼容、议长总结引用真实
// 投票结果、多位议员表决纵向可读性。

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/council/session_detail_page.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/chair_report_parser.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/persona_prompts.dart';
import 'package:mind_council/services/vote_record_parser.dart';
import 'package:mind_council/theme/app_theme.dart';
import 'package:mind_council/widgets/speech_card.dart';
import 'package:mind_council/widgets/vote_card.dart';

const VoteRecordParser voteParser = VoteRecordParser();
const ChairReportParser chairParser = ChairReportParser();

const String longDetailed = '完整论证段落：预算、维护成本、机会成本、使用频率、'
    '二手残值与证据缺口都需要逐项核实；此处刻意写得很长，用来验证默认视图'
    '不会把整段分析铺开在会议页面上，而原文又必须一字不丢地保存下来。'
    '补充风险提示：若供应商报价含隐藏服务费，实际总支出会明显高于标价；'
    '若半年内使用频率低于预期，闲置折旧将成为主要损失。'
    '证据缺口：缺少真实报价单、保修条款与同类设备的长期故障率数据，'
    '以上判断均属条件式推演，标注「待验证」，不应视为已核实的外部事实。';

String voteJson({
  required String vote,
  String position = '倾向先核实预算',
  String reason = '长期成本高于一次性购价，需先确认使用频率',
  String reservation = '报价与保修条款仍待验证',
  String confidence = '中',
  String missingInfo = '',
  String detailed = longDetailed,
  bool includeVote = true,
}) => jsonEncode(<String, dynamic>{
  if (includeVote) 'vote': vote,
  'position': position,
  'reason': reason,
  'reservation': reservation,
  'confidence': confidence,
  'missing_info': missingInfo,
  'detailed_reasoning': detailed,
});

VoteRecord parsed(
  String raw, {
  String memberId = 'finance',
  String memberName = '衡',
  String speechId = 'sp1',
  String role = '财政议员',
}) => voteParser.parse(
  raw: raw,
  memberId: memberId,
  speechId: speechId,
  memberName: memberName,
  memberRole: role,
  domains: const <String>['财务', '长期成本'],
  artId: 'finance',
);

VoteRecord record({
  VoteStance? vote = VoteStance.support,
  String memberName = '衡',
  String speechId = 'sp1',
  String position = '倾向先核实预算',
  String reason = '长期成本高于一次性购价，需先确认使用频率',
  String reservation = '报价与保修条款仍待验证',
  String confidence = '中',
  String missingInfo = '',
  String detailed = longDetailed,
  bool parsedOk = true,
}) => VoteRecord(
  memberId: 'm-$speechId',
  speechId: speechId,
  rawResponse: '{"raw":true}',
  memberName: memberName,
  memberRole: '财政议员',
  domains: const <String>['财务', '长期成本'],
  artId: 'finance',
  vote: vote,
  position: position,
  reason: reason,
  reservation: reservation,
  confidence: confidence,
  missingInfo: missingInfo,
  detailedReasoning: detailed,
  parsed: parsedOk,
);

String chairRaw({
  List<String> consensus = const <String>['全体一致认为应先核实信息'],
  List<String> unresolved = const <String>[],
}) => jsonEncode(<String, dynamic>{
  'overview': '关于是否购买设备的议事概述',
  'coreViews': <Map<String, String>>[
    <String, String>{'member': '衡', 'view': '关注长期成本'},
  ],
  'disputes': <String>['预算与体验的取舍'],
  'consensus': consensus,
  'unresolved': unresolved,
  'risks': <String>['价格信息未核实'],
  'evidenceGaps': <String>['缺少真实报价'],
  'options': <Map<String, Object>>[],
  'recommendation': '条件式建议：先补齐报价再决定',
  'confidence': '中',
  'confidenceBasis': '仅依据题面文本，未做外部核查',
  'speculations': <String>[],
});

Speech speech({
  String id = 'sp1',
  SpeechPhase phase = SpeechPhase.independent,
  SpeechStance stance = SpeechStance.support,
  String content = '旧版发言原文',
}) => Speech(
  id: id,
  speakerId: 'finance',
  speakerName: '衡',
  speakerRole: '财政议员',
  phase: phase,
  stance: stance,
  content: content,
  index: 0,
  at: DateTime(2026, 11, 10, 9),
  artId: 'finance',
);

CouncilSession session({
  String id = 'sv1',
  List<VoteRecord> votes = const <VoteRecord>[],
  List<Speech> speeches = const <Speech>[],
  bool isSimulated = false,
  ChairReport? report,
}) => CouncilSession(
  id: id,
  title: '是否购买新设备',
  question: '是否购买新设备？',
  mode: InteractionMode.councilor,
  createdAt: DateTime(2026, 11, 10, 9),
  complexity: SessionComplexity.standard,
  rounds: 2,
  participantIds: const <String>[],
  expertIds: const <String>[],
  committeeIds: const <String>[],
  agenda: const [],
  speeches: speeches,
  chairSummary: '议长归纳：先补齐信息',
  dissentNotes: const <String>[],
  recommendation: '条件式建议：先补齐报价再决定',
  scriptKey: 'generic',
  chairLabel: '议长',
  status: SessionStatus.awaitingJudgment,
  isSimulated: isSimulated,
  chairReport: report,
  votes: votes,
);

Future<void> pumpCard(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildMindCouncilTheme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('表决协议与解析', () {
    test('六种表决立场全部可解析，立场只来自 vote 字段', () {
      for (final stance in VoteStance.values) {
        final parsedRecord = parsed(voteJson(vote: stance.protocolId));
        expect(parsedRecord.parsed, isTrue, reason: '${stance.name} 应成功解析');
        expect(parsedRecord.vote, stance);
        expect(parsedRecord.vote!.label, isNotEmpty);
        expect(voteStanceFromId(stance.protocolId), stance);
        expect(voteStanceFromId(stance.name), stance);
      }
      // 别名、大小写、连字符、中文标签都容错；未知值绝不猜测。
      expect(voteStanceFromId('conditional_support'),
          VoteStance.conditionalSupport);
      expect(voteStanceFromId('conditionalSupport'),
          VoteStance.conditionalSupport);
      expect(voteStanceFromId('conditional-support'),
          VoteStance.conditionalSupport);
      expect(voteStanceFromId('有条件反对'), VoteStance.conditionalOpposition);
      expect(voteStanceFromId('UNKNOWN'), isNull);
      expect(voteStanceFromId(null), isNull);
      // 分歧只由正式立场决定。
      expect(VoteStance.support.isDissent, isFalse);
      for (final stance in VoteStance.values.where(
        (VoteStance s) => s != VoteStance.support,
      )) {
        expect(stance.isDissent, isTrue);
      }
      // vote 字段与理由文字冲突时，以 vote 为准，绝不按摘要改写投票。
      final conflicting = parsed(voteJson(
        vote: VoteStance.oppose.protocolId,
        reason: '我完全支持，理由文字里写着支持',
      ));
      expect(conflicting.vote, VoteStance.oppose);
      // 没有 vote 字段，即使文字明显倾向支持，也不推断立场。
      final noVote = parsed(voteJson(
        vote: VoteStance.support.protocolId,
        includeVote: false,
        reason: '我完全支持这个方案',
      ));
      expect(noVote.parsed, isFalse);
      expect(noVote.vote, isNull);
    });

    test('简短理由与完整论证分层保存，原始响应一字不丢', () {
      final raw = voteJson(vote: 'support');
      final parsedRecord = parsed(raw);
      expect(parsedRecord.position, '倾向先核实预算');
      expect(parsedRecord.reason, '长期成本高于一次性购价，需先确认使用频率');
      expect(parsedRecord.reason.length, lessThanOrEqualTo(60));
      expect(parsedRecord.reservation, '报价与保修条款仍待验证');
      expect(parsedRecord.confidence, '中');
      expect(parsedRecord.detailedReasoning, longDetailed);
      expect(parsedRecord.rawResponse, raw);
      expect(parsedRecord.displayReason, parsedRecord.reason);
      expect(parsedRecord.displayPosition, parsedRecord.position);
      expect(parsedRecord.hasDetailedReasoning, isTrue);
      // detailed_reasoning 缺失时退回原始响应，不丢原文。
      final noDetailed = jsonEncode(<String, dynamic>{
        'vote': 'abstain',
        'position': '信息不足',
        'reason': '题面缺少关键约束',
      });
      final fallbackDetailed = parsed(noDetailed);
      expect(fallbackDetailed.vote, VoteStance.abstain);
      expect(fallbackDetailed.detailedReasoning, noDetailed);
      expect(fallbackDetailed.rawResponse, noDetailed);
    });

    test('保留意见允许为空，不编造内容', () {
      final omitted = jsonEncode(<String, dynamic>{
        'vote': 'support',
        'position': '赞成',
        'reason': '预算可控',
        'detailed_reasoning': longDetailed,
      });
      final blank = parsed(voteJson(vote: 'support', reservation: '   '));
      expect(parsed(omitted).reservation, '');
      expect(parsed(omitted).hasReservation, isFalse);
      expect(blank.reservation, '');
      expect(blank.hasReservation, isFalse);
    });

    test('超长理由只在展示层兜底，存储的原文与完整论证不裁剪', () {
      final longReason = '理' * 600;
      final parsedRecord = parsed(voteJson(
        vote: 'conditional_support',
        position: '立场说明' * 10,
        reason: longReason,
        reservation: '保留意见仍完整保留，不因字数被删掉',
        detailed: longDetailed + ('补' * 200),
      ));
      expect(parsedRecord.reason.length, 600);
      expect(parsedRecord.isReasonTruncated, isTrue);
      expect(parsedRecord.displayReason.length,
          VoteRecord.reasonDisplayLimit + 1);
      expect(parsedRecord.displayReason.endsWith('…'), isTrue);
      expect(parsedRecord.position.length, 40);
      expect(parsedRecord.displayPosition.length,
          VoteRecord.positionDisplayLimit + 1);
      expect(parsedRecord.detailedReasoning.length, longDetailed.length + 200);
      expect(parsedRecord.reservation, '保留意见仍完整保留，不因字数被删掉');
    });

    test('模型输出格式错误一律兜底，原文完整保留、不伪造立场', () {
      final badOutputs = <String>[
        '立场：支持\n核心判断：模型没按要求输出 JSON。',
        '我支持这个方案，但没有结构化字段',
        voteJson(vote: 'support', includeVote: false),
        voteJson(vote: 'super_support'),
        '{"vote":"support","reason":"截断',
        '[]',
        '',
      ];
      for (final raw in badOutputs) {
        final parsedRecord = parsed(raw);
        expect(parsedRecord.parsed, isFalse, reason: '应兜底：$raw');
        expect(parsedRecord.vote, isNull);
        expect(parsedRecord.rawResponse, raw);
        expect(parsedRecord.detailedReasoning, raw);
        expect(parsedRecord.reason, '');
      }
      // 正面容错：代码块 / 前后解释文字里的合法 JSON 仍能被提取。
      final fenced = '```json\n${voteJson(vote: 'uncertain', missingInfo: '缺少报价与保修条款')}\n```';
      final withPrelude = '以下是我的表决：\n${voteJson(vote: 'oppose')}\n谢谢。';
      expect(parsed(fenced).vote, VoteStance.uncertain);
      expect(parsed(fenced).missingInfo, '缺少报价与保修条款');
      expect(parsed(withPrelude).vote, VoteStance.oppose);
    });

    test('VoteRecord / VoteReference JSON 往返保留全部字段', () {
      final original = record(
        vote: VoteStance.conditionalOpposition,
        missingInfo: '',
      );
      final restored = VoteRecord.fromJson(original.toJson());
      expect(restored.vote, VoteStance.conditionalOpposition);
      expect(restored.memberName, '衡');
      expect(restored.speechId, 'sp1');
      expect(restored.domains, <String>['财务', '长期成本']);
      expect(restored.reason, original.reason);
      expect(restored.reservation, original.reservation);
      expect(restored.confidence, '中');
      expect(restored.detailedReasoning, longDetailed);
      expect(restored.rawResponse, original.rawResponse);
      expect(restored.parsed, isTrue);

      const reference = VoteReference(
        memberName: '棱',
        vote: VoteStance.abstain,
        position: '证据不足',
      );
      final refRestored = VoteReference.fromJson(reference.toJson());
      expect(refRestored.vote, VoteStance.abstain);
      expect(refRestored.line, contains('弃权'));
      // 旧数据缺字段时安全回退，不伪造一个「赞成」。
      expect(VoteReference.fromJson(<String, dynamic>{}).vote,
          VoteStance.uncertain);
    });
  });

  group('新旧会议记录兼容', () {
    test('v0.1.0 / v0.2.0 旧会议 JSON 缺 votes 时仍完整可读', () {
      final modern = session(
        votes: <VoteRecord>[record()],
        speeches: <Speech>[
          speech(content: '旧版独立观点原文，立场为反对'),
        ],
      );
      final legacyJson = Map<String, dynamic>.from(modern.toJson())
        ..remove('votes')
        ..remove('chairReport')
        ..remove('runStatus')
        ..remove('aiMeta')
        ..remove('planReasons')
        ..remove('failureNote');
      final restored = CouncilSession.fromJson(legacyJson);
      expect(restored.votes, isEmpty);
      expect(restored.chairReport, isNull);
      expect(restored.runStatus, SessionRunStatus.completed);
      expect(restored.speeches.length, 1);
      expect(restored.speeches.first.content, '旧版独立观点原文，立场为反对');
      expect(restored.speeches.first.stance, SpeechStance.support);
      expect(restored.recommendation, modern.recommendation);
      // 重新序列化只补上空的 votes 字段，不改写任何原文。
      expect(restored.toJson()['votes'], isEmpty);
      expect(restored.speeches.first.content, '旧版独立观点原文，立场为反对');
      // 兼容性红线：存储键与 schemaVersion 不变。
      expect(AppConstants.storageKey, 'mind_council.state.v1');
      expect(AppConstants.schemaVersion, 2);
      // v0.3.0 只增加更新器、v0.4.0 只增加加密备份，都不改会议记录结构，
      // 因此 version 升、schema 不升。这里只校验"版本号形如 x.y.z"，
      // 不写死具体数字——否则每次发版都要改测试，改着改着就没人看了。
      expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(AppConstants.version), isTrue);
      // 旧议长报告缺 voteReferences 时为空列表。
      final oldReport = ChairReport.fromJson(
        jsonDecode(chairRaw()) as Map<String, dynamic>,
      );
      expect(oldReport.voteReferences, isEmpty);
      expect(oldReport.hasStructure, isTrue);
    });

    testWidgets('模拟会议与旧式发言在 UI 上走兼容卡，立场沿用原记录',
        (WidgetTester tester) async {
      final longContent = '旧' * 600;
      final oldSpeech = speech(
        stance: SpeechStance.oppose,
        content: longContent,
      );
      await pumpCard(tester, LegacyVoteCard(speech: oldSpeech));
      expect(find.text(longContent), findsNothing);
      expect(find.text(SpeechStance.oppose.label), findsOneWidget);
      expect(find.text(LegacyVoteCard.expandLabel), findsOneWidget);
      expect(find.byKey(const Key('legacy_expand_toggle')), findsOneWidget);
      await tester.tap(find.byKey(const Key('legacy_expand_toggle')));
      await tester.pump();
      expect(find.text(longContent), findsOneWidget);
      expect(find.textContaining('立场沿用原记录标注'), findsOneWidget);
      expect(find.text(LegacyVoteCard.collapseLabel), findsOneWidget);
      await tester.tap(find.byKey(const Key('legacy_expand_toggle')));
      await tester.pump();
      expect(find.text(longContent), findsNothing);
    });
  });

  group('议长总结引用真实投票', () {
    test('议长报告依据结构化 vote 字段，不从发言摘要推断立场', () {
      final votes = <VoteRecord>[
        record(vote: VoteStance.support, memberName: '衡', speechId: 'sp1'),
        record(
          vote: VoteStance.conditionalOpposition,
          memberName: '棱',
          speechId: 'sp2',
          position: '证据不足，暂不推进',
        ),
        record(
          vote: VoteStance.uncertain,
          memberName: '略',
          speechId: 'sp3',
          position: '信息不足',
          missingInfo: '缺少真实报价单',
        ),
        // 解析失败的记录不进入议长的正式表决清单。
        VoteRecord.fallback(
          memberId: 'm-sp4',
          speechId: 'sp4',
          rawResponse: '格式错误',
          memberName: '衍',
        ),
      ];
      // 所有发言都被标成「支持」，但结构化投票里存在分歧：
      // 解析器必须信任 vote 字段，而不是被摘要文字误导。
      final allSupportSpeeches = <Speech>[
        speech(id: 'sp1'),
        speech(id: 'sp2'),
        speech(id: 'sp3'),
      ];
      final report = chairParser.parse(
        chairRaw(),
        speeches: allSupportSpeeches,
        dissentNotes: const <String>[],
        votes: votes,
      );
      expect(report.voteReferences.length, 3);
      expect(report.voteReferences[0].vote, VoteStance.support);
      expect(report.voteReferences[1].vote, VoteStance.conditionalOpposition);
      expect(report.voteReferences[1].line, contains('有条件反对'));
      expect(report.voteReferences[2].vote, VoteStance.uncertain);
      expect(report.unresolved, isNotEmpty);
      expect(report.consensus, isNot(contains('全体一致认为应先核实信息')));
      // 报告 JSON 往返后引用仍在。
      final restored = ChairReport.fromJson(report.toJson());
      expect(restored.voteReferences.length, 3);
      expect(restored.voteReferences[1].vote,
          VoteStance.conditionalOpposition);
      // 工具方法：只引用成功解析的投票；无正式投票时回退旧逻辑。
      expect(voteParser.references(votes).length, 3);
      expect(
        voteParser.hasDissent(
          votes: votes,
          fallbackFromSpeeches: false,
        ),
        isTrue,
      );
      expect(
        voteParser.hasDissent(
          votes: <VoteRecord>[record(vote: VoteStance.support)],
          fallbackFromSpeeches: false,
        ),
        isFalse,
      );
      expect(
        voteParser.hasDissent(
          votes: const <VoteRecord>[],
          fallbackFromSpeeches: true,
        ),
        isTrue,
      );
    });

    test('议长与表决提示词明确分层，独立阶段仍互不可见', () {
      final votes = <VoteRecord>[
        record(vote: VoteStance.conditionalOpposition, memberName: '棱'),
        record(vote: VoteStance.uncertain, memberName: '略'),
      ];
      final userPrompt = PersonaPrompts.chairUser(
        question: '是否购买新设备？',
        speeches: <Speech>[speech()],
        participantNames: const <String>['棱', '略'],
        dissentNotes: const <String>[],
        votes: votes,
      );
      expect(userPrompt, contains('正式表决结果'));
      expect(userPrompt, contains('有条件反对'));
      expect(userPrompt, contains('暂无法判断'));
      expect(userPrompt, contains('不是从发言摘要推断'));
      final noVotesPrompt = PersonaPrompts.chairUser(
        question: '是否购买新设备？',
        speeches: <Speech>[speech()],
        participantNames: const <String>['衡'],
        dissentNotes: const <String>[],
      );
      expect(noVotesPrompt, contains('没有结构化表决记录'));
      expect(noVotesPrompt, contains('文本推断'));
      expect(PersonaPrompts.chairSystem('议长', InteractionMode.councilor),
          contains('不得仅根据发言摘要文字重新推断'));

      // 详细分析阶段：纯文本、允许充分论证。
      final member = CouncilMember(
        id: 'finance',
        name: '衡',
        role: '财政议员',
        domains: const <String>['财务'],
        personality: '克制',
        thinkingBias: '先算成本',
        currentStatus: '在席',
        artId: 'finance',
      );
      final detailSystem = PersonaPrompts.systemFor(member);
      expect(detailSystem, contains('详细分析'));
      expect(detailSystem, contains('纯文本'));
      expect(detailSystem, contains('200～350'));
      expect(detailSystem, contains('第一人称'));
      expect(detailSystem, isNot(contains('detailed_reasoning')));

      // 最终表决阶段：严格 JSON、长短分层、六种立场、禁止复制完整分析。
      final voteSystem = PersonaPrompts.voteSystemFor(member);
      expect(voteSystem, contains('detailed_reasoning'));
      expect(voteSystem, contains('conditional_support'));
      expect(voteSystem, contains('conditional_opposition'));
      expect(voteSystem, contains('uncertain'));
      expect(voteSystem, contains('严格 JSON'));
      expect(voteSystem, contains('不得复制'));
      expect(voteSystem, contains('字数只是生成目标'));
      // 连展开的完整论证也要压住字数、说人话，避免折叠区再变长文。
      expect(voteSystem, contains('150～260'));
      expect(voteSystem, contains('第一人称'));
      expect(voteSystem, contains('不是越长越好'));
      expect(voteSystem, isNot(contains('不限制长度')));
      final voteUser = PersonaPrompts.voteUser(
        question: '是否购买新设备？',
        member: member,
      );
      expect(voteUser, contains('详细分析 → 最终表决'));
      expect(voteUser, contains('只输出 JSON 对象'));
      expect(voteUser, contains('150～260'));
      expect(voteUser, contains('说人话'));
      expect(voteUser, isNot(contains('姓名：衡')));
      // 独立阶段不含其他议员的发言或观点，避免互相看见答案。
      expect(voteUser, isNot(contains('棱')));
      expect(voteUser, isNot(contains('完整议事记录')));
      expect(voteUser, isNot(contains('【')));
      expect(voteUser, contains('看不到、也不得臆测其他议员'));
      expect(PersonaPrompts.voteLines(votes).length, 2);
      expect(PersonaPrompts.voteLines(<VoteRecord>[
        VoteRecord.fallback(
          memberId: 'm',
          speechId: 'sp',
          rawResponse: 'bad',
        ),
      ]), isEmpty);
    });
  });

  group('表决卡 UI 可读性', () {
    testWidgets('完整论证默认折叠，点击展开与收起',
        (WidgetTester tester) async {
      await pumpCard(tester, VoteCard(record: record()));
      expect(find.text(longDetailed), findsNothing);
      expect(find.text('查看原始模型响应'), findsNothing);
      expect(find.text(VoteCard.expandLabel), findsOneWidget);
      await tester.tap(find.byKey(const Key('vote_expand_toggle')));
      await tester.pump();
      expect(find.text(longDetailed), findsOneWidget);
      expect(find.text('查看原始模型响应'), findsOneWidget);
      expect(find.text(VoteCard.collapseLabel), findsOneWidget);
      expect(find.byType(ExpansionTile), findsOneWidget);
      await tester.tap(find.byKey(const Key('vote_expand_toggle')));
      await tester.pump();
      expect(find.text(longDetailed), findsNothing);
      expect(find.text(VoteCard.expandLabel), findsOneWidget);
    });

    testWidgets('超长理由与空保留意见在默认视图的行为',
        (WidgetTester tester) async {
      final longReason = '理' * 600;
      await pumpCard(
        tester,
        VoteCard(
          record: record(
            vote: VoteStance.abstain,
            reason: longReason,
            reservation: '',
          ),
        ),
      );
      expect(find.text(longReason), findsNothing);
      expect(find.textContaining('保留：'), findsNothing);
      expect(find.textContaining('理由较长，展开可查看完整内容'), findsOneWidget);
      expect(find.text('弃权'), findsOneWidget);
      await tester.tap(find.byKey(const Key('vote_expand_toggle')));
      await tester.pump();
      expect(find.text(longReason), findsOneWidget);
    });

    testWidgets('多位议员表决紧凑、统一、可纵向比较',
        (WidgetTester tester) async {
      final votes = <VoteRecord>[
        for (var i = 0; i < VoteStance.values.length; i++)
          record(
            vote: VoteStance.values[i],
            memberName: '议员$i',
            speechId: 'sp$i',
            position: '立场说明$i',
            reason: '核心理由$i：只写最重要的一条判断',
          ),
      ];
      await pumpCard(
        tester,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final VoteRecord v in votes) VoteCard(record: v),
          ],
        ),
      );
      expect(find.byType(VoteCard), findsNWidgets(VoteStance.values.length));
      expect(find.text(VoteCard.expandLabel),
          findsNWidgets(VoteStance.values.length));
      // 默认所有卡都折叠：不会出现 600 字大型卡片。
      expect(find.text(longDetailed), findsNothing);
      for (final stance in VoteStance.values) {
        expect(find.text(stance.label), findsOneWidget);
      }
      // 每张卡高度受控，字段位置一致，便于纵向快速比较。
      for (var i = 0; i < VoteStance.values.length; i++) {
        final size = tester.getSize(find.byType(VoteCard).at(i));
        expect(size.height, lessThan(280),
            reason: '第 $i 张表决卡过高，说明完整论证被铺开了');
      }
    });

    testWidgets('会议详情页：结构化表决用紧凑卡，不再铺开长篇发言',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());

      final controller = CouncilController();
      await controller.init();
      final votes = <VoteRecord>[
        record(vote: VoteStance.support, memberName: '衡', speechId: 'sp1'),
        record(
          vote: VoteStance.conditionalOpposition,
          memberName: '棱',
          speechId: 'sp2',
          position: '证据不足，暂不推进',
        ),
      ];
      final report = chairParser.parse(
        chairRaw(),
        speeches: <Speech>[speech(id: 'sp1'), speech(id: 'sp2')],
        dissentNotes: const <String>[],
        votes: votes,
      );
      controller.state.sessions.add(session(
        id: 'sv-new',
        votes: votes,
        speeches: <Speech>[
          speech(id: 'sp1'),
          speech(id: 'sp2'),
          speech(
            id: 'sp3',
            phase: SpeechPhase.crossExam,
            stance: SpeechStance.question,
            content: '质疑：报价口径未说明',
          ),
        ],
        report: report,
      ));
      await tester.pumpWidget(
        CouncilScope(
          controller: controller,
          child: MaterialApp(
            theme: buildMindCouncilTheme(),
            home: const SessionDetailPage(sessionId: 'sv-new'),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('议员表决'), findsOneWidget);
      expect(find.byType(VoteCard), findsNWidgets(2));
      expect(find.byType(LegacyVoteCard), findsNothing);
      // 独立分析已在表决区紧凑展示，议事记录里不重复铺开。
      expect(find.byType(SpeechCard), findsNWidgets(1));
      expect(find.text(longDetailed), findsNothing);
      expect(find.text('议长依据的正式表决结果'), findsOneWidget);
      expect(find.textContaining('有条件反对'), findsWidgets);
      expect(find.byKey(const Key('vote_expand_toggle')), findsNWidgets(2));
    });

    testWidgets('会议详情页：旧记录走兼容卡，不改写立场',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.reset());

      final controller = CouncilController();
      await controller.init();
      controller.state.sessions.add(session(
        id: 'sv-old',
        isSimulated: true,
        speeches: <Speech>[
          speech(
            id: 'sp1',
            stance: SpeechStance.oppose,
            content: '旧版独立观点原文，完整保留',
          ),
        ],
      ));
      await tester.pumpWidget(
        CouncilScope(
          controller: controller,
          child: MaterialApp(
            theme: buildMindCouncilTheme(),
            home: const SessionDetailPage(sessionId: 'sv-old'),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('议员表决与独立观点'), findsOneWidget);
      expect(find.byType(LegacyVoteCard), findsOneWidget);
      expect(find.byType(VoteCard), findsNothing);
      // 页面里的立场选择器也有「反对」，这里只断言兼容卡内部的立场标签。
      expect(
        find.descendant(
          of: find.byType(LegacyVoteCard),
          matching: find.text(SpeechStance.oppose.label),
        ),
        findsOneWidget,
      );
      expect(find.byType(SpeechCard), findsNothing);
      expect(find.text('旧式记录'), findsOneWidget);
    });
  });
}
