import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/models/council_session.dart';
import 'package:mind_council/models/interaction_mode.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';

/// 创建议题：输入任意问题 → 选模式 → 自动/手动匹配议员 → 生成模拟会议。
class CreateIssuePage extends StatefulWidget {
  const CreateIssuePage({super.key});

  @override
  State<CreateIssuePage> createState() => _CreateIssuePageState();
}

class _CreateIssuePageState extends State<CreateIssuePage> {
  final TextEditingController _textController = TextEditingController();
  InteractionMode _mode = InteractionMode.councilor;
  bool _modeInitialized = false;
  bool _autoMatch = true;
  bool _submitting = false;
  final Set<String> _manualIds = <String>{};

  static const List<String> _examples = <String>[
    MockScriptsSample.purchaseQuestion,
    MockScriptsSample.studyQuestion,
    MockScriptsSample.lifeQuestion,
    '帮我把这周的开支整理成一份复盘',
    '要不要换一份工作？同时考虑收入、通勤和长期发展',
  ];

  @override
  void initState() {
    super.initState();
    _textController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    if (!_modeInitialized) {
      _mode = council.state.currentMode;
      _modeInitialized = true;
    }
    final question = _textController.text.trim();
    final matched = council.previewMatch(
      question.isEmpty ? '议题' : question,
      autoMatch: _autoMatch,
      manualIds: _manualIds.toList(),
    );
    final complexity = council.previewComplexity(
      question.isEmpty ? '议题' : question,
    );
    final activeMembers = council.state.members
        .where((CouncilMember m) => m.active && !m.isCore)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('创建议题'),
        actions: const <Widget>[
          Padding(
            padding: EdgeInsets.only(right: 18),
            child: Center(child: SimulationBadge()),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 18),
                child: Text(
                  '向议会提出任何想讨论的问题。生活、学习、工作、消费、科技、人际关系、旅行与规划都可以。',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                    height: 1.6,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  controller: _textController,
                  maxLines: 5,
                  minLines: 4,
                  style: const TextStyle(color: AppColors.text, fontSize: 14),
                  decoration: const InputDecoration(
                    hintText: '例如：我应该购买哪台电脑？',
                    alignLabelWithHint: true,
                  ),
                ),
              ),
              const SectionHeader('试试这些示例', subtitle: '点击填入，可再修改'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _examples
                      .map(
                        (String example) => ActionChip(
                          label: Text(
                            example.length > 18
                                ? '${example.substring(0, 18)}…'
                                : example,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          onPressed: () => _textController.text = example,
                        ),
                      )
                      .toList(),
                ),
              ),
              const SectionHeader('选择交互模式'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 17),
                child: ModeSelector(
                  current: _mode,
                  onChanged: (InteractionMode mode) =>
                      setState(() => _mode = mode),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                child: Text(
                  _mode.description,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                    height: 1.55,
                  ),
                ),
              ),
              const SectionHeader('参与议员', subtitle: '议会根据议题动态召集；暂停的议员不会被匹配'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '自动匹配议员',
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                    Switch(
                      value: _autoMatch,
                      onChanged: (bool value) {
                        setState(() {
                          _autoMatch = value;
                          if (!value && _manualIds.isEmpty) {
                            _manualIds.addAll(matched);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),
              if (!_autoMatch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
                  child: Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: activeMembers
                        .map(
                          (CouncilMember m) => FilterChip(
                            label: Text(
                              '${m.name} · ${m.role}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: _manualIds.contains(m.id),
                            selectedColor: AppColors.accentDim,
                            checkmarkColor: AppColors.accent,
                            onSelected: (bool selected) {
                              setState(() {
                                if (selected) {
                                  _manualIds.add(m.id);
                                } else {
                                  _manualIds.remove(m.id);
                                }
                              });
                            },
                          ),
                        )
                        .toList(),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Row(
                  children: <Widget>[
                    const Text(
                      '本次预计：',
                      style: TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 12,
                      ),
                    ),
                    TinyTag(complexity.label, color: AppColors.blue),
                    const SizedBox(width: 8),
                    Text(
                      '${matched.length} 位议员参与',
                      style: const TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: matched.map((String id) {
                    final member = council.memberById(id);
                    if (member == null) return const SizedBox.shrink();
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        MindlingAvatar(artId: member.artId, size: 30),
                        const SizedBox(width: 4),
                        Text(
                          member.name,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: FilledButton.icon(
                  onPressed: _submitting ? null : () => _submit(context),
                  icon: _submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(_submitting ? '正在召集议会…' : '提交议题并召开会议'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                child: InfoBanner(
                  '${AppConstants.simulationLabel}。${AppConstants.powerBoundary}',
                  color: AppColors.amber,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit(BuildContext context) async {
    final question = _textController.text.trim();
    if (question.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先写下你想讨论的问题')));
      return;
    }
    setState(() => _submitting = true);
    final council = CouncilScope.of(context);
    final session = await council.createIssue(
      question: question,
      mode: _mode,
      autoMatch: _autoMatch,
      manualIds: _manualIds.toList(),
    );
    if (!context.mounted) return;
    setState(() => _submitting = false);
    Navigator.of(context).pop<CouncilSession>(session);
  }
}

/// 三个完整案例的题面，供示例按钮使用。
class MockScriptsSample {
  static const String purchaseQuestion = '我应该购买哪台电脑？主要用来写代码和日常办公，偶尔带出门。';
  static const String studyQuestion = '如何安排下个月的学习计划？想提高英语口语，但工作日时间不固定。';
  static const String lifeQuestion = '我应该去哪里旅行？想找个不太累的地方，但预算还没定。';
}
