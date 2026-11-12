import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/data/seed_data.dart';
import 'package:mind_council/features/roundtable/roundtable_decision.dart';
import 'package:mind_council/features/roundtable/roundtable_page.dart';
import 'package:mind_council/features/roundtable/roundtable_scene.dart';
import 'package:mind_council/features/roundtable/roundtable_seats.dart';
import 'package:mind_council/features/roundtable/roundtable_state.dart';
import 'package:mind_council/features/roundtable/roundtable_timeline.dart';
import 'package:mind_council/features/roundtable/roundtable_vote_view.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/speech.dart';
import 'package:mind_council/models/vote_record.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/theme/app_theme.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';
import 'package:mind_council/widgets/speech_card.dart';

Future<CouncilController> boot() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final c = CouncilController();
  await c.init();
  return c;
}

Widget wrap(CouncilController c, Widget child) => CouncilScope(
  controller: c,
  child: MaterialApp(
    theme: buildMindCouncilTheme(),
    home: child,
  ),
);

Future<void> useTallScreen(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

RoundtableTimeline seededTimeline() => RoundtableTimeline(
  seats: RoundtableSeating.assign(
    participantIds: const <String>[
      'finance',
      'strategy',
      'life',
      'tech',
      'inspector',
      'social',
    ],
    members: SeedData.members(),
  ),
);

VoteRecord vote(String id, VoteStance stance) => VoteRecord(
  memberId: id,
  speechId: 'sp-$id',
  rawResponse: '{}',
  memberName: id,
  vote: stance,
);

Speech speech(String id, String memberId) => Speech(
  id: id,
  speakerId: memberId,
  speakerName: memberId,
  speakerRole: '议员',
  phase: SpeechPhase.independent,
  stance: SpeechStance.neutral,
  content: '这是一条由模型生成的发言，用来验证圆桌呈现。',
  index: 0,
  at: DateTime(2026, 11, 12),
  artId: memberId,
  round: 1,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('圆桌场景 UI', () {
    testWidgets('场景同时显示六位常设议员与开放发言区，不出现第七席', (
      WidgetTester tester,
    ) async {
      await useTallScreen(tester);
      final t = seededTimeline();
      t.ingest(DeliberationEvent(
        kind: DeliberationEventKind.speech,
        sessionId: 's',
        stage: SessionRunStatus.independent,
        memberId: 'finance',
        speech: speech('sp1', 'finance'),
      ));
      await tester.pumpWidget(wrap(await boot(), Scaffold(
        body: SizedBox(
          height: 420,
          width: 400,
          child: RoundtableScene(scene: t.scene),
        ),
      )));
      await tester.pump();
      for (final id in RoundtableSeating.standingIds) {
        expect(find.byKey(ValueKey<String>('roundtable-seat-$id')), findsOneWidget);
      }
      expect(find.byType(MindlingAvatar), findsNWidgets(6));
      expect(find.byType(CustomPaint), findsWidgets);
      expect(find.text('开放发言区 · 不设第七席'), findsOneWidget);
      t.dispose();
    });

    testWidgets('当前发言者聚焦、其他人进入聆听状态', (
      WidgetTester tester,
    ) async {
      final t = seededTimeline();
      t.ingest(DeliberationEvent(
        kind: DeliberationEventKind.speech,
        sessionId: 's',
        stage: SessionRunStatus.independent,
        memberId: 'tech',
        speech: speech('sp1', 'tech'),
      ));
      for (var i = 0; i < 10 && t.scene.cue?.kind != RtCueKind.speaking; i++) {
        t.tick(const Duration(seconds: 1));
      }
      expect(t.scene.seatOf('tech')!.pose, RoundtablePose.speaking);
      expect(t.scene.seatOf('finance')!.pose, RoundtablePose.listening);
      await tester.pumpWidget(wrap(await boot(), Scaffold(
        body: SizedBox(
          height: 420,
          width: 400,
          child: RoundtableScene(scene: t.scene),
        ),
      )));
      await tester.pump();
      expect(find.text('发言中'), findsOneWidget);
      t.dispose();
    });

    testWidgets('All 表决：逐席亮起并明确不是用户的最终决定', (
      WidgetTester tester,
    ) async {
      await useTallScreen(tester);
      final t = seededTimeline();
      for (final e in <(String, VoteStance)>[
        ('finance', VoteStance.support),
        ('tech', VoteStance.oppose),
        ('life', VoteStance.abstain),
        ('inspector', VoteStance.uncertain),
      ]) {
        t.ingest(DeliberationEvent(
          kind: DeliberationEventKind.vote,
          sessionId: 's',
          stage: SessionRunStatus.independent,
          vote: vote(e.$1, e.$2),
        ));
      }
      t.ingest(const DeliberationEvent(
        kind: DeliberationEventKind.chairReport,
        sessionId: 's',
        stage: SessionRunStatus.summarizing,
      ));
      for (var i = 0; i < 10 && t.scene.cue?.kind != RtCueKind.voteReveal; i++) {
        t.tick(const Duration(seconds: 1));
      }
      final controller = await boot();
      Widget board() => wrap(controller, Scaffold(
        body: SingleChildScrollView(
          child: RoundtableVoteBoard(scene: t.scene),
        ),
      ));
      await tester.pumpWidget(board());
      await tester.pump();
      expect(find.textContaining('不是你的最终决定'), findsOneWidget);
      expect(find.textContaining('依次亮起'), findsOneWidget);
      expect(find.text('待亮起'), findsWidgets);
      expect(find.text('赞成'), findsOneWidget);

      for (var i = 0; i < 20 && t.scene.cue?.kind != RtCueKind.voteSummary; i++) {
        t.tick(const Duration(seconds: 1));
      }
      await tester.pumpWidget(board());
      await tester.pump();
      expect(find.textContaining('已全部亮起'), findsOneWidget);
      expect(find.text('支持 1'), findsOneWidget);
      expect(find.text('反对 1'), findsOneWidget);
      expect(find.text('弃权 1'), findsOneWidget);
      expect(find.text('保留意见 1'), findsOneWidget);
      t.dispose();
    });
  });

  group('圆桌页面与用户控制', () {
    testWidgets('页面复用已有会议记录，展示六席、阶段与控制条', (
      WidgetTester tester,
    ) async {
      await useTallScreen(tester);
      final controller = await boot();
      final id = controller.state.sessions.first.id;
      await tester.pumpWidget(wrap(controller, RoundtablePage(sessionId: id)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('圆桌议会'), findsWidgets);
      expect(find.byType(MindlingAvatar), findsNWidgets(6));
      expect(find.text('暂停'), findsOneWidget);
      expect(find.text('跳过视觉'), findsOneWidget);
      expect(find.text('主动介入'), findsOneWidget);
      expect(find.text('决议报告 / 档案'), findsOneWidget);
    });

    testWidgets('暂停 / 继续与加速真实改变呈现状态', (
      WidgetTester tester,
    ) async {
      await useTallScreen(tester);
      final controller = await boot();
      final id = controller.state.sessions.first.id;
      await tester.pumpWidget(wrap(controller, RoundtablePage(sessionId: id)));
      await tester.pump();
      await tester.tap(find.text('暂停'));
      await tester.pump();
      expect(find.text('继续'), findsOneWidget);
      expect(find.text('已暂停'), findsOneWidget);
      await tester.tap(find.text('1×'));
      await tester.pump();
      expect(find.text('2×'), findsWidgets);
      await tester.tap(find.text('继续'));
      await tester.pump();
      expect(find.text('暂停'), findsOneWidget);
      await tester.tap(find.text('跳过视觉'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('决议报告入口可打开两层内容，并写明决议不等于执行', (
      WidgetTester tester,
    ) async {
      await useTallScreen(tester);
      final controller = await boot();
      final id = controller.state.sessions.first.id;
      await tester.pumpWidget(wrap(controller, RoundtablePage(sessionId: id)));
      await tester.pump();
      await tester.tap(find.text('决议报告 / 档案'));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('会议结束 · 决议报告与完整档案'), findsOneWidget);
      expect(find.text('决议报告'), findsOneWidget);
      expect(find.text('完整会议档案'), findsOneWidget);
      expect(find.textContaining('不等于执行'), findsWidgets);
    });

    testWidgets('完整会议档案标签保留原始发言与结构化表决', (
      WidgetTester tester,
    ) async {
      await useTallScreen(tester);
      final controller = await boot();
      final session = controller.state.sessions.first;
      await tester.pumpWidget(wrap(
        controller,
        Scaffold(
          body: RoundtableDecisionSheet(
            session: session,
            onOpenDetail: () {},
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('决议报告'), findsOneWidget);
      await tester.tap(find.byType(Tab).at(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('完整议事记录（原始发言，不做删减）'), findsOneWidget);
      expect(find.byType(SpeechCard), findsWidgets);
      expect(find.textContaining('不等于执行'), findsWidgets);
    });
  });

  group('性能检查（逻辑层）', () {
    test('200 个会议事件的时间线重建保持在毫秒级', () {
      final t = seededTimeline();
      for (var i = 0; i < 60; i++) {
        t.ingest(DeliberationEvent(
          kind: DeliberationEventKind.speech,
          sessionId: 's',
          stage: SessionRunStatus.crossExam,
          memberId: 'finance',
          speech: speech('sp$i', 'finance'),
        ));
      }
      expect(t.cues.length, greaterThanOrEqualTo(180));
      final stopwatch = Stopwatch()..start();
      for (var i = 0; i < 50; i++) {
        t.tick(const Duration(milliseconds: 100));
      }
      stopwatch.stop();
      expect(stopwatch.elapsedMilliseconds, lessThan(1000),
          reason: '时间线每拍从头重放不应成为帧率瓶颈');
      t.dispose();
    });

    test('场景重绘键在纯时间推进时保持不变', () {
      final t = seededTimeline();
      t.ingest(DeliberationEvent(
        kind: DeliberationEventKind.speech,
        sessionId: 's',
        stage: SessionRunStatus.independent,
        memberId: 'finance',
        speech: speech('sp1', 'finance'),
      ));
      String key() => <Object?>[
        t.scene.phase,
        t.scene.activeSpeakerId,
        t.scene.revealedVotes,
        for (final s in t.scene.seats) <Object?>[s.pose, s.stance, s.present],
      ].toString();
      final before = key();
      t.tick(const Duration(milliseconds: 100));
      expect(key(), before, reason: '逐字显现不应触发大厅重绘');
      t.dispose();
    });
  });
}
