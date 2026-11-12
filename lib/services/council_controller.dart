import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:mind_council/core/id_gen.dart';
import 'package:mind_council/data/mock_scripts.dart';
import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/services/interfaces.dart';
import 'package:mind_council/services/mock_council_orchestrator.dart';
import 'package:mind_council/services/mock_deliberation_service.dart';
import 'package:mind_council/services/mock_memory_service.dart';
import 'package:mind_council/services/mock_model_provider.dart';
import 'package:mind_council/services/mock_proposal_service.dart';
import 'package:mind_council/services/storage_service.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/agenda_item.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/services/ai_config_service.dart';
import 'package:mind_council/services/chair_report_parser.dart';
import 'package:mind_council/services/openai_model_provider.dart';
import 'package:mind_council/services/persona_prompts.dart';
import 'package:mind_council/services/real_council_orchestrator.dart';
import 'package:mind_council/services/real_deliberation_service.dart';
import 'package:mind_council/services/secure_store.dart';

/// 应用状态中心。
///
/// UI 只通过 CouncilScope.of(context) 拿到它；所有写操作都会立即落盘，
/// 因此页面切换、App 重启、模式切换都不会丢失会议记录或用户裁定。
class CouncilController extends ChangeNotifier {
  CouncilController({
    StorageService? storage,
    ModelProvider? modelProvider,
    CouncilOrchestrator? orchestrator,
    DeliberationService? deliberation,
    ProposalService? proposalService,
    MemoryService? memoryService,
    AiConfigService? aiConfig,
    OpenAiCompatibleModelProvider? realProvider,
    RealDeliberationService? realDeliberation,
    SecureKeyValueStore? secureStore,
  }) : _storage = storage ?? StorageService(),
       _modelProvider = modelProvider ?? MockModelProvider(),
       _orchestrator = orchestrator ?? MockCouncilOrchestrator(),
       _deliberation = deliberation ?? MockDeliberationService(),
       _proposalService = proposalService ?? MockProposalService(),
       _memory = memoryService ?? MockMemoryService(),
       _aiConfig = aiConfig ?? AiConfigService(secure: secureStore),
       _realProvider = realProvider,
       _realDeliberation = realDeliberation;

  final StorageService _storage;
  final ModelProvider _modelProvider;
  final CouncilOrchestrator _orchestrator;
  final DeliberationService _deliberation;
  final ProposalService _proposalService;
  final MemoryService _memory;
  final AiConfigService _aiConfig;

  OpenAiCompatibleModelProvider? _realProvider;
  RealDeliberationService? _realDeliberation;
  StreamSubscription<DeliberationEvent>? _runSub;
  Completer<void>? _runCompleter;
  final List<Future<void>> _pendingWrites = <Future<void>>[];
  String? _runningSessionId;
  DeliberationEvent? _lastEvent;
  DeliberationPlan? _lastPlan;
  bool _busy = false;

  /// 圆桌议事：只读事件出口。会议逻辑与落盘仍完全由本 Controller 负责，
  /// 视图只订阅事件做呈现，绝不反向驱动真实模型调用。
  final List<void Function(DeliberationEvent)> _runEventListeners =
      <void Function(DeliberationEvent)>[];
  bool _runPaused = false;
  bool _extraResearchRequested = false;

  late AppState state;
  bool _ready = false;
  bool get ready => _ready;

  ModelProvider get modelProvider => _modelProvider;
  bool get isRealAi => _modelProvider.isRealAi;
  String get providerName => _modelProvider.displayName;
  List<ModelOption> get modelOptions => _modelProvider.availableModels();
  String statusExplanation(ProposalStatus status) =>
      _proposalService.statusExplanation(status);

  /// ── v0.2.0 模型配置 / 议事引擎 ─────────────────────────
  AiEngineMode get engineMode => state.engineMode;
  bool get isRealEngine => state.engineMode == AiEngineMode.realAi;
  bool get isBusy => _busy;
  String? get runningSessionId => _runningSessionId;
  DeliberationEvent? get lastEvent => _lastEvent;
  DeliberationPlan? get lastPlan => _lastPlan;
  SessionRunStatus? get currentStage => _lastEvent?.stage;

  Future<AiConfig> aiConfig() => _aiConfig.load();

  Future<AiConfig> saveAiConfig({
    required String baseUrl,
    required String model,
    required String providerLabel,
    String? apiKey,
    int requestTimeoutSeconds = 45,
  }) async {
    final config = await _aiConfig.save(
      baseUrl: baseUrl,
      model: model,
      providerLabel: providerLabel,
      apiKey: apiKey,
      requestTimeoutSeconds: requestTimeoutSeconds,
    );
    notifyListeners();
    return config;
  }

  /// 删除全部配置，包括安全存储中的密钥；同时回到模拟议事，避免误调用。
  Future<void> deleteAiConfig() async {
    _realProvider?.dispose();
    _realProvider = null;
    _realDeliberation = null;
    await _aiConfig.delete();
    state.engineMode = AiEngineMode.simulation;
    await _commit();
  }

  Future<ConnectionTestResult> testConnection() =>
      _ensureRealProvider().testConnection();

  Future<void> setEngineMode(AiEngineMode mode) async {
    state.engineMode = mode;
    await _commit();
  }

  OpenAiCompatibleModelProvider _ensureRealProvider() =>
      _realProvider ??= OpenAiCompatibleModelProvider(config: _aiConfig);

  RealDeliberationService _ensureRealServices() {
    final provider = _ensureRealProvider();
    return _realDeliberation ??= RealDeliberationService(
      provider: provider,
      orchestrator: const RealCouncilOrchestrator(),
      parser: const ChairReportParser(),
    );
  }

  /// 等待当前这场真实议事的所有事件与落盘完成（测试与 UI 均可用）。
  Future<void> waitForRun() async {
    final completer = _runCompleter;
    if (completer != null) await completer.future;
  }

  /// ── 圆桌议事：事件订阅与流程控制 ──────────────────────────
  /// 订阅是只读的：监听器不能修改会议内容，也不能制造假的模型事件。
  void addRunEventListener(void Function(DeliberationEvent) listener) {
    if (!_runEventListeners.contains(listener)) _runEventListeners.add(listener);
  }

  void removeRunEventListener(void Function(DeliberationEvent) listener) {
    _runEventListeners.remove(listener);
  }

  void _emitRunEvent(DeliberationEvent event) {
    for (final listener in List<void Function(DeliberationEvent)>.of(
      _runEventListeners,
    )) {
      listener(event);
    }
  }

  bool get isRunPaused => _runPaused;

  /// 真正暂停会议流程：暂停事件流订阅后，async* 执行器会停在下一次 yield，
  /// 不再发起后续模型调用，也不会有新发言落盘。已经在进行中的那一次
  /// 网络请求仍会自然结束，但它的事件要等恢复后才会被处理。
  Future<void> pauseRun() async {
    if (_runSub == null || _runPaused) return;
    _runSub!.pause();
    _runPaused = true;
    notifyListeners();
  }

  Future<void> resumeRun() async {
    if (_runSub == null || !_runPaused) return;
    _runPaused = false;
    _runSub!.resume();
    notifyListeners();
  }

  /// 追加一轮真实模型研究。由用户在圆桌里主动触发，执行器会在汇总前
  /// 插入一次真实的 provider.chat 调用；绝不伪造研究结果。
  Future<void> requestExtraResearch(String sessionId) async {
    if (_runningSessionId != sessionId || _runSub == null) return;
    if (_extraResearchRequested) return;
    _extraResearchRequested = true;
    notifyListeners();
  }

  /// 用户主动介入：既落盘为一条会议发言，也作为会议事件广播给圆桌视图。
  /// 与既有 `addUserSpeech` 并存，不改变旧页面行为。
  Future<void> recordIntervention(String sessionId, String content) async {
    final session = sessionById(sessionId);
    if (session == null || content.trim().isEmpty) return;
    if (session.status == SessionStatus.judged) return;
    final speech = Speech(
      id: newId('sp'),
      speakerId: 'user',
      speakerName: '你（主动介入）',
      speakerRole: session.mode.userRole,
      phase: SpeechPhase.user,
      stance: SpeechStance.neutral,
      content: content.trim(),
      index: session.speeches.length,
      at: DateTime.now(),
      isUser: true,
      artId: 'expert',
      round: session.rounds,
      interaction: 'user_intervention',
    );
    session.speeches.add(speech);
    await _commit();
    _emitRunEvent(
      DeliberationEvent(
        kind: DeliberationEventKind.userIntervention,
        sessionId: sessionId,
        stage: _lastEvent?.stage ?? session.runStatus,
        speech: speech,
        message: content.trim(),
      ),
    );
  }

  Future<void> init() async {
    // 上次「加密备份导入」若在中途被打断，先把数据恢复成导入前的样子，
    // 再正常加载。这一步必须在 load() 之前，否则会读到写到一半的状态。
    await _storage.recoverJournalIfNeeded();
    final loaded = await _storage.load();
    if (loaded == null || !loaded.seeded || loaded.members.isEmpty) {
      await _bootstrap();
    } else {
      state = loaded;
      if (state.schemaVersion < AppConstants.schemaVersion) {
        state.schemaVersion = AppConstants.schemaVersion;
        await _storage.save(state);
      }
    }
    _ready = true;
    notifyListeners();
  }

  /// 从本地存储重新读取整份状态。
  ///
  /// 只给「加密备份导入」用：导入已经把数据整体换掉，内存里的那份必须跟着换，
  /// 否则界面会继续显示导入前的会议，直到下次冷启动才"突然"变化。
  Future<void> reloadFromStorage() async {
    final loaded = await _storage.load();
    if (loaded == null) return;
    state = loaded;
    notifyListeners();
  }

  Future<void> _commit() async {
    state.lastUpdated = DateTime.now();
    await _storage.save(state);
    notifyListeners();
  }

  /// ── 查询 ────────────────────────────────────────────────
  CouncilMember? memberById(String id) {
    for (final m in state.members) {
      if (m.id == id) return m;
    }
    return null;
  }

  CouncilSession? sessionById(String id) {
    for (final s in state.sessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  Decision? decisionForSession(String sessionId) {
    for (final d in state.decisions) {
      if (d.sessionId == sessionId) return d;
    }
    return null;
  }

  List<CouncilSession> get pendingSessions => state.sessions
      .where((s) => s.status == SessionStatus.awaitingJudgment)
      .toList();

  List<Proposal> get pendingProposals =>
      state.proposals.where((p) => p.status == ProposalStatus.pending).toList();

  List<String> quotesFor(String memberId) {
    final local = <String>[];
    final member = memberById(memberId);
    if (member != null) local.addAll(member.historyQuotes);
    local.addAll(_memory.historicalQuotes(memberId, state.sessions));
    return local;
  }

  String memoryFor(String memberId) {
    final member = memberById(memberId);
    return member == null ? '' : _memory.summaryFor(member);
  }

  String statusFor(String memberId) {
    final member = memberById(memberId);
    return member == null ? '' : _memory.statusFor(member);
  }

  /// ── 模式 ────────────────────────────────────────────────
  /// 只改变当前默认交互方式，不修改任何既有会议的 mode 快照、裁定或授权。
  Future<void> setMode(InteractionMode mode) async {
    state.currentMode = mode;
    await _commit();
  }

  /// ── 议员 ────────────────────────────────────────────────
  Future<void> updateMember(CouncilMember updated) async {
    final i = state.members.indexWhere((m) => m.id == updated.id);
    if (i < 0) return;
    state.members[i] = updated;
    await _commit();
  }

  Future<void> toggleMember(String id) async {
    final m = memberById(id);
    if (m == null) return;
    m.active = !m.active;
    m.visualState = m.active
        ? MemberVisualState.idle
        : MemberVisualState.sleeping;
    m.currentStatus = m.active ? '已恢复 · 可参与议事' : '已暂停 · 不参与议事';
    await _commit();
  }

  Future<void> setMemberVisualState(String id, MemberVisualState visual) async {
    final m = memberById(id);
    if (m == null) return;
    m.visualState = visual;
    await _commit();
  }

  Future<void> setMemberModelConfig(String id, String optionId) async {
    final m = memberById(id);
    if (m == null) return;
    ModelOption? option;
    for (final o in _modelProvider.availableModels()) {
      if (o.id == optionId) {
        option = o;
        break;
      }
    }
    m.modelProvider = option?.name ?? '未配置（占位）';
    m.modelName = option?.id ?? '未配置（占位）';
    await _commit();
  }

  Future<CouncilMember> addMember({
    required String name,
    required String role,
    required String personality,
    required String thinkingBias,
    required List<String> domains,
    required String artId,
  }) async {
    final member = CouncilMember(
      id: newId('mem'),
      name: name,
      role: role,
      domains: domains,
      personality: personality,
      thinkingBias: thinkingBias,
      currentStatus: '新任 · 待机',
      artId: artId,
      isCustom: true,
      memorySummary: '自定义议员，暂无历史记忆（本地模拟）。',
    );
    state.members.add(member);
    await _commit();
    return member;
  }

  /// ── 议题 / 会议 ─────────────────────────────────────────
  /// 创建议题页用于展示「自动匹配结果」，与真实创建走同一套计算。
  List<String> previewMatch(
    String question, {
    required bool autoMatch,
    required List<String> manualIds,
  }) {
    final key = MockScripts.classify(question);
    final preferred = key == MockScripts.generic
        ? _defaultPreferred
        : MockScripts.all[key]!.preferredMemberIds;
    final complexity = _orchestrator.assessComplexity(question, key);
    return _orchestrator.matchMembers(
      question: question,
      members: state.members,
      preferredIds: preferred,
      complexity: complexity,
      autoMatch: autoMatch,
      manualIds: manualIds,
    );
  }

  SessionComplexity previewComplexity(String question) =>
      _orchestrator.assessComplexity(question, MockScripts.classify(question));

  CouncilSession _makeSession(
    String question,
    InteractionMode mode,
    bool autoMatch,
    List<String> manualIds,
    SessionComplexity? complexityOverride,
    DateTime when, {
    String? title,
  }) {
    final matched = previewMatch(
      question,
      autoMatch: autoMatch,
      manualIds: manualIds,
    );
    return _deliberation.createSession(
      sessionId: newId('ses'),
      question: question,
      title: title,
      mode: mode,
      members: state.members,
      experts: state.experts,
      committees: state.committees,
      orchestrator: _orchestrator,
      autoMatch: autoMatch,
      manualIds: manualIds,
      matchedIds: matched,
      complexityOverride: complexityOverride,
      createdAt: when,
    );
  }

  Future<CouncilSession> createIssue({
    required String question,
    InteractionMode? mode,
    bool autoMatch = true,
    List<String> manualIds = const <String>[],
    SessionComplexity? complexityOverride,
  }) async {
    final chosenMode = mode ?? state.currentMode;
    final now = DateTime.now();
    // v0.1.0 的默认路径保持完全不变；只有用户显式切换后才会调用真实模型。
    if (!isRealEngine) {
      final session = _makeSession(
        question,
        chosenMode,
        autoMatch,
        manualIds,
        complexityOverride,
        now,
      );
      state.sessions.insert(0, session);
      state.currentMode = chosenMode;
      await _commit();
      return session;
    }

    final session = _makeRealShell(
      question,
      chosenMode,
      autoMatch,
      manualIds,
      complexityOverride,
      now,
    );
    state.sessions.insert(0, session);
    state.currentMode = chosenMode;
    await _commit();
    await startRealRun(
      session.id,
      question: question,
      mode: chosenMode,
      autoMatch: autoMatch,
      manualIds: manualIds,
      complexityOverride: complexityOverride,
    );
    return session;
  }

  /// 用户作为议员 / 议长发言，追加到会议记录并持久化。
  Future<void> addUserSpeech(
    String sessionId,
    String content, {
    SpeechStance stance = SpeechStance.neutral,
    bool asChair = false,
  }) async {
    final session = sessionById(sessionId);
    if (session == null || content.trim().isEmpty) return;
    session.speeches.add(
      Speech(
        id: newId('sp'),
        speakerId: 'user',
        speakerName: asChair ? '你（议长）' : '你（议会成员）',
        speakerRole: session.mode.userRole,
        phase: SpeechPhase.user,
        stance: stance,
        content: content.trim(),
        index: session.speeches.length,
        at: DateTime.now(),
        isUser: true,
        isChair: asChair,
        artId: 'expert',
      ),
    );
    await _commit();
  }

  /// 大统领模式：下达补充任务，议会以一轮模拟核查回应（不调用真实模型）。
  Future<void> issueDirective(String sessionId, String directive) async {
    final session = sessionById(sessionId);
    if (session == null || directive.trim().isEmpty) return;
    final text = directive.trim();
    final base = session.speeches.length;
    session.speeches.add(
      Speech(
        id: newId('sp'),
        speakerId: 'user',
        speakerName: '你（最高决策者）',
        speakerRole: session.mode.userRole,
        phase: SpeechPhase.user,
        stance: SpeechStance.summary,
        content: '下达任务：$text',
        index: base,
        at: DateTime.now(),
        isUser: true,
        artId: 'expert',
      ),
    );
    session.speeches.add(
      Speech(
        id: newId('sp'),
        speakerId: 'core',
        speakerName: '主脑核心 · 委派议长',
        speakerRole: '议长',
        phase: SpeechPhase.followUp,
        stance: SpeechStance.supplement,
        content: '收到指令。议会已将「$text」列为补充核查项并纳入纪要；本轮由本地脚本生成，未调用真实模型，也未获取任何外部数据。',
        index: base + 1,
        at: DateTime.now(),
        isChair: true,
        artId: 'core',
      ),
    );
    final inspector = memberById('inspector');
    if (inspector != null && inspector.active) {
      session.speeches.add(
        Speech(
          id: newId('sp'),
          speakerId: inspector.id,
          speakerName: inspector.name,
          speakerRole: inspector.role,
          phase: SpeechPhase.followUp,
          stance: SpeechStance.question,
          content: '补充核查项「$text」目前没有可核查依据，建议仅作为待查证项记录，不要写成结论。',
          index: base + 2,
          at: DateTime.now(),
          artId: inspector.artId,
        ),
      );
    }
    await _commit();
  }

  /// ── v0.2.0 真实 AI 议事 ─────────────────────────────────
  CouncilSession _makeRealShell(
    String question,
    InteractionMode mode,
    bool autoMatch,
    List<String> manualIds,
    SessionComplexity? complexityOverride,
    DateTime when,
  ) {
    final plan = const RealCouncilOrchestrator().plan(
      question: question,
      members: state.members,
      experts: state.experts,
      committees: state.committees,
      mode: mode,
      autoMatch: autoMatch,
      manualIds: manualIds,
      complexityOverride: complexityOverride,
    );
    final agenda = <AgendaItem>[
      AgendaItem(
        id: newId('ag'),
        index: 1,
        title: '独立分析',
        note: '每位议员只看到议题本身，独立形成观点',
      ),
      if (plan.rounds >= 2)
        AgendaItem(
          id: newId('ag'),
          index: 2,
          title: '交叉质疑',
          note: '议员针对彼此的依据与假设提出质疑',
        ),
      if (plan.rounds >= 3)
        AgendaItem(
          id: newId('ag'),
          index: 3,
          title: '回应与补充研究',
          note: '允许修正观点，但必须说明原因',
        ),
      AgendaItem(
        id: newId('ag'),
        index: plan.rounds + 1,
        title: '议长汇总',
        note: '结构化报告：共识 / 分歧 / 风险 / 证据缺口 / 方案',
      ),
    ];
    return CouncilSession(
      id: newId('ses'),
      title: question.trim(),
      question: question.trim(),
      mode: mode,
      createdAt: when,
      complexity: plan.complexity,
      rounds: plan.rounds,
      participantIds: List<String>.from(plan.participantIds),
      expertIds: List<String>.from(plan.expertIds),
      committeeIds: plan.committeeId == null
          ? <String>[]
          : <String>[plan.committeeId!],
      agenda: agenda,
      speeches: <Speech>[],
      chairSummary: '',
      dissentNotes: <String>[],
      recommendation: '',
      scriptKey: 'real-ai',
      chairLabel: mode.chairLabel,
      status: SessionStatus.deliberating,
      cautions: <String>[
        AppConstants.realAiLabel,
        AppConstants.aiDisclosure,
        AppConstants.realVoteDisclaimer,
        AppConstants.powerBoundary,
      ],
      isSimulated: false,
      runStatus: SessionRunStatus.preparing,
      planReasons: List<String>.from(plan.reasons),
    );
  }

  /// 异步启动一场真实议事；返回时只表示订阅已建立，会议会随事件逐步落盘。
  Future<void> startRealRun(
    String sessionId, {
    required String question,
    required InteractionMode mode,
    bool autoMatch = true,
    List<String> manualIds = const <String>[],
    SessionComplexity? complexityOverride,
  }) async {
    if (_runSub != null) return;
    final session = sessionById(sessionId);
    if (session == null || session.isSimulated) return;
    final runner = _ensureRealServices();
    final config = await _aiConfig.load();
    session.aiMeta = AiRunMeta(
      providerLabel: config.providerLabel,
      model: config.model,
      baseUrlHost: config.safeHost,
      startedAt: DateTime.now(),
    );
    _busy = true;
    _runningSessionId = sessionId;
    _runCompleter = Completer<void>();
    _lastEvent = null;
    _pendingWrites.clear();
    _runPaused = false;
    _extraResearchRequested = false;
    final stream = runner.run(
      sessionId: sessionId,
      question: question,
      mode: mode,
      members: state.members,
      experts: state.experts,
      committees: state.committees,
      autoMatch: autoMatch,
      manualIds: manualIds,
      complexityOverride: complexityOverride,
      extraResearchGate: () => _extraResearchRequested,
    );
    _runSub = stream.listen(
      _handleRunEvent,
      onError: (Object error) {
        _markFailed(sessionId, '议事过程意外中断，已按未完成记录。');
      },
      onDone: () {
        _finishRun();
      },
    );
    notifyListeners();
  }

  Future<void> _finishRun() async {
    try {
      await Future.wait(List<Future<void>>.from(_pendingWrites));
    } finally {
      _pendingWrites.clear();
      _busy = false;
      _runningSessionId = null;
      _runSub = null;
      _runPaused = false;
      _extraResearchRequested = false;
      if (!(_runCompleter?.isCompleted ?? true)) {
        _runCompleter!.complete();
      }
      notifyListeners();
    }
  }

  void _handleRunEvent(DeliberationEvent event) {
    final session = sessionById(event.sessionId);
    if (session == null) return;
    // 用户裁定是最终决定：一旦裁定，后续 AI 事件不得改写会议内容。
    if (session.status == SessionStatus.judged) return;
    _lastEvent = event;
    if (event.plan != null) _lastPlan = event.plan;
    session.runStatus = event.stage;
    if (event.meta != null) session.aiMeta = event.meta;

    switch (event.kind) {
      case DeliberationEventKind.memberState:
        if (event.memberId != null) {
          final member = memberById(event.memberId!);
          if (member != null) {
            member.visualState =
                event.visualState ?? MemberVisualState.thinking;
          }
        }
        break;
      case DeliberationEventKind.speech:
        if (event.speech != null) {
          session.speeches.add(event.speech!);
          if (event.memberId != null) {
            final member = memberById(event.memberId!);
            if (member != null) {
              member.visualState =
                  event.visualState ?? MemberVisualState.speaking;
            }
          }
          _markAgenda(session, event.speech!.phase);
        }
        break;
      case DeliberationEventKind.vote:
        if (event.vote != null) {
          // 与对应发言一同落盘，供 UI 紧凑展示与议长引用真实投票。
          session.votes.add(event.vote!);
        }
        break;
      case DeliberationEventKind.chairReport:
        if (event.report != null) {
          session.chairReport = event.report;
          session.chairSummary = event.report!.overview;
          session.recommendation = event.report!.recommendation;
        }
        break;
      case DeliberationEventKind.finished:
        session.status = SessionStatus.awaitingJudgment;
        session.runStatus = SessionRunStatus.completed;
        if (event.report != null) {
          session.recommendation = event.report!.recommendation;
          session.chairSummary = event.report!.overview;
        }
        _collectDissent(session, event.report?.unresolved ?? const <String>[]);
        _restoreMembersIdle();
        for (final item in session.agenda) {
          item.done = true;
        }
        break;
      case DeliberationEventKind.failed:
        session.runStatus = SessionRunStatus.failed;
        session.failureNote = event.message ?? '议事未完成。';
        _restoreMembersIdle();
        break;
      case DeliberationEventKind.stage:
      case DeliberationEventKind.userIntervention:
        break;
    }
    _pendingWrites.add(_commit());
    // 圆桌视图只在这里拿到事件：落盘与会议状态更新已经完成，视图不会反写。
    _emitRunEvent(event);
  }

  void _markAgenda(CouncilSession session, SpeechPhase phase) {
    final title = switch (phase) {
      SpeechPhase.independent => '独立分析',
      SpeechPhase.crossExam => '交叉质疑',
      SpeechPhase.followUp => '回应与补充研究',
      SpeechPhase.chairSummary => '议长汇总',
      _ => '',
    };
    if (title.isEmpty) return;
    for (final item in session.agenda) {
      if (item.title == title) item.done = true;
    }
  }

  void _collectDissent(CouncilSession session, List<String> extra) {
    final notes = <String>[
      ...PersonaPrompts.extractDissent(session.speeches),
      ...extra,
    ];
    session.dissentNotes
      ..clear()
      ..addAll(notes.toSet().toList());
  }

  void _restoreMembersIdle() {
    for (final member in state.members) {
      if (member.active) member.visualState = MemberVisualState.idle;
    }
  }

  void _markFailed(String sessionId, String message) {
    final session = sessionById(sessionId);
    if (session == null || session.status == SessionStatus.judged) return;
    session.runStatus = SessionRunStatus.failed;
    session.failureNote = message;
    _restoreMembersIdle();
    _pendingWrites.add(_commit());
  }

  /// 失败后重试同一场会议（保留同一议题与参与者，清空上一轮的残缺输出）。
  Future<void> retrySession(String sessionId) async {
    final session = sessionById(sessionId);
    if (session == null || session.isSimulated) return;
    if (session.status == SessionStatus.judged) return;
    if (_runSub != null) await cancelRun();
    session.speeches.clear();
    session.votes.clear();
    session.dissentNotes.clear();
    session.chairReport = null;
    session.chairSummary = '';
    session.recommendation = '';
    session.failureNote = null;
    session.status = SessionStatus.deliberating;
    session.runStatus = SessionRunStatus.preparing;
    for (final item in session.agenda) {
      item.done = false;
    }
    await _commit();
    await startRealRun(
      sessionId,
      question: session.question,
      mode: session.mode,
      autoMatch: false,
      manualIds: List<String>.from(session.participantIds),
      complexityOverride: session.complexity,
    );
  }

  Future<void> cancelRun({String? note}) async {
    final id = _runningSessionId;
    await _runSub?.cancel();
    _runSub = null;
    if (id != null) {
      final session = sessionById(id);
      if (session != null && session.status != SessionStatus.judged) {
        session.runStatus = SessionRunStatus.cancelled;
        session.failureNote = note ?? '你取消了本次议事；已产生的发言仍保留。';
      }
    }
    _restoreMembersIdle();
    _busy = false;
    _runningSessionId = null;
    _runPaused = false;
    _extraResearchRequested = false;
    try {
      await Future.wait(List<Future<void>>.from(_pendingWrites));
    } finally {
      _pendingWrites.clear();
      if (!(_runCompleter?.isCompleted ?? true)) {
        _runCompleter!.complete();
      }
      await _commit();
    }
  }

  @override
  void dispose() {
    _runSub?.cancel();
    _realProvider?.dispose();
    super.dispose();
  }

  /// ── 裁定 ────────────────────────────────────────────────
  Future<void> judgeSession(
    String sessionId,
    JudgmentType type,
    String note,
  ) async {
    final session = sessionById(sessionId);
    if (session == null) return;
    _applyJudgment(session, type, note, DateTime.now());
    await _commit();
  }

  void _applyJudgment(
    CouncilSession session,
    JudgmentType type,
    String note,
    DateTime when,
  ) {
    final judgment = UserJudgment(type: type, note: note, decidedAt: when);
    session.judgment = judgment;
    session.status = SessionStatus.judged;
    // 裁定可修改：顾问制系统不允许把建议变成不可撤销的决定。
    state.decisions.removeWhere((d) => d.sessionId == session.id);
    state.decisions.insert(
      0,
      Decision(
        id: newId('dec'),
        sessionId: session.id,
        title: session.title,
        mode: session.mode,
        decidedAt: when,
        judgment: judgment,
        recommendation: session.recommendation,
        dissent: List<String>.from(session.dissentNotes),
        participantNames: session.participantIds
            .map((id) => memberById(id)?.name ?? id)
            .toList(),
        scriptKey: session.scriptKey,
      ),
    );
    state.decisions.sort((a, b) => b.decidedAt.compareTo(a.decidedAt));
  }

  /// ── 提案 ────────────────────────────────────────────────
  Future<void> setProposalStatus(
    String proposalId,
    ProposalStatus status, {
    String? note,
  }) async {
    for (final p in state.proposals) {
      if (p.id != proposalId) continue;
      p.status = status;
      if (note != null) p.note = note;
      break;
    }
    await _commit();
  }

  Future<CouncilSession> discussProposal(String proposalId) async {
    Proposal? target;
    for (final p in state.proposals) {
      if (p.id == proposalId) {
        target = p;
        break;
      }
    }
    final question = target?.title ?? '讨论一项提案';
    final session = await createIssue(question: question);
    if (target != null) {
      target.status = ProposalStatus.discussing;
      target.sessionId = session.id;
      target.note = '已发起模拟议事，会议记录见「议会 / 档案」。';
    }
    await _commit();
    return session;
  }

  Future<void> resetAll() async {
    await _storage.clear();
    await _bootstrap();
    notifyListeners();
  }

  /// ── 首次启动种子 ────────────────────────────────────────
  Future<void> _bootstrap() async {
    final now = DateTime.now();
    state = AppState.empty();
    state.currentMode = InteractionMode.councilor;
    state.members = SeedData.members();
    state.experts = SeedData.experts();
    state.committees = SeedData.committees();
    state.proposals = _proposalService.initialProposals();

    // 三个完整案例作为示例会议：一场已裁定（档案可见），两场待裁定（首页可见）。
    final demos = <_DemoSpec>[
      _DemoSpec(
        MockScripts.all[MockScripts.purchase]!.question,
        MockScripts.all[MockScripts.purchase]!.title,
        InteractionMode.councilor,
        SessionComplexity.complex,
        JudgmentType.adopt,
        '认可条件式建议：先补齐预算上限与候选清单，暂不下单。',
        8,
      ),
      _DemoSpec(
        MockScripts.all[MockScripts.study]!.question,
        MockScripts.all[MockScripts.study]!.title,
        InteractionMode.speaker,
        SessionComplexity.standard,
        null,
        '',
        4,
      ),
      _DemoSpec(
        MockScripts.all[MockScripts.life]!.question,
        MockScripts.all[MockScripts.life]!.title,
        InteractionMode.commander,
        SessionComplexity.complex,
        null,
        '',
        1,
      ),
    ];
    for (final demo in demos) {
      final created = now.subtract(Duration(days: demo.daysAgo));
      final session = _makeSession(
        demo.question,
        demo.mode,
        true,
        const <String>[],
        demo.complexity,
        created,
        title: demo.title,
      );
      state.sessions.add(session);
      if (demo.judgment != null) {
        _applyJudgment(
          session,
          demo.judgment!,
          demo.note,
          created.add(const Duration(hours: 2)),
        );
      }
    }
    state.sessions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    state.seeded = true;
    state.lastUpdated = now;
    await _storage.save(state);
  }
}

class _DemoSpec {
  const _DemoSpec(
    this.question,
    this.title,
    this.mode,
    this.complexity,
    this.judgment,
    this.note,
    this.daysAgo,
  );

  final String question;
  final String title;
  final InteractionMode mode;
  final SessionComplexity complexity;
  final JudgmentType? judgment;
  final String note;
  final int daysAgo;
}

/// 自定义议题的默认匹配顺序：与 MockDeliberationService 保持一致。
const List<String> _defaultPreferred = <String>[
  'strategy',
  'finance',
  'life',
  'tech',
  'inspector',
  'social',
];
