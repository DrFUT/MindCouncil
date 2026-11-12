import 'package:flutter/material.dart';

import 'package:mind_council/features/council/session_detail_page.dart';
import 'package:mind_council/features/create_issue/create_issue_page.dart';
import 'package:mind_council/features/roundtable/roundtable_page.dart';
import 'package:mind_council/features/settings/about_page.dart';
import 'package:mind_council/features/settings/ai_config_page.dart';
import 'package:mind_council/features/settings/update_page.dart';
import 'package:mind_council/features/proposals/proposal_detail_page.dart';
import 'package:mind_council/models/council_session.dart';

/// 页面跳转集中管理，避免各页面重复写路由、也避免循环依赖。
Future<void> openSession(BuildContext context, String sessionId) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => SessionDetailPage(sessionId: sessionId),
    ),
  );
}

/// 2.5D 圆桌议会：同一场会议、同一份持久化记录的另一种呈现方式。
Future<void> openRoundtable(BuildContext context, String sessionId) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => RoundtablePage(
          sessionId: sessionId,
          openDetail: openSession,
        ),
      ),
    );

Future<void> openProposal(BuildContext context, String proposalId) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => ProposalDetailPage(proposalId: proposalId),
    ),
  );
}

Future<void> openAiConfig(BuildContext context) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const AiConfigPage()),
    );

/// 档案 → 关于主脑议会（内部再进「软件更新」）。
Future<void> openAbout(BuildContext context) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const AboutPage()),
    );

Future<void> openUpdate(BuildContext context) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const UpdatePage()),
    );

Future<CouncilSession?> openCreateIssue(BuildContext context) =>
    Navigator.of(context).push<CouncilSession>(
      MaterialPageRoute<CouncilSession>(
        builder: (_) => const CreateIssuePage(),
      ),
    );

/// 创建议题成功后直接进入会议详情，形成完整闭环。
Future<void> createIssueThenOpenSession(BuildContext context) async {
  final session = await openCreateIssue(context);
  if (session != null && context.mounted) {
    await openSession(context, session.id);
  }
}
