import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/app/navigation.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/ai_deliberation.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/services/council_controller.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

/// 议会：当前会议 / 历史会议、模式切换、参与议员与入口。
class CouncilPage extends StatefulWidget {
  const CouncilPage({super.key});

  @override
  State<CouncilPage> createState() => _CouncilPageState();
}

class _CouncilPageState extends State<CouncilPage> {
  bool _showHistory = false;

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final state = council.state;
    final sessions = state.sessions
        .where(
          (CouncilSession s) => _showHistory
              ? s.status == SessionStatus.judged
              : s.status != SessionStatus.judged,
        )
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('议会'),
        actions: <Widget>[
          IconButton(
            tooltip: '进入圆桌议会',
            icon: const Icon(Icons.groups_2_outlined),
            onPressed: () => _openRoundtable(context, council),
          ),
          IconButton(
            tooltip: '模型配置',
            icon: const Icon(Icons.tune_outlined),
            onPressed: () => openAiConfig(context),
          ),
          IconButton(
            tooltip: '发起新议题',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => createIssueThenOpenSession(context),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: <Widget>[
            const SectionHeader('议会模式', subtitle: '切换模式不会修改任何已有会议与裁定'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 17),
              child: ModeSelector(
                current: state.currentMode,
                compact: true,
                onChanged: (InteractionMode mode) {
                  council.setMode(mode);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text(
                state.currentMode.description,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.55,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: InfoBanner(
                council.isRealEngine
                    ? '${AppConstants.realAiLabel}。${AppConstants.aiDisclosure}'
                    : '${AppConstants.simulationLabel}。简单议题快速审议，复杂议题才组织交叉质疑、邀请专家与成立委员会。',
                color: AppColors.accent,
              ),
            ),
            _LiveStatusBlock(council: council),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: Row(
                children: <Widget>[
                  _Segment(
                    label: '当前会议',
                    selected: !_showHistory,
                    onTap: () => setState(() => _showHistory = false),
                  ),
                  const SizedBox(width: 10),
                  _Segment(
                    label: '历史会议',
                    selected: _showHistory,
                    onTap: () => setState(() => _showHistory = true),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            if (sessions.isEmpty)
              EmptyView(
                icon: _showHistory
                    ? Icons.history_toggle_off
                    : Icons.forum_outlined,
                title: _showHistory ? '暂无已裁定会议' : '目前没有进行中的会议',
                subtitle: _showHistory
                    ? '完成裁定后会议会归入历史记录，也可以在「档案」查看。'
                    : '发起一个新议题，议会会立即组织一次模拟议事。',
              )
            else
              for (final session in sessions) ...<Widget>[
                _SessionTile(session: session, council: council),
                const Hairline(),
              ],
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () => createIssueThenOpenSession(context),
                icon: const Icon(Icons.forum_outlined, size: 18),
                label: const Text('发起新会议'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 圆桌入口：优先打开正在进行的会议，否则打开最近一场。
/// 只是换一种方式看同一份 `CouncilSession`，不新建会议、不复制数据。
void _openRoundtable(BuildContext context, CouncilController council) {
  final id = council.runningSessionId ??
      (council.state.sessions.isEmpty ? null : council.state.sessions.first.id);
  if (id == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('还没有会议，先发起一个新议题')),
    );
    return;
  }
  openRoundtable(context, id);
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppColors.accent : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.accent : AppColors.textFaint,
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    ),
  );
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.council});

  final CouncilSession session;
  final CouncilController council;

  @override
  Widget build(BuildContext context) {
    final participants = session.participantIds
        .map((String id) => council.memberById(id))
        .whereType<CouncilMember>()
        .toList();
    return ListTile(
      onTap: () => openSession(context, session.id),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      title: Text(
        session.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.text,
          fontSize: 14.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: <Widget>[
                TinyTag(session.mode.label, color: AppColors.violet),
                TinyTag(session.complexity.shortLabel, color: AppColors.blue),
                TinyTag('${session.rounds} 轮审议', color: AppColors.graphite),
                TinyTag(
                  session.status.label,
                  color: session.status == SessionStatus.judged
                      ? AppColors.accent
                      : AppColors.amber,
                ),
                TinyTag(
                  session.isSimulated
                      ? AppConstants.simulationShort
                      : AppConstants.realAiShort,
                  color: session.isSimulated
                      ? AppColors.textFaint
                      : AppColors.accent,
                ),
                if (!session.isSimulated)
                  TinyTag(session.runStatus.label, color: AppColors.violet),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                for (final member in participants.take(5))
                  Padding(
                    padding: const EdgeInsets.only(right: 2),
                    child: MindlingAvatar(artId: member.artId, size: 28),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    participants.isEmpty
                        ? '暂无参与者'
                        : participants
                              .map((CouncilMember m) => m.name)
                              .join('、'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textFaint,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '${formatWhen(session.createdAt)} · ${session.speeches.length} 条发言 · ${session.chairLabel}',
              style: const TextStyle(
                color: AppColors.textFaint,
                fontSize: 10.5,
              ),
            ),
          ],
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right,
        color: AppColors.textFaint,
        size: 18,
      ),
    );
  }
}

/// 议会页的实时议事状态：阶段、正在思考的议员、模型用量、失败恢复。
/// 所有状态都来自 Controller 的真实事件，不做随机动画。
class _LiveStatusBlock extends StatelessWidget {
  const _LiveStatusBlock({required this.council});

  final CouncilController council;

  @override
  Widget build(BuildContext context) {
    final runningId = council.runningSessionId;
    final running = runningId == null ? null : council.sessionById(runningId);
    final busyMembers = council.state.members
        .where(
          (CouncilMember m) =>
              m.active &&
              (m.visualState == MemberVisualState.thinking ||
                  m.visualState == MemberVisualState.speaking),
        )
        .toList();
    final failed = council.state.sessions
        .where(
          (CouncilSession s) =>
              !s.isSimulated && s.runStatus == SessionRunStatus.failed,
        )
        .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  running == null
                      ? Icons.hub_outlined
                      : Icons.graphic_eq_rounded,
                  size: 17,
                  color: running == null
                      ? AppColors.textFaint
                      : AppColors.accent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    running == null
                        ? '议会待命 · ${council.engineMode.label}'
                        : '当前阶段：${running.runStatus.label}',
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TinyTag(
                  council.isRealEngine
                      ? AppConstants.realAiShort
                      : AppConstants.simulationShort,
                  color: council.isRealEngine
                      ? AppColors.accent
                      : AppColors.textFaint,
                ),
              ],
            ),
            if (running != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                running.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
              if (running.aiMeta != null)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    '模型：${running.aiMeta!.display} · 调用 '
                    '${running.aiMeta!.calls} 次 · 约 ${running.aiMeta!.tokens} Token',
                    style: const TextStyle(
                      color: AppColors.textFaint,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              if (running.runStatus.isActive)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
            ],
            if (busyMembers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: <Widget>[
                    for (final member in busyMembers.take(4))
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: MindlingAvatar(
                          artId: member.artId,
                          state: member.visualState,
                          size: 32,
                        ),
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${busyMembers.map((CouncilMember m) => m.name).join('、')} '
                        '正在${busyMembers.first.visualState.label}…',
                        style: const TextStyle(
                          color: AppColors.accent,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (running?.failureNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: InfoBanner(
                  running!.failureNote!,
                  color: AppColors.coral,
                ),
              ),
            if (running != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openRoundtable(context, running.id),
                  icon: const Icon(Icons.groups_2_outlined, size: 16),
                  label: const Text('进入圆桌议会'),
                ),
              ),
            if (running != null && council.isBusy)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => council.cancelRun(),
                  icon: const Icon(Icons.close, size: 16),
                  label: const Text('取消本次议事'),
                ),
              ),
            if (running == null && failed.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => council.retrySession(failed.first.id),
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text('重新议事：${failed.first.title}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
