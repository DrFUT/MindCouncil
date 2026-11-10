import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/features/members/member_detail_page.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';
import 'package:mind_council/widgets/mindling_avatar.dart';
import 'package:mind_council/widgets/mindling_meta.dart';

/// 新增自定义议员：名单不是写死的系统结构。
class AddMemberPage extends StatefulWidget {
  const AddMemberPage({super.key});

  @override
  State<AddMemberPage> createState() => _AddMemberPageState();
}

class _AddMemberPageState extends State<AddMemberPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _role = TextEditingController(text: '自定义议员');
  final TextEditingController _domains = TextEditingController();
  final TextEditingController _personality = TextEditingController();
  final TextEditingController _bias = TextEditingController();
  String _artId = 'expert';
  bool _saving = false;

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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('新增自定义议员')),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Text(
                '新议员会加入常设名册，可被自动匹配并参与模拟议事。模型配置仍是占位，不会调用真实 AI。',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12.5,
                  height: 1.6,
                ),
              ),
            ),
            const SectionHeader('基本信息'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: <Widget>[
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
                    decoration: const InputDecoration(
                      labelText: '专业领域（用顿号或逗号分隔）',
                    ),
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
                ],
              ),
            ),
            const SectionHeader('选择像素形象', subtitle: '所有形象均为本地原创素材'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: MindlingMeta.artIds
                    .map(
                      (String artId) => GestureDetector(
                        onTap: () => setState(() => _artId = artId),
                        child: Container(
                          width: 76,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: artId == _artId
                                ? AppColors.accent.withValues(alpha: 0.12)
                                : AppColors.surface,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: artId == _artId
                                  ? AppColors.accent
                                  : AppColors.line,
                            ),
                          ),
                          child: Column(
                            children: <Widget>[
                              MindlingAvatar(artId: artId, size: 44),
                              const SizedBox(height: 4),
                              Text(
                                MindlingMeta.nameOf(artId).split(' · ').first,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: artId == _artId
                                      ? AppColors.accent
                                      : AppColors.textMuted,
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _save(context),
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: Text(_saving ? '正在加入名册…' : '加入议会名册'),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _save(BuildContext context) async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请给新议员起一个名字')));
      return;
    }
    setState(() => _saving = true);
    final council = CouncilScope.of(context);
    final member = await council.addMember(
      name: _name.text.trim(),
      role: _role.text.trim().isEmpty ? '自定义议员' : _role.text.trim(),
      personality: _personality.text.trim(),
      thinkingBias: _bias.text.trim(),
      domains: _domains.text
          .split(RegExp(r'[,，、;；\n]+'))
          .map((String e) => e.trim())
          .where((String e) => e.isNotEmpty)
          .toList(),
      artId: _artId,
    );
    if (!context.mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => MemberDetailPage(memberId: member.id),
      ),
    );
  }
}
