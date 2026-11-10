import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/models/app_state.dart';
import 'package:mind_council/models/backup_manifest.dart';
import 'package:mind_council/services/backup_crypto.dart';
import 'package:mind_council/services/backup_file_gateway.dart';
import 'package:mind_council/services/backup_import_service.dart';
import 'package:mind_council/services/backup_service.dart';
import 'package:mind_council/services/backup_validator.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

/// 数据备份页：加密导出 / 加密导入。
///
/// 设计立场：
/// * 备份**永远加密**，不提供「明文导出」这种选项；
/// * 导入**永远整体替换**，不提供会静默改 ID 的「合并」；
/// * 覆盖前必须经过一次明确的危险确认，文案里写清要覆盖掉多少条；
/// * 导出成功不是「我写完了」，而是「我刚把文件读回来、逐字段比过、完全一致」。
class BackupPage extends StatefulWidget {
  const BackupPage({
    super.key,
    this.service,
    this.importService,
    this.fileGateway,
    this.state,
  });

  /// 以下三项供测试注入；为空时使用真实实现（真实加密、真实存储、系统文件选择器）。
  final BackupService? service;
  final BackupImportService? importService;
  final BackupFileGateway? fileGateway;

  /// 测试用：直接给定当前状态，避免依赖 CouncilScope。
  final AppState? state;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late final BackupService _service = widget.service ?? BackupService();
  late final BackupImportService _importService =
      widget.importService ?? BackupImportService();
  late final BackupFileGateway _files =
      widget.fileGateway ?? const MethodChannelBackupFileGateway();

  final TextEditingController _password = TextEditingController();
  final TextEditingController _passwordConfirm = TextEditingController();
  final TextEditingController _importPassword = TextEditingController();

  bool _busy = false;
  String? _error;
  String? _notice;

  BackupExportResult? _exported;
  SavedBackupLocation? _savedTo;

  PickedBackupFile? _picked;
  BackupManifest? _pickedManifest;
  BackupOpenResult? _preview;
  BackupImportReport? _report;

  @override
  void dispose() {
    _password.dispose();
    _passwordConfirm.dispose();
    _importPassword.dispose();
    super.dispose();
  }

  AppState get _currentState => widget.state ?? CouncilScope.of(context).state;

  void _resetFeedback() {
    _error = null;
    _notice = null;
  }

  // ──────────────────────────────────────────────────────────── 导出

  Future<void> _export() async {
    if (_busy) return;
    final String password = _password.text;
    final String confirm = _passwordConfirm.text;

    if (password.isEmpty) {
      setState(() {
        _resetFeedback();
        _error = '请先设置备份口令。';
      });
      return;
    }
    if (password.length < BackupConfig.minPasswordLength) {
      setState(() {
        _resetFeedback();
        _error = '备份口令至少 ${BackupConfig.minPasswordLength} 位。';
      });
      return;
    }
    if (password != confirm) {
      setState(() {
        _resetFeedback();
        _error = '两次输入的口令不一致。';
      });
      return;
    }

    setState(() {
      _resetFeedback();
      _busy = true;
      _exported = null;
      _savedTo = null;
    });

    try {
      final BackupExportResult result = await _service.export(
        state: _currentState,
        password: password,
      );
      final SavedBackupLocation? saved = await _files.save(
        result.bytes,
        result.fileName,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (saved == null) {
          _notice = '已取消保存，没有写入任何文件。';
          return;
        }
        _exported = result;
        _savedTo = saved;
      });
    } on BackupCryptoException catch (error) {
      _fail(error.message);
    } on BackupExportException catch (error) {
      _fail(error.message);
    } on BackupFileException catch (error) {
      _fail(error.message);
    } on Object catch (error) {
      _fail('导出失败：$error');
    }
  }

  // ──────────────────────────────────────────────────────────── 导入

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _resetFeedback();
      _picked = null;
      _pickedManifest = null;
      _preview = null;
      _report = null;
    });
    try {
      final PickedBackupFile? picked = await _files.pick();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _notice = '已取消选择。');
        return;
      }
      // 先只读备份头：告诉用户这个文件是什么，再要口令。
      final BackupManifest manifest = _service.peek(picked.bytes);
      setState(() {
        _picked = picked;
        _pickedManifest = manifest;
        _importPassword.clear();
      });
    } on BackupFormatException catch (error) {
      _fail('这个文件不是可用的备份：${error.summary}');
    } on BackupFileException catch (error) {
      _fail(error.message);
    } on Object catch (error) {
      _fail('读取备份失败：$error');
    }
  }

  Future<void> _decryptPreview() async {
    if (_busy || _picked == null) return;
    final String password = _importPassword.text;
    if (password.isEmpty) {
      setState(() {
        _resetFeedback();
        _error = '请输入这份备份的口令。';
      });
      return;
    }
    setState(() {
      _resetFeedback();
      _busy = true;
      _preview = null;
      _report = null;
    });
    try {
      final BackupOpenResult opened = await _service.open(
        bytes: _picked!.bytes,
        password: password,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _preview = opened;
        if (!opened.isValid) {
          _error = '备份未通过校验：${opened.validation.summary}';
        }
      });
    } on BackupCryptoException catch (error) {
      _fail(error.message);
    } on BackupFormatException catch (error) {
      _fail(error.summary);
    } on Object catch (error) {
      _fail('解密失败：$error');
    }
  }

  Future<void> _confirmAndApply() async {
    final BackupOpenResult? preview = _preview;
    if (_busy || preview == null || !preview.isValid) return;

    final BackupCounts replaced = BackupService.countState(_currentState);
    final bool? go = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const Key('backup_confirm_dialog'),
        title: const Text('确认覆盖当前数据？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '导入会用备份内容**整体替换**当前数据。\n\n'
              '将被覆盖：${replaced.summary}\n'
              '将恢复：${preview.counts.summary}',
              style: const TextStyle(fontSize: 13, height: 1.6),
            ),
            const SizedBox(height: 10),
            const Text(
              '覆盖后无法撤销。如果当前数据还有用，请先导出一份再继续。',
              style: TextStyle(
                color: AppColors.coral,
                fontSize: 12.5,
                height: 1.55,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('backup_confirm_button'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.coral,
              foregroundColor: AppColors.bgDeep,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('覆盖并导入'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;

    setState(() {
      _resetFeedback();
      _busy = true;
    });
    try {
      final BackupImportReport report = await _importService.apply(
        result: preview,
      );
      if (!mounted) return;
      // 导入换了整份状态，内存里那份必须跟着换，否则界面还显示旧会议。
      if (widget.state == null) {
        await CouncilScope.of(context).reloadFromStorage();
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _report = report;
        _preview = null;
        _picked = null;
        _pickedManifest = null;
        _importPassword.clear();
      });
    } on BackupImportException catch (error) {
      _fail(error.message);
    } on Object catch (error) {
      _fail('导入失败：$error');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  // ──────────────────────────────────────────────────────────── 界面

  @override
  Widget build(BuildContext context) {
    final BackupCounts counts = BackupService.countState(_currentState);
    return Scaffold(
      appBar: AppBar(title: const Text('数据备份')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: _overviewCard(counts),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: _messageBox(
                  key: const Key('backup_error'),
                  text: _error!,
                  color: AppColors.coral,
                ),
              ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                child: _messageBox(
                  key: const Key('backup_notice'),
                  text: _notice!,
                  color: AppColors.textMuted,
                ),
              ),
            const SectionHeader(
              '导出加密备份',
              subtitle: '生成一个需要口令才能打开的文件，建议存到「下载」或网盘',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const InfoBanner(
                    '口令不会被保存在任何地方，也无法找回。'
                    '忘记口令等于这份备份永久作废，请用你确定记得住的方式记下来。',
                    color: AppColors.amber,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('backup_password'),
                    controller: _password,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: '备份口令',
                      hintText: '至少 ${BackupConfig.minPasswordLength} 位',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('backup_password_confirm'),
                    controller: _passwordConfirm,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(labelText: '再输入一次'),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    key: const Key('backup_export_button'),
                    onPressed: _busy ? null : _export,
                    child: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('导出加密备份'),
                  ),
                  if (_exported != null && _savedTo != null) ...<Widget>[
                    const SizedBox(height: 14),
                    _exportResultCard(_exported!, _savedTo!),
                  ],
                ],
              ),
            ),
            const SectionHeader(
              '从备份恢复',
              subtitle: '会整体替换当前数据，覆盖前会先给你看里面有什么',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: const Key('backup_pick_button'),
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.folder_open, size: 18),
                    label: const Text('选择备份文件'),
                  ),
                  if (_picked != null && _pickedManifest != null) ...<Widget>[
                    const SizedBox(height: 12),
                    _fileCard(_picked!, _pickedManifest!),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('backup_import_password'),
                      controller: _importPassword,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: '这份备份的口令',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      key: const Key('backup_preview_button'),
                      onPressed: _busy ? null : _decryptPreview,
                      child: const Text('解密并预览'),
                    ),
                  ],
                  if (_preview != null) ...<Widget>[
                    const SizedBox(height: 14),
                    _previewCard(_preview!),
                    if (_preview!.isValid) ...<Widget>[
                      const SizedBox(height: 12),
                      FilledButton(
                        key: const Key('backup_apply_button'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.coral,
                          foregroundColor: AppColors.bgDeep,
                        ),
                        onPressed: _busy ? null : _confirmAndApply,
                        child: const Text('覆盖并导入'),
                      ),
                    ],
                  ],
                  if (_report != null) ...<Widget>[
                    const SizedBox(height: 14),
                    _reportCard(_report!),
                  ],
                ],
              ),
            ),
            const SectionHeader('换签名版本之前', subtitle: '为什么必须先导出'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: InfoBanner(
                '正式发行版会换用独立的签名证书。Android 不允许「签名不同但包名相同」的'
                '应用覆盖安装，因此从历史版本升级到正式签名版时，只能先卸载再安装。\n\n'
                '卸载会一并清除本机所有会议记录，以及加密保存的 API Key。'
                '所以顺序必须是：先在这里导出加密备份 → 卸载旧版 → 安装新版 → '
                '用同一个口令导入 → 重新填写 API Key。',
                color: AppColors.violet,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _overviewCard(BackupCounts counts) => Container(
    key: const Key('backup_overview'),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.lineSoft),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Text(
          '当前本机数据',
          style: TextStyle(
            color: AppColors.text,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          counts.summary,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 12.5,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '共 ${counts.members} 位议员 / ${counts.experts} 位专家 / '
          '${counts.committees} 个委员会',
          style: const TextStyle(color: AppColors.textFaint, fontSize: 11.5),
        ),
      ],
    ),
  );

  Widget _messageBox({
    required Key key,
    required String text,
    required Color color,
  }) => Container(
    key: key,
    padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(9),
      border: Border(
        left: BorderSide(color: color.withValues(alpha: 0.8), width: 2.5),
      ),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 12.5, height: 1.55),
    ),
  );

  Widget _exportResultCard(
    BackupExportResult result,
    SavedBackupLocation saved,
  ) => Container(
    key: const Key('backup_export_result'),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: AppColors.accent.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Row(
          children: <Widget>[
            Icon(Icons.verified_outlined, size: 17, color: AppColors.accent),
            SizedBox(width: 7),
            Text(
              '备份已写出并回读校验通过',
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _kv('文件名', saved.name),
        _kv('大小', _formatBytes(saved.byteLength)),
        _kv('内容', result.counts.summary),
        _kv('导出时间', formatWhen(result.manifest.exportedAt.toLocal())),
        _kv(
          '完整性',
          'AES-256-GCM 认证 · PBKDF2 ${result.manifest.kdfIterations} 次迭代',
        ),
        const SizedBox(height: 8),
        const Text(
          '文件已经在系统文件选择器里保存到你选的位置。'
          '建议再复制一份到网盘或电脑——卸载应用不会删除它，但手机会丢。',
          style: TextStyle(
            color: AppColors.textMuted,
            fontSize: 11.5,
            height: 1.6,
          ),
        ),
      ],
    ),
  );

  Widget _fileCard(PickedBackupFile file, BackupManifest manifest) => Container(
    key: const Key('backup_file_info'),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.lineSoft),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _kv('文件', file.name),
        _kv('大小', _formatBytes(file.bytes.length)),
        _kv('来源', BackupImportService.describeSource(manifest)),
        _kv('内容', manifest.counts.summary),
      ],
    ),
  );

  Widget _previewCard(BackupOpenResult preview) => Container(
    key: const Key('backup_preview'),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: preview.isValid
            ? AppColors.accent.withValues(alpha: 0.35)
            : AppColors.coral.withValues(alpha: 0.5),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          preview.isValid ? '解密成功，可以导入' : '解密成功，但内容未通过校验',
          style: TextStyle(
            color: preview.isValid ? AppColors.accent : AppColors.coral,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        _kv('将恢复', preview.counts.summary),
        _kv(
          '模型配置',
          BackupImportService.describeAiConfig(
            preview.validation.aiConfig,
          ),
        ),
        _kv('API Key', '不在备份中，导入后需重新填写'),
        ...preview.validation.fatalIssues.map(
          (BackupValidationIssue issue) => Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '· ${issue.message}',
              style: const TextStyle(
                color: AppColors.coral,
                fontSize: 12,
                height: 1.55,
              ),
            ),
          ),
        ),
        if (preview.validation.warnings.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '需要注意（不影响导入）：',
            style: TextStyle(
              color: AppColors.amber.withValues(alpha: 0.9),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          ...preview.validation.warnings.take(8).map(
            (BackupValidationIssue issue) => Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '· ${issue.message}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  height: 1.5,
                ),
              ),
            ),
          ),
          if (preview.validation.warnings.length > 8)
            Text(
              '…另有 ${preview.validation.warnings.length - 8} 条同类提示',
              style: const TextStyle(
                color: AppColors.textFaint,
                fontSize: 11,
              ),
            ),
        ],
      ],
    ),
  );

  Widget _reportCard(BackupImportReport report) => Container(
    key: const Key('backup_import_report'),
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: AppColors.green.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.green.withValues(alpha: 0.35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Row(
          children: <Widget>[
            Icon(Icons.task_alt, size: 17, color: AppColors.green),
            SizedBox(width: 7),
            Text(
              '导入完成',
              style: TextStyle(
                color: AppColors.green,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          report.summary,
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 12.5,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 6),
        _kv('覆盖掉的旧数据', report.replaced.summary),
        _kv('完成时间', formatWhen(report.appliedAt.toLocal())),
        if (!report.aiConfigRestored)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              '模型配置未恢复：如果备份里没有配置，或写入失败，请到「模型配置」里重新填写。'
              'API Key 不会随备份恢复。',
              style: TextStyle(
                color: AppColors.amber,
                fontSize: 11.5,
                height: 1.6,
              ),
            ),
          ),
        if (report.warnings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '有 ${report.warnings.length} 条历史引用已不存在（例如议员被删除过），'
              '相关会议仍可正常打开。',
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 11.5,
                height: 1.6,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _kv(String key, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 92,
          child: Text(
            key,
            style: const TextStyle(color: AppColors.textFaint, fontSize: 11.5),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ),
      ],
    ),
  );
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final double kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final double mb = kb / 1024;
  return '${mb.toStringAsFixed(2)} MB';
}

/// 供「关于」页与档案页复用的入口。
Future<void> openBackup(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (BuildContext context) => const BackupPage()),
);
