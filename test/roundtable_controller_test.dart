// 圆桌议事对既有会议控制器的增量行为测试。
// 说明：这里的模型调用全部走 MockClient；这不是「真实模型验收」。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/committee.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/expert.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/services/ai_config_service.dart';
import 'package:mind_council/services/chair_report_parser.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/openai_model_provider.dart';
import 'package:mind_council/services/real_council_orchestrator.dart';
import 'package:mind_council/services/real_deliberation_service.dart';
import 'package:mind_council/services/secure_store.dart';
import 'package:mind_council/services/vote_record_parser.dart';

/// 用可控事件流替身验证 Controller 的订阅 / 暂停 / 事件出口。
class _ScriptedDeliberation implements RealDeliberationService {
  _ScriptedDeliberation(this.build);

  final List<DeliberationEvent> Function(String sessionId) build;
  bool sawGateTrue = false;
  int runCalls = 0;

  @override
  OpenAiCompatibleModelProvider get provider => throw UnimplementedError();

  @override
  RealCouncilOrchestrator get orchestrator => throw UnimplementedError();

  @override
  ChairReportParser get parser => throw UnimplementedError();

  @override
  VoteRecordParser get voteParser => throw UnimplementedError();

  @override
  Stream<DeliberationEvent> run({
    required String sessionId,
    required String question,
    required InteractionMode mode,
    required List<CouncilMember> members,
    required List<Expert> experts,
    required List<Committee> committees,
    required bool autoMatch,
    required List<String> manualIds,
    SessionComplexity? complexityOverride,
    DateTime? startedAt,
    bool Function()? extraResearchGate,
  }) async* {
    runCalls++;
    final events = build(sessionId);
    for (var i = 0; i < events.length; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 12));
      if (extraResearchGate?.call() ?? false) sawGateTrue = true;
      yield events[i];
    }
  }
}

Speech _speech(String id, String memberId) => Speech(
  id: id,
  speakerId: memberId,
  speakerName: memberId,
  speakerRole: '议员',
  phase: SpeechPhase.independent,
  stance: SpeechStance.neutral,
  content: '模型生成的一条发言：$id',
  index: 0,
  at: DateTime(2026, 11, 12),
  artId: memberId,
  round: 1,
);

List<DeliberationEvent> _script(String sessionId) => <DeliberationEvent>[
  DeliberationEvent(
    kind: DeliberationEventKind.stage,
    sessionId: sessionId,
    stage: SessionRunStatus.preparing,
  ),
  for (var i = 0; i < 4; i++)
    DeliberationEvent(
      kind: DeliberationEventKind.speech,
      sessionId: sessionId,
      stage: SessionRunStatus.independent,
      memberId: 'finance',
      speech: _speech('sp$i', 'finance'),
    ),
  DeliberationEvent(
    kind: DeliberationEventKind.finished,
    sessionId: sessionId,
    stage: SessionRunStatus.completed,
  ),
];

Future<CouncilController> _boot(_ScriptedDeliberation runner) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final controller = CouncilController(
    realDeliberation: runner,
    secureStore: InMemorySecureStore(),
  );
  await controller.init();
  await controller.setEngineMode(AiEngineMode.realAi);
  return controller;
}

http.Response _ok(String content) => http.Response(
  jsonEncode(<String, dynamic>{
    'id': 'chatcmpl-mock',
    'model': 'mock-model',
    'choices': <Map<String, dynamic>>[
      <String, dynamic>{
        'message': <String, dynamic>{'role': 'assistant', 'content': content},
      },
    ],
    'usage': <String, int>{'total_tokens': 20},
  }),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

String get _votePayload => jsonEncode(<String, dynamic>{
  'vote': 'support',
  'position': '先核实预算',
  'reason': '信息不足时不要急于下结论',
  'reservation': '',
  'confidence': '中',
  'detailed_reasoning': '我担心的是预算上限没写清楚，除非补齐，否则不该拍板。',
});

String get _chairPayload => jsonEncode(<String, dynamic>{
  'overview': '关于预算的议事概述',
  'coreViews': <Map<String, String>>[
    <String, String>{'member': '衡', 'view': '先核实预算'},
  ],
  'disputes': <String>['预算上限'],
  'consensus': <String>['需要更多信息'],
  'unresolved': <String>['尚无报价'],
  'risks': <String>['信息不足'],
  'evidenceGaps': <String>['真实报价'],
  'options': <Map<String, Object>>[
    <String, Object>{
      'title': '暂缓',
      'pros': <String>['避免冲动支出'],
      'cons': <String>['推迟使用'],
    },
  ],
  'recommendation': '建议先核实信息，再由你决定。',
  'confidence': '低',
  'confidenceBasis': '仅依据题面文本',
  'speculations': <String>['价格趋势属于推测（待验证）'],
});

Future<List<DeliberationEvent>> _runRealService({
  required bool Function() gate,
  required List<String> prompts,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final secure = InMemorySecureStore();
  final config = AiConfigService(secure: secure);
  await config.save(
    baseUrl: 'https://mock.example.com/v1/',
    model: 'mock-model',
    providerLabel: '测试供应商',
    apiKey: 'sk-test-only',
  );
  final client = MockClient((http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final messages = (body['messages'] as List).cast<Map<String, dynamic>>();
    final user = messages.last['content']?.toString() ?? '';
    prompts.add(user);
    if (user.contains('阶段：独立分析')) return _ok(_votePayload);
    if (user.contains('阶段：追加研究轮')) {
      return _ok('立场：补充\n核心判断：复查后仍缺关键证据，标注待验证。');
    }
    if (user.contains('请按系统提示词的 JSON 结构汇总')) {
      return _ok(_chairPayload);
    }
    return _ok('OK');
  });
  final runner = RealDeliberationService(
    provider: OpenAiCompatibleModelProvider(
      config: config,
      client: client,
      maxRetries: 0,
      retryDelay: Duration.zero,
    ),
    orchestrator: const RealCouncilOrchestrator(),
    parser: const ChairReportParser(),
  );
  return runner.run(
    sessionId: 'ses-research',
    question: '要不要现在下单？',
    mode: InteractionMode.councilor,
    members: SeedData.members(),
    experts: SeedData.experts(),
    committees: SeedData.committees(),
    autoMatch: true,
    manualIds: const <String>[],
    complexityOverride: SessionComplexity.simple,
    extraResearchGate: gate,
  ).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CouncilController 圆桌增量能力', () {
    test('事件订阅是只读出口：真实事件会广播，但不改变落盘内容', () async {
      final runner = _ScriptedDeliberation(_script);
      final controller = await _boot(runner);
      final seen = <DeliberationEvent>[];
      controller.addRunEventListener(seen.add);
      final session = await controller.createIssue(question: '暂停测试');
      await controller.waitForRun();
      expect(seen, isNotEmpty);
      expect(seen.any((e) => e.kind == DeliberationEventKind.speech), isTrue);
      expect(controller.sessionById(session.id)!.speeches.length, 4);
      controller.removeRunEventListener(seen.add);
      controller.dispose();
    });

    test('暂停真正停止会议流程推进，恢复后继续', () async {
      final runner = _ScriptedDeliberation(_script);
      final controller = await _boot(runner);
      final session = await controller.createIssue(question: '暂停测试');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await controller.pauseRun();
      expect(controller.isRunPaused, isTrue);
      final atPause = controller.sessionById(session.id)!.speeches.length;
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(
        controller.sessionById(session.id)!.speeches.length,
        atPause,
        reason: '暂停后不得有新发言落盘 / 不得继续推进模型调用',
      );
      await controller.resumeRun();
      expect(controller.isRunPaused, isFalse);
      await controller.waitForRun();
      expect(
        controller.sessionById(session.id)!.speeches.length,
        greaterThan(atPause),
      );
      controller.dispose();
    });

    test('用户介入既落盘又作为会议事件广播，且不改写裁定', () async {
      final runner = _ScriptedDeliberation(_script);
      final controller = await _boot(runner);
      final session = await controller.createIssue(question: '介入测试');
      await controller.waitForRun();
      final seen = <DeliberationEvent>[];
      controller.addRunEventListener(seen.add);
      await controller.recordIntervention(session.id, '请先核实预算上限');
      final stored = controller.sessionById(session.id)!;
      expect(stored.speeches.last.isUser, isTrue);
      expect(stored.speeches.last.interaction, 'user_intervention');
      expect(stored.speeches.last.content, '请先核实预算上限');
      expect(seen.single.kind, DeliberationEventKind.userIntervention);
      controller.dispose();
    });

    test('提前结束可写入保留说明，不会伪造议长总结', () async {
      final runner = _ScriptedDeliberation(_script);
      final controller = await _boot(runner);
      final session = await controller.createIssue(question: '提前结束测试');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await controller.cancelRun(note: '你提前结束了本次议事；未生成议长总结。');
      final stored = controller.sessionById(session.id)!;
      expect(stored.runStatus, SessionRunStatus.cancelled);
      expect(stored.failureNote, contains('未生成议长总结'));
      expect(stored.chairReport, isNull);
      expect(stored.recommendation, isEmpty);
      expect(controller.isRunPaused, isFalse);
      controller.dispose();
    });
  });

  group('追加研究轮（Mock 模型，不是真实模型验收）', () {
    test('gate=true 时真的再调用一次模型并产出 research 发言', () async {
      final prompts = <String>[];
      final events = await _runRealService(gate: () => true, prompts: prompts);
      expect(
        prompts.any((p) => p.contains('阶段：追加研究轮')),
        isTrue,
        reason: '必须真的发起一次额外模型请求',
      );
      expect(
        events.any((e) => e.stage == SessionRunStatus.research),
        isTrue,
      );
      expect(
        events.any((e) => e.speech?.interaction == 'research'),
        isTrue,
      );
      expect(
        events.any((e) => e.kind == DeliberationEventKind.failed),
        isFalse,
      );
    });

    test('gate=false 时不会伪造研究轮，也不额外调用模型', () async {
      final prompts = <String>[];
      final events = await _runRealService(gate: () => false, prompts: prompts);
      expect(prompts.any((p) => p.contains('阶段：追加研究轮')), isFalse);
      expect(events.any((e) => e.stage == SessionRunStatus.research), isFalse);
      expect(events.any((e) => e.speech?.interaction == 'research'), isFalse);
    });
  });
}
