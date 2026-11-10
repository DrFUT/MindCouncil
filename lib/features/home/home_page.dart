import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/app/navigation.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/features/archive/decision_detail_page.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/decision.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';
import 'package:mind_council/widgets/mindling_meta.dart';

/// 首页：一眼看清议会状态、需要自己处理的事、以及可以做什么。
/// 刻意不做成数据仪表盘：用「待办列表 + 最近记录」而不是统计图表。
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = CouncilScope.of(context);
    final state = controller.state;
    final pendingSessions = controller.pendingSessions;
    final pendingProposals = controller.pendingProposals;
    final recentSessions = state.sessions.take(3).toList();
    final recentDecisions = state.decisions.take(2).toList();

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 30),
          children: <Widget>[
            const _Header(),
            const _EngineEntryCard(),
            _WelcomeCard(
              pendingSessions: pendingSessions.length,
              pendingProposals: pendingProposals.length,
            ),
            const SizedBox(height: 6),
            SectionHeader(
              '当前交互模式',
              action: TextButton(
                onPressed: () => _showModeRules(context),
                child: const Text('规则说明', style: TextStyle(fontSize: 12)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 17),
              child: ModeSelector(
                current: state.currentMode,
                onChanged: (InteractionMode mode) {
                  controller.setMode(mode);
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
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: FilledButton.icon(
                onPressed: () => createIssueThenOpenSession(context),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('发起新议题'),
              ),
            ),
            const SectionHeader('需要你处理', subtitle: '议会只提供建议，最终决定权始终属于你'),
            if (pendingSessions.isEmpty && pendingProposals.isEmpty)
              const EmptyView(
                icon: Icons.check_circle_outline,
                title: '暂时没有待办',
                subtitle: '议会正在待命。发起一个新议题，就可以开始一次完整议事。',
              )
            else ...<Widget>[
              for (final session in pendingSessions.take(3))
                _TaskTile(
                  icon: Icons.gavel_outlined,
                  color: AppColors.amber,
                  title: session.title,
                  subtitle:
                      '${session.mode.label} · 待你裁定 · ${session.complexity.shortLabel}议题',
                  onTap: () => openSession(context, session.id),
                ),
              for (final proposal in pendingProposals.take(2))
                _TaskTile(
                  icon: Icons.lightbulb_outline,
                  color: AppColors.accent,
                  title: proposal.title,
                  subtitle: '提案待审阅 · ${proposal.source}',
                  onTap: () => openProposal(context, proposal.id),
                ),
            ],
            const SectionHeader('最近会议', subtitle: '模拟议事与真实 AI 会议均在此留档'),
            if (recentSessions.isEmpty)
              const EmptyView(title: '暂无会议', subtitle: '发起议题后会议会出现在这里。')
            else
              for (final session in recentSessions)
                _SessionRow(
                  session: session,
                  memberNames: session.participantIds
                      .take(4)
                      .map((String id) => controller.memberById(id)?.name ?? id)
                      .toList(),
                  onTap: () => openSession(context, session.id),
                ),
            const SectionHeader('近期重要决议', subtitle: '用户裁定与保留意见一并归档'),
            if (recentDecisions.isEmpty)
              const EmptyView(title: '暂无决议', subtitle: '完成裁定后，决议会写入档案。')
            else
              for (final decision in recentDecisions)
                _DecisionRow(
                  decision: decision,
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          DecisionDetailPage(decisionId: decision.id),
                    ),
                  ),
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const InfoBanner(
                    AppConstants.powerBoundary,
                    color: AppColors.amber,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${AppConstants.appNameEn} v${AppConstants.version} · 本地模拟原型 · 数据仅保存在本机',
                    style: const TextStyle(
                      color: AppColors.textFaint,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(20, 20, 20, 16),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'MIND COUNCIL',
                style: TextStyle(
                  color: AppColors.textFaint,
                  fontSize: 10,
                  letterSpacing: 2.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 4),
              Text(
                '主脑议会',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
        SimulationBadge(),
      ],
    ),
  );
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({
    required this.pendingSessions,
    required this.pendingProposals,
  });

  final int pendingSessions;
  final int pendingProposals;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 20),
    padding: const EdgeInsets.fromLTRB(18, 18, 12, 18),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.lineSoft),
    ),
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '欢迎回来',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                pendingSessions == 0
                    ? '议会待命，没有待裁定的会议。'
                    : '有 $pendingSessions 场会议等待你的最终裁定。',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$pendingProposals 项提案待审阅 · ${pendingSessions + pendingProposals} 件事需要你处理',
                style: const TextStyle(
                  color: AppColors.textFaint,
                  fontSize: 11.5,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const BreathingMindling(
          artId: 'core',
          state: MemberVisualState.idle,
          size: 88,
        ),
      ],
    ),
  );
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
    leading: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, color: color, size: 19),
    ),
    title: Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: AppColors.text,
        fontSize: 13.5,
        height: 1.4,
      ),
    ),
    subtitle: Text(
      subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
    ),
    trailing: const Icon(
      Icons.chevron_right,
      color: AppColors.textFaint,
      size: 18,
    ),
  );
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.session,
    required this.memberNames,
    required this.onTap,
  });

  final CouncilSession session;
  final List<String> memberNames;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
    title: Text(
      session.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: AppColors.text,
        fontSize: 13.5,
        height: 1.4,
      ),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '${session.mode.shortLabel} · ${session.complexity.shortLabel} · ${relativeWhen(session.createdAt, DateTime.now())} · ${session.status.label}',
            style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            memberNames.isEmpty ? '暂无参与者' : '参与：${memberNames.join('、')}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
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

class _DecisionRow extends StatelessWidget {
  const _DecisionRow({required this.decision, required this.onTap});

  final Decision decision;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
    leading: Icon(
      decision.judgment.type == JudgmentType.adopt
          ? Icons.check_circle_outline
          : decision.judgment.type == JudgmentType.reject
          ? Icons.cancel_outlined
          : Icons.pause_circle_outline,
      color: decision.judgment.type == JudgmentType.adopt
          ? AppColors.accent
          : decision.judgment.type == JudgmentType.reject
          ? AppColors.coral
          : AppColors.amber,
      size: 20,
    ),
    title: Text(
      decision.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: AppColors.text, fontSize: 13.5),
    ),
    subtitle: Text(
      '${decision.judgment.type.shortLabel} · ${decision.mode.label} · ${formatDay(decision.decidedAt)}',
      style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
    ),
    trailing: const Icon(
      Icons.chevron_right,
      color: AppColors.textFaint,
      size: 18,
    ),
  );
}

void _showModeRules(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              '三种交互模式',
              style: TextStyle(
                color: AppColors.text,
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '模式只是交互规则。切换不会修改已有决议、数据授权或现实执行权限。',
              style: TextStyle(
                color: AppColors.textFaint,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            for (final mode in InteractionMode.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: TinyTag(
                        mode.label,
                        color: MindlingMeta.accentOf('core'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        mode.description,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 12.5,
                          height: 1.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// 首页的模型配置入口 + 当前引擎标识（不改变五个底部导航）。
class _EngineEntryCard extends StatelessWidget {
  const _EngineEntryCard();

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final real = council.isRealEngine;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: GestureDetector(
        onTap: () => openAiConfig(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: real
                  ? AppColors.accent.withValues(alpha: 0.45)
                  : AppColors.line,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                real ? Icons.auto_awesome_outlined : Icons.science_outlined,
                size: 19,
                color: real ? AppColors.accent : AppColors.textFaint,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '议事引擎：${council.engineMode.label}',
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      real
                          ? '真实模型调用中 · 点击配置或切回模拟'
                          : '离线脚本 · 点击配置真实 AI',
                      style: const TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.settings_outlined,
                size: 18,
                color: AppColors.textFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
