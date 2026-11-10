import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/models/proposal.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/services/storage_service.dart';

Future<CouncilController> boot() async {
  final controller = CouncilController();
  await controller.init();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('首次启动播种三个示例会议、七位角色与五项提案', () async {
    final controller = await boot();
    expect(controller.ready, isTrue);
    expect(controller.state.seeded, isTrue);
    expect(controller.state.members.length, 7);
    expect(controller.state.experts.length, 3);
    expect(controller.state.committees.length, 3);
    expect(controller.state.proposals.length, 5);
    expect(controller.state.sessions.length, 3);
    expect(controller.state.decisions.length, 1);
    expect(controller.pendingSessions.length, 2);
  });

  test('模式切换可持久化，且不改写历史会议的模式快照', () async {
    final controller = await boot();
    final before = controller.state.sessions
        .map((CouncilSession s) => s.mode)
        .toList();
    await controller.setMode(InteractionMode.commander);
    expect(controller.state.currentMode, InteractionMode.commander);
    final loaded = await StorageService().load();
    expect(loaded!.currentMode, InteractionMode.commander);
    expect(
      controller.state.sessions.map((CouncilSession s) => s.mode).toList(),
      before,
    );
  });

  test('修改议员档案在 App 重启后仍然存在', () async {
    final first = await boot();
    final member = first.memberById('finance')!;
    final updated = member.copy();
    updated.name = '金衡';
    updated.personality = '改写后的人格描述';
    updated.domains = <String>['审计', '长期成本'];
    updated.thinkingBias = '改写后的思维倾向';
    await first.updateMember(updated);
    await first.toggleMember('life');

    final second = await boot();
    final restored = second.memberById('finance')!;
    expect(restored.name, '金衡');
    expect(restored.personality, '改写后的人格描述');
    expect(restored.domains, <String>['审计', '长期成本']);
    expect(restored.thinkingBias, '改写后的思维倾向');
    expect(second.memberById('life')!.active, isFalse);
  });

  test('暂停议员后不会被自动匹配', () async {
    final controller = await boot();
    await controller.toggleMember('finance');
    final session = await controller.createIssue(question: '我应该购买哪台电脑？');
    expect(session.participantIds, isNot(contains('finance')));
  });

  test('创建议题 → 用户发言 → 裁定 → 归档，重启后完整可见', () async {
    final controller = await boot();
    final session = await controller.createIssue(
      question: '要不要在周末安排一次短途出行？',
      mode: InteractionMode.speaker,
    );
    expect(session.speeches, isNotEmpty);
    expect(session.status, SessionStatus.awaitingJudgment);

    await controller.addUserSpeech(
      session.id,
      '请监察议员先说明数据缺口',
      stance: SpeechStance.summary,
      asChair: true,
    );
    await controller.judgeSession(session.id, JudgmentType.adopt, '先按建议补齐约束');

    final judged = controller.sessionById(session.id)!;
    expect(judged.status, SessionStatus.judged);
    expect(judged.judgment!.type, JudgmentType.adopt);
    expect(judged.speeches.any((s) => s.isUser), isTrue);
    expect(controller.decisionForSession(session.id), isNotNull);

    final restarted = await boot();
    final restored = restarted.sessionById(session.id)!;
    expect(restored.status, SessionStatus.judged);
    expect(restored.judgment!.note, '先按建议补齐约束');
    expect(restored.speeches.any((s) => s.isUser), isTrue);
    expect(
      restarted.decisionForSession(session.id)!.judgment.type,
      JudgmentType.adopt,
    );
    expect(restarted.state.currentMode, InteractionMode.speaker);
  });

  test('用户裁定可以修改，且不会重复生成决议', () async {
    final controller = await boot();
    final pending = controller.pendingSessions.first;
    await controller.judgeSession(pending.id, JudgmentType.reject, '不接受');
    expect(
      controller.state.decisions
          .where((Decision d) => d.sessionId == pending.id)
          .length,
      1,
    );
    await controller.judgeSession(pending.id, JudgmentType.defer, '再等等');
    final decisions = controller.state.decisions
        .where((Decision d) => d.sessionId == pending.id)
        .toList();
    expect(decisions.length, 1);
    expect(decisions.single.judgment.type, JudgmentType.defer);
    expect(controller.sessionById(pending.id)!.judgment!.note, '再等等');
  });

  test('不同会议之间的发言与裁定互不混淆', () async {
    final controller = await boot();
    final a = await controller.createIssue(question: '我应该购买哪台电脑？');
    final b = await controller.createIssue(question: '如何安排下个月的学习计划？');
    await controller.addUserSpeech(a.id, '我的观点属于会议 A');
    await controller.judgeSession(a.id, JudgmentType.adopt, '采纳 A');

    final storedA = controller.sessionById(a.id)!;
    final storedB = controller.sessionById(b.id)!;
    expect(storedA.speeches.any((s) => s.content.contains('会议 A')), isTrue);
    expect(storedB.speeches.any((s) => s.content.contains('会议 A')), isFalse);
    expect(storedA.status, SessionStatus.judged);
    expect(storedB.status, SessionStatus.awaitingJudgment);
    expect(storedB.judgment, isNull);
    expect(storedA.scriptKey, isNot(storedB.scriptKey));
  });

  test('提案状态变化可持久化', () async {
    final controller = await boot();
    final proposal = controller.state.proposals.first;
    await controller.setProposalStatus(
      proposal.id,
      ProposalStatus.rejected,
      note: '用户拒绝',
    );
    final restarted = await boot();
    final restored = restarted.state.proposals.firstWhere(
      (Proposal p) => p.id == proposal.id,
    );
    expect(restored.status, ProposalStatus.rejected);
    expect(restored.note, '用户拒绝');
  });

  test('由提案发起讨论会创建会议并关联提案', () async {
    final controller = await boot();
    final proposal = controller.state.proposals.first;
    final session = await controller.discussProposal(proposal.id);
    final updated = controller.state.proposals.firstWhere(
      (Proposal p) => p.id == proposal.id,
    );
    expect(updated.status, ProposalStatus.discussing);
    expect(updated.sessionId, session.id);
    expect(controller.sessionById(session.id), isNotNull);
  });
}
