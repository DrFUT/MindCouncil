import 'package:flutter/material.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/features/settings/ai_config_page.dart';
import 'package:mind_council/features/settings/update_page.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

/// 关于主脑议会：版本信息、软件更新入口、数据与隐私边界。
///
/// 更新入口放在这里而不是首页，是为了让「会改变安装包」的动作离日常使用
/// 足够远，避免误触。
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('关于主脑议会')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Text(
                        AppConstants.appName,
                        style: TextStyle(
                          color: AppColors.text,
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(width: 10),
                      TinyTag(
                        'v${AppConstants.version}',
                        color: AppColors.accent,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Mind Council · 个人 AI 决策辅助系统',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SectionHeader('版本与更新'),
            _EntryTile(
              key: const Key('about_update_entry'),
              icon: Icons.system_update_alt,
              title: '软件更新',
              subtitle: '检查正式稳定版 · 下载后校验签名再安装',
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => const UpdatePage()),
              ),
            ),
            const Hairline(),
            _EntryTile(
              icon: Icons.tune,
              title: '模型配置',
              subtitle: 'Base URL / API Key / 连接测试',
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => const AiConfigPage()),
              ),
            ),
            const Hairline(),
            const SectionHeader(
              '数据保存在哪里',
              subtitle: '本版本不上传云端，也没有账号体系',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const <Widget>[
                  _Line('会议、议员、提案、决议与你的裁定只写入本机存储（storageKey 固定为 ${AppConstants.storageKey}）。'),
                  _Line('API Key 单独写入 Android 安全存储，不进入会议记录、不写日志、不导出。'),
                  _Line('卸载应用会删除以上本机数据；应用内更新（覆盖安装）不会删除。'),
                  _Line('App 不上传任何用户数据到发行仓库，发行仓库里只有安装包与校验文件。'),
                ],
              ),
            ),
            const SectionHeader('权力边界'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: InfoBanner(
                '${AppConstants.powerBoundary}\n\n${AppConstants.acceptanceNotice}',
                color: AppColors.amber,
              ),
            ),
            const SectionHeader('发行渠道'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const <Widget>[
                  _Line('公开发行仓库：${UpdateConfig.releasesRepo}', mono: true),
                  _Line('源码仓库：${UpdateConfig.sourceRepo}（私有）', mono: true),
                  _Line('更新接口：${UpdateConfig.latestReleaseApiUrl}', mono: true),
                  _Line('备用清单：${UpdateConfig.stableManifestUrl}', mono: true),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Text(
                '${AppConstants.aiDisclosure}\n\n${AppConstants.voteDisclaimer}',
                style: const TextStyle(
                  color: AppColors.textFaint,
                  fontSize: 11,
                  height: 1.6,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
    leading: Icon(icon, size: 19, color: AppColors.textMuted),
    title: Text(
      title,
      style: const TextStyle(color: AppColors.text, fontSize: 13.5),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(
        subtitle,
        style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
      ),
    ),
    trailing: const Icon(
      Icons.chevron_right,
      color: AppColors.textFaint,
      size: 18,
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.text, {this.mono = false});

  final String text;
  final bool mono;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        color: AppColors.textFaint,
        fontSize: mono ? 10.5 : 11.5,
        height: 1.6,
        fontFamily: mono ? 'monospace' : null,
      ),
    ),
  );
}
