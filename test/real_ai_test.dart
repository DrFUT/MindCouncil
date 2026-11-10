// v0.2.0 真实 AI 议事能力自动化测试。
//
// 全部使用 Mock HTTP 客户端（package:http/testing.dart）与内存安全存储，
// 不依赖真实 API Key、不发起任何外部网络请求、不接触 Android 平台通道。
// 这里的「真实 AI」指的是代码路径真实调用模型网关，而不是真的连了云端模型。

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/services/ai_config_service.dart';
import 'package:mind_council/services/chair_report_parser.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/openai_model_provider.dart';
import 'package:mind_council/services/persona_prompts.dart';
import 'package:mind_council/services/real_council_orchestrator.dart';
import 'package:mind_council/services/real_deliberation_service.dart';
import 'package:mind_council/services/secure_store.dart';
import 'package:mind_council/services/storage_service.dart';

/// 仅存在于测试进程内存中的假密钥，绝不会写入任何真实配置文件。
const String _secret = 'sk-test-DO-NOT-PERSIST-9f3c';

typedef _Responder =
    Future<http.Response> Function(
      _Runtime rt,
      String system,
      String user,
    );

class _Call {
  const _Call(this.system, this.user, this.authorization, this.url);

  final String system;
  final String user;
  final String? authorization;
  final String url;
}

class _Runtime {
  final List<_Call> calls = <_Call>[];
  _Responder? responder;
  Completer<void>? chairGate;
  int independentSeen = 0;

  List<_Call> ofStage(String marker) =>
      calls.where((_Call c) => c.user.contains(marker)).toList();

  static Future<http.Response> defaultResponder(
    _Runtime rt,
    String system,
    String user,
  ) async {
    final stage = _stageOf(system, user);
    // 用于「用户裁定不受后续 AI 结果覆盖」测试：把议长阶段挂起。
    if (stage == 'chair' && rt.chairGate != null) {
      await rt.chairGate!.future;
    }
    return switch (stage) {
      'probe' => _ok('OK'),
      'independent' => _independentReply(rt, system),
      'crossExam' =>
        _ok('立场：质疑\n核心判断：目标判断的依据不足，请补充证据与假设。'),
      'followUp' =>
        _ok('立场：补充\n核心判断：坚持原判断，理由是题面信息不足；修正原因：暂无。'),
      'expert' =>
        _ok('立场：补充\n核心判断：专业证据缺口待验证，不编造外部数据。'),
      'chair' => _ok(_chairPayload()),
      _ => _ok('OK'),
    };
  }
}

http.Response _independentReply(_Runtime rt, String system) {
  final name =
      RegExp(r'姓名：([^\n]+)').firstMatch(system)?.group(1)?.trim() ?? '议员';
  final stance = rt.independentSeen++ % 2 == 0 ? '支持' : '反对';
  return _ok(
    '立场：$stance\n'
    '核心判断：${name}的独立判断标记【${name}独立观点】。\n'
    '依据与假设：仅依据题面文本。\n'
    '主要风险：缺少外部证据。\n'
    '证据缺口：价格与参数待验证。\n'
    '建议：条件式建议，不替用户决定。',
  );
}

String _stageOf(String system, String user) {
  if (system.contains('connectivity probe') ||
      user.contains('Reply with exactly: OK')) {
    return 'probe';
  }
  if (user.contains('阶段：独立分析')) return 'independent';
  if (user.contains('阶段：交叉质疑')) return 'crossExam';
  if (user.contains('阶段：回应与补充分析')) return 'followUp';
  if (user.contains('阶段：补充研究')) return 'expert';
  if (user.contains('请按系统提示词的 JSON 结构汇总')) return 'chair';
  return 'other';
}

http.Response _ok(String content) => http.Response(
  jsonEncode(<String, dynamic>{
    'id': 'chatcmpl-mock',
    'model': 'mock-model',
    'choices': <Map<String, dynamic>>[
      <String, dynamic>{
        'index': 0,
        'message': <String, dynamic>{
          'role': 'assistant',
          'content': content,
        },
      },
    ],
    'usage': <String, int>{
      'prompt_tokens': 10,
      'completion_tokens': 10,
      'total_tokens': 20,
    },
  }),
  200,
  headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
);

String _chairPayload() => jsonEncode(<String, dynamic>{
  'overview': '关于是否购买设备的议事概述',
  'coreViews': <Map<String, String>>[
    <String, String>{'member': '金衡', 'view': '关注长期成本'},
  ],
  'disputes': <String>['预算与体验的取舍'],
  // 故意让模型伪造「全体一致」，解析器必须把它降级为未解决分歧。
  'consensus': <String>['全体一致认为应先核实信息'],
  'unresolved': <String>['性能需求尚不明确'],
  'risks': <String>['价格信息未核实'],
  'evidenceGaps': <String>['缺少真实报价'],
  'options': <Map<String, Object>>[
    <String, Object>{
      'title': '先暂缓',
      'pros': <String>['避免冲动支出'],
      'cons': <String>['推迟使用'],
    },
  ],
  'recommendation': '建议先列清预算与需求，再由你决定；议会不替你执行。',
  'confidence': '低',
  'confidenceBasis': '仅依据题面文本，缺少外部证据',
  'speculations': <String>['价格趋势属于推测（待验证）'],
});

class _Harness {
  const _Harness(
    this.runtime,
    this.secure,
    this.config,
    this.provider,
    this.runner,
    this.controller,
  );

  final _Runtime runtime;
  final InMemorySecureStore secure;
  final AiConfigService config;
  final OpenAiCompatibleModelProvider provider;
  final RealDeliberationService runner;
  final CouncilController controller;

  /// 模拟 App 重启：不重置 SharedPreferences，只重建 Controller。
  Future<CouncilController> restart() async {
    final restarted = CouncilController(
      aiConfig: config,
      realProvider: provider,
      realDeliberation: runner,
      secureStore: secure,
    );
    await restarted.init();
    return restarted;
  }
}

Future<_Harness> boot({
  bool configure = true,
  int maxRetries = 0,
  _Responder? responder,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final runtime = _Runtime()..responder = responder;
  final client = MockClient((http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final messages =
        (body['messages'] as List).cast<Map<String, dynamic>>();
    final system = messages.first['content']?.toString() ?? '';
    final user = messages.last['content']?.toString() ?? '';
    runtime.calls.add(
      _Call(
        system,
        user,
        request.headers['Authorization'] ?? request.headers['authorization'],
        request.url.toString(),
      ),
    );
    final handler = runtime.responder ?? _Runtime.defaultResponder;
    return handler(runtime, system, user);
  });

  final secure = InMemorySecureStore();
  final config = AiConfigService(secure: secure);
  final provider = OpenAiCompatibleModelProvider(
    config: config,
    client: client,
    maxRetries: maxRetries,
    retryDelay: Duration.zero,
  );
  if (configure) {
    await config.save(
      baseUrl: 'https://mock.example.com/v1/',
      model: 'mock-model',
      providerLabel: '测试供应商',
      apiKey: _secret,
    );
  }
  final runner = RealDeliberationService(
    provider: provider,
    orchestrator: const RealCouncilOrchestrator(),
    parser: const ChairReportParser(),
  );
  final controller = CouncilController(
    aiConfig: config,
    realProvider: provider,
    realDeliberation: runner,
    secureStore: secure,
  );
  await controller.init();
  return _Harness(runtime, secure, config, provider, runner, controller);
}

Future<void> _waitUntil(bool Function() condition, {int maxMs = 8000}) async {
  final sw = Stopwatch()..start();
  while (!condition()) {
    if (sw.elapsedMilliseconds > maxMs) {
      fail('等待条件超时（$maxMs ms）');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Speech _speech({
  SpeechStance stance = SpeechStance.oppose,
  String content = '立场：反对\n核心判断：证据不足。',
}) => Speech(
  id: 'sp_test',
  speakerId: 'inspector',
  speakerName: '砚察',
  speakerRole: '监察议员',
  phase: SpeechPhase.independent,
  stance: stance,
  content: content,
  index: 0,
  at: DateTime(2026, 1, 1),
  artId: 'inspector',
  round: 1,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  // ── 1. 配置保存读取 ─────────────────────────────────────────
  group('配置与密钥安全', () {
    test('1 配置保存与读取：非敏感字段持久化、Base URL 归一化', () async {
      final h = await boot(configure: false);
      final saved = await h.config.save(
        baseUrl: 'https://mock.example.com/v1///',
        model: '  my-model  ',
        providerLabel: '  ',
        apiKey: _secret,
        requestTimeoutSeconds: 999,
      );
      expect(
        saved.baseUrl,
        'https://mock.example.com/v1/chat/completions',
      );
      expect(saved.model, 'my-model');
      expect(saved.providerLabel, 'OpenAI-compatible');
      expect(saved.requestTimeoutSeconds, 180);
      expect(saved.isComplete, isTrue);
      expect(saved.safeHost, 'mock.example.com');
      expect(
        AiConfigService.normalizeBaseUrl('https://x.cn/v1/chat/completions/'),
        'https://x.cn/v1/chat/completions',
      );

      final loaded = await h.config.load();
      expect(loaded.baseUrl, saved.baseUrl);
      expect(loaded.model, 'my-model');
      expect(loaded.hasApiKey, isTrue);
      expect(loaded.isComplete, isTrue);
      // 配置对象序列化结果里绝不含密钥。
      expect(jsonEncode(loaded.toJson()).contains(_secret), isFalse);
    });

    test('2 API Key 只进入安全存储，不落入普通 JSON / 会议记录 / 日志', () async {
      final h = await boot();
      expect(await h.secure.read(AppConstants.apiKeySecureKey), _secret);
      final prefs = await SharedPreferences.getInstance();
      final configRaw = prefs.getString(AppConstants.aiConfigKey)!;
      final stateRaw = prefs.getString(AppConstants.storageKey) ?? '';
      expect(configRaw.contains(_secret), isFalse);
      expect(stateRaw.contains(_secret), isFalse);
      expect(jsonEncode((await h.config.load()).toJson()).contains(_secret), isFalse);
      expect(h.controller.state.toJson().toString().contains(_secret), isFalse);

      // 请求头确实带密钥，但异常与结果文案不带。
      await h.provider.chat(system: 'sys', user: 'hello');
      expect(h.runtime.calls.single.authorization, 'Bearer $_secret');
      expect(h.runtime.calls.single.url, contains('chat/completions'));
      final failed = await boot(
        responder: (rt, system, user) async => http.Response('{}', 401),
      );
      try {
        await failed.provider.chat(system: 'sys', user: 'hello');
        fail('应当抛出 ModelException');
      } on ModelException catch (e) {
        expect(e.kind, ModelErrorKind.unauthorized);
        expect(e.userMessage.contains(_secret), isFalse);
        expect(e.toString().contains(_secret), isFalse);
      }
    });

    test('3 删除配置会同时删除密钥，并回到安全的模拟模式', () async {
      final h = await boot();
      await h.controller.setEngineMode(AiEngineMode.realAi);
      expect(h.controller.engineMode, AiEngineMode.realAi);
      await h.controller.deleteAiConfig();
      expect(await h.secure.read(AppConstants.apiKeySecureKey), isNull);
      expect((await h.config.load()).isComplete, isFalse);
      expect(h.controller.engineMode, AiEngineMode.simulation);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.aiConfigKey), isNull);
    });

    test('4 连接测试真正请求模型：成功返回 echo 与模型名', () async {
      final h = await boot();
      final result = await h.provider.testConnection();
      expect(result.ok, isTrue);
      expect(result.echo, 'OK');
      expect(result.message, contains('mock-model'));
      expect(result.latencyMs, greaterThanOrEqualTo(0));
      expect(h.runtime.calls.length, 1, reason: '必须真的发起一次模型请求');
      expect(_stageOf(h.runtime.calls.single.system, h.runtime.calls.single.user),
          'probe');
    });

    test('5 连接测试失败：401 分类、安全文案、不伪装成功', () async {
      final h = await boot(
        responder: (rt, system, user) async => http.Response('{}', 401),
      );
      final result = await h.provider.testConnection();
      expect(result.ok, isFalse);
      expect(result.errorKind, ModelErrorKind.unauthorized);
      expect(result.statusCode, 401);
      expect(result.message.contains(_secret), isFalse);
      expect(result.echo, isNull);
    });

    test('6 模型响应解析：文本、分段 content、usage、model、attempts', () async {
      final h = await boot(
        responder: (rt, system, user) async => http.Response(
          jsonEncode(<String, dynamic>{
            'model': 'mock-model-x',
            'choices': <Map<String, dynamic>>[
              <String, dynamic>{
                'message': <String, dynamic>{
                  'content': <Map<String, String>>[
                    <String, String>{'type': 'text', 'text': '第一段，'},
                    <String, String>{'type': 'text', 'text': '第二段'},
                  ],
                },
              },
            ],
            'usage': <String, int>{
              'prompt_tokens': 12,
              'completion_tokens': 8,
              'total_tokens': 20,
            },
          }),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        ),
      );
      final reply = await h.provider.chat(system: 'sys', user: 'hello');
      expect(reply.text, '第一段，第二段');
      expect(reply.promptTokens, 12);
      expect(reply.completionTokens, 8);
      expect(reply.totalTokens, 20);
      expect(reply.attempts, 1);
      expect(reply.responseModel, 'mock-model-x');
    });

    test('7 错误分类：401/403 不重试、无效响应、未配置不发起请求', () async {
      final unauthorized = await boot(
        responder: (rt, system, user) async => http.Response('{}', 401),
      );
      await expectLater(
        unauthorized.provider.chat(system: 's', user: 'u'),
        throwsA(
          isA<ModelException>().having(
            (ModelException e) => e.kind,
            'kind',
            ModelErrorKind.unauthorized,
          ),
        ),
      );
      expect(unauthorized.runtime.calls.length, 1);

      final forbidden = await boot(
        responder: (rt, system, user) async => http.Response('{}', 403),
      );
      try {
        await forbidden.provider.chat(system: 's', user: 'u');
        fail('应当抛出异常');
      } on ModelException catch (e) {
        expect(e.kind, ModelErrorKind.forbidden);
        expect(e.statusCode, 403);
      }
      expect(forbidden.runtime.calls.length, 1);

      final invalid = await boot(
        responder: (rt, system, user) async => http.Response('not-json', 200),
      );
      await expectLater(
        invalid.provider.chat(system: 's', user: 'u'),
        throwsA(
          isA<ModelException>().having(
            (ModelException e) => e.kind,
            'kind',
            ModelErrorKind.invalidResponse,
          ),
        ),
      );

      final unconfigured = await boot(configure: false);
      await expectLater(
        unconfigured.provider.chat(system: 's', user: 'u'),
        throwsA(
          isA<ModelException>().having(
            (ModelException e) => e.kind,
            'kind',
            ModelErrorKind.notConfigured,
          ),
        ),
      );
      expect(unconfigured.runtime.calls, isEmpty);
    });

    test('8 超时与 429：超时分类、429 有限重试后成功或如实失败', () async {
      final timeoutHarness = await boot(
        responder: (rt, system, user) async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return _ok('OK');
        },
      );
      try {
        await timeoutHarness.provider.chat(
          system: 's',
          user: 'u',
          timeout: const Duration(milliseconds: 10),
        );
        fail('应当抛出超时异常');
      } on ModelException catch (e) {
        expect(e.kind, ModelErrorKind.timeout);
      }

      var attempts = 0;
      final recovered = await boot(
        maxRetries: 2,
        responder: (rt, system, user) async {
          attempts++;
          if (attempts < 3) return http.Response('{}', 429);
          return _ok('OK');
        },
      );
      final reply = await recovered.provider.chat(system: 's', user: 'u');
      expect(reply.attempts, 3);
      expect(reply.text, 'OK');
      expect(recovered.runtime.calls.length, 3);

      final alwaysLimited = await boot(
        maxRetries: 2,
        responder: (rt, system, user) async => http.Response('{}', 429),
      );
      try {
        await alwaysLimited.provider.chat(system: 's', user: 'u');
        fail('应当抛出限流异常');
      } on ModelException catch (e) {
        expect(e.kind, ModelErrorKind.rateLimited);
      }
      expect(alwaysLimited.runtime.calls.length, 3, reason: '有限重试，不无限循环');
    });
  });

  // ── 2. 提示词隔离与动态调度 ─────────────────────────────────
  group('提示词隔离与动态调度', () {
    test('9 不同议员系统提示词互相独立，且包含人格、方法、风险、风格、边界', () async {
      final h = await boot();
      final members = h.controller.state.members
          .where((m) => !m.isCore && m.active)
          .toList();
      final prompts = members.map(PersonaPrompts.systemFor).toList();
      expect(prompts.length, greaterThanOrEqualTo(3));
      expect(prompts.toSet().length, prompts.length, reason: '每人提示词必须不同');
      for (var i = 0; i < members.length; i++) {
        expect(prompts[i], contains('姓名：${members[i].name}'));
        expect(prompts[i], contains('职位：${members[i].role}'));
        expect(prompts[i], contains('分析方法：'));
        expect(prompts[i], contains('风险偏好：'));
        expect(prompts[i], contains('发言风格：'));
        expect(prompts[i], contains('权限边界：'));
        expect(prompts[i], contains('不自动付款'));
        expect(prompts[i], contains('不代表客观事实'));
      }

      // 编辑人格字段后，下一次议事立刻使用新的提示词。
      final edited = members.first.copy();
      edited.analysisMethod = '测试用分析方法：逐条证伪';
      edited.riskPreference = '测试用风险偏好：极度保守';
      edited.speakingStyle = '测试用发言风格：只给结论';
      edited.permissionBoundary = '测试用边界：只回答本题';
      await h.controller.updateMember(edited);
      final updated = PersonaPrompts.systemFor(
        h.controller.memberById(members.first.id)!,
      );
      expect(updated, contains('测试用分析方法：逐条证伪'));
      expect(updated, contains('测试用风险偏好：极度保守'));
      expect(updated, contains('测试用发言风格：只给结论'));
      expect(updated, contains('测试用边界：只回答本题'));
    });

    test('10 独立分析提示词只含议题，不含任何其他议员发言', () async {
      final h = await boot();
      final members = h.controller.state.members
          .where((m) => !m.isCore && m.active)
          .toList();
      for (final member in members) {
        final prompt = PersonaPrompts.independentUser(
          question: '要不要购买这台电脑？',
          member: member,
        );
        expect(prompt, contains('阶段：独立分析（第 1 轮）'));
        expect(prompt, contains(member.name));
        expect(prompt, isNot(contains('[独立分析/')));
        expect(prompt, isNot(contains('截至目前的议事记录')));
        for (final other in members) {
          if (other.id != member.id) {
            expect(prompt, isNot(contains(other.name)));
          }
        }
      }
      // 交叉质疑阶段才允许看到他人发言。
      final target = _speech(stance: SpeechStance.support);
      final cross = PersonaPrompts.crossExamUser(
        question: '要不要购买这台电脑？',
        member: members.first,
        target: target,
        visibleSpeeches: <Speech>[target],
      );
      expect(cross, contains('[独立分析/支持]'));
      expect(cross, contains(target.content.split('\n').first));
    });

    test('11 动态参与者选择：不凑人数、不凑轮数，复杂议题才请专家与委员会', () async {
      final h = await boot();
      const orchestrator = RealCouncilOrchestrator();
      final members = h.controller.state.members;
      final experts = h.controller.state.experts;
      final committees = h.controller.state.committees;

      DeliberationPlan plan(String q, SessionComplexity c) => orchestrator.plan(
        question: q,
        members: members,
        experts: experts,
        committees: committees,
        mode: InteractionMode.speaker,
        complexityOverride: c,
      );

      final bare = plan('随便聊聊', SessionComplexity.simple);
      expect(bare.participantIds.length, 1, reason: '无领域信号不凑人数');
      expect(bare.rounds, 1);
      expect(bare.expertIds, isEmpty);
      expect(bare.committeeId, isNull);

      final simple = plan('今天要买咖啡吗？', SessionComplexity.simple);
      expect(simple.participantIds.length, lessThanOrEqualTo(2));
      expect(simple.rounds, 1);
      expect(simple.domains, isNotEmpty);
      expect(simple.reasons.any((r) => r.contains('不安排交叉质疑')), isTrue);

      final standard = plan(
        '我应该购买哪台电脑？',
        SessionComplexity.standard,
      );
      expect(standard.rounds, 2);
      expect(standard.expertIds, isEmpty);
      expect(standard.reasons.any((r) => r.contains('预算：最多')), isTrue);

      final complex = plan(
        '这份合同是否有风险？需要核实证据与预算，同时兼顾学习计划和团队沟通的影响。',
        SessionComplexity.complex,
      );
      expect(complex.rounds, 3);
      expect(complex.riskFlagged, isTrue);
      expect(complex.needResearch, isTrue);
      expect(complex.participantIds, contains('inspector'));
      expect(complex.expertIds, isNotEmpty);
      expect(complex.committeeId, isNotNull);
      expect(
        complex.budget.maxModelCalls,
        greaterThan(simple.budget.maxModelCalls),
      );
      expect(complex.reasons.any((r) => r.contains('专项委员会')), isTrue);
      expect(
        orchestrator.assessComplexity('今天要买咖啡吗？', 'generic'),
        SessionComplexity.simple,
      );
    });
  });

  // ── 3. 真实议事执行与议长报告 ───────────────────────────────
  group('真实议事执行与议长报告', () {
    test('12 标准议题：独立分析互不可见 → 交叉质疑带目标 → 议长总结', () async {
      final h = await boot();
      await h.controller.setEngineMode(AiEngineMode.realAi);
      final session = await h.controller.createIssue(
        question: '我应该购买哪台电脑？',
        complexityOverride: SessionComplexity.standard,
      );
      await h.controller.waitForRun();

      final stored = h.controller.sessionById(session.id)!;
      expect(stored.isSimulated, isFalse);
      expect(stored.status, SessionStatus.awaitingJudgment);
      expect(stored.runStatus, SessionRunStatus.completed);
      expect(stored.rounds, 2);
      expect(
        stored.speeches.where((s) => s.phase == SpeechPhase.independent).length,
        stored.participantIds.length,
      );
      final crossSpeeches =
          stored.speeches.where((s) => s.phase == SpeechPhase.crossExam).toList();
      expect(crossSpeeches.length, stored.participantIds.length);
      expect(crossSpeeches.every((s) => s.targetName != null), isTrue);
      expect(crossSpeeches.every((s) => s.round == 2), isTrue);
      expect(stored.speeches.any((s) => s.phase == SpeechPhase.chairSummary),
          isTrue);
      expect(stored.chairReport, isNotNull);
      expect(stored.recommendation, isNotEmpty);
      expect(stored.dissentNotes, isNotEmpty, reason: '少数意见必须保留');
      expect(stored.aiMeta!.model, 'mock-model');
      expect(stored.aiMeta!.calls, greaterThan(0));
      expect(stored.agenda.every((a) => a.done), isTrue);

      // 请求级别验证：独立阶段看不到任何人的观点，质疑阶段才看得到。
      final independentCalls = h.runtime.ofStage('阶段：独立分析');
      final crossCalls = h.runtime.ofStage('阶段：交叉质疑');
      expect(independentCalls.length, stored.participantIds.length);
      expect(crossCalls.length, stored.participantIds.length);
      for (final call in independentCalls) {
        expect(call.user, isNot(contains('独立观点')));
        expect(call.user, isNot(contains('[独立分析/')));
      }
      for (final call in crossCalls) {
        expect(call.user, contains('独立观点'));
        expect(call.user, contains('截至目前的议事记录'));
        expect(call.user, contains('正在质疑「'));
      }
      // 每位议员的独立分析都用了自己的系统提示词。
      expect(
        independentCalls.map((c) => c.system).toSet().length,
        stored.participantIds.length,
      );
    });

    test('13 复杂议题：回应、专家补充研究与结构化报告字段完整', () async {
      final h = await boot();
      await h.controller.setEngineMode(AiEngineMode.realAi);
      final session = await h.controller.createIssue(
        question: '这份合同是否有风险？需要核实证据与预算，同时兼顾学习计划和团队沟通。',
        complexityOverride: SessionComplexity.complex,
      );
      await h.controller.waitForRun();

      final stored = h.controller.sessionById(session.id)!;
      expect(stored.rounds, 3);
      expect(stored.runStatus, SessionRunStatus.completed);
      final followUps =
          stored.speeches.where((s) => s.phase == SpeechPhase.followUp).toList();
      expect(followUps, isNotEmpty);
      expect(followUps.every((s) => s.round == 3), isTrue);
      expect(h.runtime.ofStage('阶段：补充研究'), isNotEmpty);
      final report = stored.chairReport!;
      expect(report.overview, isNotEmpty);
      expect(report.coreViews, isNotEmpty);
      expect(report.disputes, isNotEmpty);
      expect(report.unresolved, isNotEmpty);
      expect(report.risks, isNotEmpty);
      expect(report.evidenceGaps, isNotEmpty);
      expect(report.options, isNotEmpty);
      expect(report.options.first.pros, isNotEmpty);
      expect(report.options.first.cons, isNotEmpty);
      expect(report.recommendation, isNotEmpty);
      expect(report.confidence, isNotEmpty);
      expect(report.confidenceBasis, isNotEmpty);
      expect(report.sourceNote, contains('未经外部事实核查'));
      expect(stored.planReasons, isNotEmpty);
    });

    test('14 议长报告解析：不伪造共识、补齐分歧、标注待验证、拒绝无效输出', () async {
      const parser = ChairReportParser();
      final speeches = <Speech>[
        _speech(stance: SpeechStance.support),
        _speech(stance: SpeechStance.oppose),
      ];
      final report = parser.parse(
        _chairPayload(),
        speeches: speeches,
        dissentNotes: <String>['少数意见：反对立即购买'],
      );
      expect(report.hasStructure, isTrue);
      expect(report.consensus, isNot(contains('全体一致认为应先核实信息')));
      expect(report.unresolved.any((e) => e.contains('全体一致')), isTrue);
      expect(report.unresolved, contains('少数意见：反对立即购买'));
      expect(report.speculations.any((e) => e.contains('待验证')), isTrue);
      expect(report.sourceNote, ChairReport.defaultSourceNote);

      // 兼容模型自行包裹的 ```json 代码块。
      final fenced = parser.parse(
        '```json\n${_chairPayload()}\n```',
        speeches: speeches,
        dissentNotes: const <String>[],
      );
      expect(fenced.recommendation, report.recommendation);

      for (final invalid in <String>['不是 JSON', '{}', '{"overview":"只有概述"}']) {
        expect(
          () => parser.parse(
            invalid,
            speeches: speeches,
            dissentNotes: const <String>[],
          ),
          throwsA(
            isA<ModelException>().having(
              (ModelException e) => e.kind,
              'kind',
              ModelErrorKind.invalidResponse,
            ),
          ),
        );
      }
    });

    test('15 模型失败时会议标记未完成、不伪造总结；重试可恢复', () async {
      final h = await boot(
        responder: (rt, system, user) async {
          if (_stageOf(system, user) == 'chair') {
            return http.Response('{}', 500);
          }
          return _Runtime.defaultResponder(rt, system, user);
        },
      );
      await h.controller.setEngineMode(AiEngineMode.realAi);
      final session = await h.controller.createIssue(
        question: '我应该购买哪台电脑？',
        complexityOverride: SessionComplexity.standard,
      );
      await h.controller.waitForRun();

      final failed = h.controller.sessionById(session.id)!;
      expect(failed.runStatus, SessionRunStatus.failed);
      expect(failed.failureNote, isNotEmpty);
      expect(failed.status, isNot(SessionStatus.awaitingJudgment));
      expect(failed.chairReport, isNull);
      expect(failed.recommendation, isEmpty);
      expect(failed.speeches, isNotEmpty, reason: '已产生的发言仍保留');
      expect(h.controller.isBusy, isFalse);

      // 换成正常响应后重试同一场会议，且不会重复叠加发言。
      h.runtime.responder = null;
      await h.controller.retrySession(session.id);
      await h.controller.waitForRun();
      final recovered = h.controller.sessionById(session.id)!;
      expect(recovered.runStatus, SessionRunStatus.completed);
      expect(recovered.status, SessionStatus.awaitingJudgment);
      expect(recovered.failureNote, isNull);
      expect(recovered.chairReport, isNotNull);
      expect(
        recovered.speeches.where((s) => s.phase == SpeechPhase.independent).length,
        recovered.participantIds.length,
      );
    });

    test('16 用户取消议事：状态为已取消，已产生发言保留', () async {
      // 每个请求留一点真实间隔，让「议事进行中」这个状态可被稳定观察；
      // 不使用永久阻塞的 gate，否则 StreamSubscription.cancel() 会一直等待。
      final h = await boot(
        responder: (rt, system, user) async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return _Runtime.defaultResponder(rt, system, user);
        },
      );
      await h.controller.setEngineMode(AiEngineMode.realAi);
      final session = await h.controller.createIssue(
        question: '我应该购买哪台电脑？',
        complexityOverride: SessionComplexity.complex,
      );
      await _waitUntil(() {
        final current = h.controller.sessionById(session.id);
        return current != null && current.speeches.isNotEmpty;
      });
      await h.controller.cancelRun();
      final stored = h.controller.sessionById(session.id)!;
      expect(stored.runStatus, SessionRunStatus.cancelled);
      expect(stored.failureNote, contains('取消'));
      expect(stored.status, isNot(SessionStatus.awaitingJudgment));
      expect(stored.speeches, isNotEmpty);
      expect(stored.chairReport, isNull);
      expect(h.controller.isBusy, isFalse);
      // 让被取消的生成器里最后一次短延迟自然结束，避免悬挂定时器。
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
  });

  // ── 4. 持久化、重启、模式标识与权力边界 ──────────────────────
  group('持久化、重启、模式标识与权力边界', () {
    test('17 会议记录持久化：模型信息、各轮发言、报告、裁定都落盘且不含密钥', () async {
      final h = await boot();
      await h.controller.setEngineMode(AiEngineMode.realAi);
      final session = await h.controller.createIssue(
        question: '我应该购买哪台电脑？',
        complexityOverride: SessionComplexity.standard,
      );
      await h.controller.waitForRun();
      await h.controller.judgeSession(
        session.id,
        JudgmentType.adopt,
        '先按建议补齐预算约束',
      );

      final loaded = await StorageService().load();
      final stored = loaded!.sessions.firstWhere((s) => s.id == session.id);
      expect(stored.isSimulated, isFalse);
      expect(stored.runStatus, SessionRunStatus.completed);
      expect(stored.aiMeta, isNotNull);
      expect(stored.aiMeta!.model, 'mock-model');
      expect(stored.aiMeta!.baseUrlHost, 'mock.example.com');
      expect(stored.chairReport, isNotNull);
      expect(stored.planReasons, isNotEmpty);
      expect(stored.speeches.any((s) => s.phase == SpeechPhase.crossExam), isTrue);
      expect(stored.judgment!.type, JudgmentType.adopt);
      expect(loaded.engineMode, AiEngineMode.realAi);
      expect(jsonEncode(stored.toJson()).contains(_secret), isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.storageKey)!.contains(_secret), isFalse);
      expect(prefs.getString(AppConstants.aiConfigKey)!.contains(_secret), isFalse);
    });

    test('18 应用重启后历史会议、结构化报告与用户裁定完整恢复', () async {
      final h = await boot();
      await h.controller.setEngineMode(AiEngineMode.realAi);
      final session = await h.controller.createIssue(
        question: '我应该购买哪台电脑？',
        complexityOverride: SessionComplexity.standard,
      );
      await h.controller.waitForRun();
      await h.controller.judgeSession(
        session.id,
        JudgmentType.defer,
        '需要更多证据',
      );

      final restarted = await h.restart();
      final stored = restarted.sessionById(session.id)!;
      expect(stored.status, SessionStatus.judged);
      expect(stored.judgment!.type, JudgmentType.defer);
      expect(stored.judgment!.note, '需要更多证据');
      expect(stored.isSimulated, isFalse);
      expect(stored.chairReport, isNotNull);
      expect(stored.chairReport!.options, isNotEmpty);
      expect(stored.aiMeta!.model, 'mock-model');
      expect(stored.speeches.length, greaterThan(2));
      expect(restarted.engineMode, AiEngineMode.realAi);
      expect(restarted.decisionForSession(session.id), isNotNull);
      expect(
        restarted.decisionForSession(session.id)!.judgment.type,
        JudgmentType.defer,
      );
    });

    test('19 模拟 / 真实模式标识：默认模拟且零请求，显式切换才真实调用', () async {
      final h = await boot();
      expect(h.controller.engineMode, AiEngineMode.simulation);
      final simulated = await h.controller.createIssue(question: '随便聊聊');
      expect(simulated.isSimulated, isTrue);
      expect(simulated.cautions, contains(AppConstants.simulationLabel));
      expect(h.runtime.calls, isEmpty, reason: '模拟议事不发起任何网络请求');

      await h.controller.setEngineMode(AiEngineMode.realAi);
      final real = await h.controller.createIssue(
        question: '随便聊聊',
        complexityOverride: SessionComplexity.simple,
      );
      await h.controller.waitForRun();
      expect(real.isSimulated, isFalse);
      expect(real.cautions, contains(AppConstants.realAiLabel));
      expect(real.cautions, contains(AppConstants.aiDisclosure));
      expect(real.cautions, contains(AppConstants.realVoteDisclaimer));
      expect(real.cautions, contains(AppConstants.powerBoundary));
      expect(h.runtime.calls, isNotEmpty);
      expect(real.rounds, 1);
      expect(h.runtime.ofStage('阶段：交叉质疑'), isEmpty,
          reason: '简单议题不强行辩论');

      final restarted = await h.restart();
      expect(restarted.engineMode, AiEngineMode.realAi);
      expect(restarted.sessionById(simulated.id)!.isSimulated, isTrue);
      expect(restarted.sessionById(real.id)!.isSimulated, isFalse);
      expect(restarted.sessionById(real.id)!.chairReport, isNotNull);
    });

    test('20 用户最终裁定不受 AI 结果覆盖，AI 建议不等于用户决定', () async {
      final gate = Completer<void>();
      final h = await boot();
      h.runtime.chairGate = gate;
      await h.controller.setEngineMode(AiEngineMode.realAi);
      final session = await h.controller.createIssue(
        question: '我应该购买哪台电脑？',
        complexityOverride: SessionComplexity.standard,
      );

      // 在议长汇总阶段、AI 报告产出之前先由用户作出裁定。
      await _waitUntil(
        () => h.controller.currentStage == SessionRunStatus.summarizing,
      );
      await h.controller.judgeSession(
        session.id,
        JudgmentType.reject,
        '我不同意 AI 的建议',
      );
      gate.complete();
      await h.controller.waitForRun();

      final stored = h.controller.sessionById(session.id)!;
      expect(stored.status, SessionStatus.judged);
      expect(stored.judgment!.type, JudgmentType.reject);
      expect(stored.judgment!.note, '我不同意 AI 的建议');
      expect(stored.chairReport, isNull, reason: '裁定后 AI 事件不得改写会议');
      expect(stored.recommendation, isEmpty);
      expect(stored.runStatus, isNot(SessionRunStatus.completed));
      expect(
        h.controller.decisionForSession(session.id)!.judgment.type,
        JudgmentType.reject,
      );

      // 已裁定的会议不会被重试覆盖。
      await h.controller.retrySession(session.id);
      expect(h.controller.sessionById(session.id)!.judgment!.type,
          JudgmentType.reject);
      expect(h.controller.sessionById(session.id)!.status, SessionStatus.judged);
    });
  });
}
