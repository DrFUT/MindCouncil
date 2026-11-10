import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/models/council_member.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';
import 'package:mind_council/widgets/mindling_meta.dart';

/// 议员独立档案：像素形象、人格、领域、状态、模型占位、记忆与历史发言。
class MemberDetailPage extends StatelessWidget {
  const MemberDetailPage({super.key, required this.memberId});

  final String memberId;

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    final member = council.memberById(memberId);
    if (member == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('议员档案')),
        body: const Center(
          child: Text('议员不存在', style: TextStyle(color: AppColors.textMuted)),
        ),
      );
    }

    String selectedModel = 'mock-script';
    for (final option in council.modelOptions) {
      if (option.id == member.modelName) {
        selectedModel = option.id;
        break;
      }
    }
    final quotes = council.quotesFor(member.id);

    return Scaffold(
      appBar: AppBar(
        title: const Text('议员档案'),
        actions: <Widget>[
          TextButton(
            onPressed: () async {
              await council.toggleMember(member.id);
            },
            child: Text(
              member.active ? '暂停' : '恢复',
              style: TextStyle(
                color: member.active ? AppColors.coral : AppColors.accent,
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: <Widget>[
            const SizedBox(height: 18),
            Center(
              child: BreathingMindling(
                artId: member.artId,
                state: member.active
                    ? member.visualState
                    : MemberVisualState.sleeping,
                size: 116,
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                '${member.name} · ${member.role}',
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Center(
              child: Text(
                MindlingMeta.formOf(member.artId),
                style: const TextStyle(
                  color: AppColors.textFaint,
                  fontSize: 11.5,
                ),
              ),
            ),
            const SizedBox(height: 14),
            const SectionHeader('视觉状态', subtitle: '切换可查看该角色的 7 种本地像素表情'),
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: MemberVisualState.values
                    .map(
                      (MemberVisualState state) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            state.label,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: member.visualState == state,
                          selectedColor: AppColors.accentDim,
                          onSelected: (bool _) =>
                              council.setMemberVisualState(member.id, state),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: OutlinedButton.icon(
                onPressed: () async {
                  final updated = await showModalBottomSheet<CouncilMember>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => _EditMemberSheet(member: member),
                  );
                  if (updated != null) {
                    await council.updateMember(updated);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('议员档案已保存，重启后仍然保留')),
                    );
                  }
                },
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('编辑档案'),
              ),
            ),
            const SectionHeader('专业领域'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  for (final domain in member.domains)
                    TinyTag(domain, color: MindlingMeta.accentOf(member.artId)),
                  if (member.domains.isEmpty)
                    const Text(
                      '未设定',
                      style: TextStyle(
                        color: AppColors.textFaint,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            const SectionHeader('人格介绍'),
            _Body(member.personality),
            const SectionHeader('思维倾向'),
            _Body(member.thinkingBias),
            const SectionHeader('当前状态'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: InfoBanner(
                council.statusFor(member.id),
                color: member.active ? AppColors.accent : AppColors.graphite,
              ),
            ),
            const SectionHeader('模型配置', subtitle: '仅本地占位配置；本版本不会发起任何 API 调用'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.line),
                ),
                child: DropdownButton<String>(
                  value: selectedModel,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  dropdownColor: AppColors.surfaceRaised,
                  style: const TextStyle(color: AppColors.text, fontSize: 13),
                  items: council.modelOptions
                      .map(
                        (option) => DropdownMenuItem<String>(
                          value: option.id,
                          child: Text(
                            option.name,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (String? id) {
                    if (id != null) council.setMemberModelConfig(member.id, id);
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: InfoBanner(
                '当前供应商：${council.providerName}。${council.isRealAi ? '' : '本原型未接入真实模型，所有议事内容都由本地脚本生成。'}',
                color: AppColors.amber,
              ),
            ),
            const SectionHeader(
              '记忆摘要',
              subtitle: '由 MemoryService 的 Mock 实现提供',
            ),
            _Body(council.memoryFor(member.id)),
            SectionHeader('历史发言 · ${quotes.length}'),
            if (quotes.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  '暂无历史发言记录。',
                  style: TextStyle(color: AppColors.textFaint, fontSize: 12),
                ),
              )
            else
              for (final quote in quotes)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Icon(
                        Icons.format_quote,
                        color: AppColors.textFaint,
                        size: 15,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          quote,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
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
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Text(
      text.isEmpty ? '暂无内容，可在「编辑档案」中补充。' : text,
      style: const TextStyle(
        color: AppColors.textMuted,
        fontSize: 13,
        height: 1.7,
      ),
    ),
  );
}

class _EditMemberSheet extends StatefulWidget {
  const _EditMemberSheet({required this.member});

  final CouncilMember member;

  @override
  State<_EditMemberSheet> createState() => _EditMemberSheetState();
}

class _EditMemberSheetState extends State<_EditMemberSheet> {
  late final TextEditingController _name;
  late final TextEditingController _role;
  late final TextEditingController _domains;
  late final TextEditingController _personality;
  late final TextEditingController _bias;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.member.name);
    _role = TextEditingController(text: widget.member.role);
    _domains = TextEditingController(text: widget.member.domains.join('、'));
    _personality = TextEditingController(text: widget.member.personality);
    _bias = TextEditingController(text: widget.member.thinkingBias);
  }

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    _domains.dispose();
    _personality.dispose();
    _bias.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.of(context).viewInsets.bottom + 24,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '编辑议员档案',
            style: TextStyle(
              color: AppColors.text,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: '姓名'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _role,
            decoration: const InputDecoration(labelText: '职位'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _domains,
            decoration: const InputDecoration(labelText: '专业领域（用顿号或逗号分隔）'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _personality,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '人格介绍'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _bias,
            maxLines: 2,
            decoration: const InputDecoration(labelText: '思维倾向'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              final updated = widget.member.copy();
              if (_name.text.trim().isNotEmpty) {
                updated.name = _name.text.trim();
              }
              if (_role.text.trim().isNotEmpty) {
                updated.role = _role.text.trim();
              }
              updated.personality = _personality.text.trim();
              updated.thinkingBias = _bias.text.trim();
              updated.domains = _domains.text
                  .split(RegExp(r'[,，、;；\n]+'))
                  .map((String e) => e.trim())
                  .where((String e) => e.isNotEmpty)
                  .toList();
              Navigator.of(context).pop<CouncilMember>(updated);
            },
            child: const Text('保存修改'),
          ),
        ],
      ),
    ),
  );
}
