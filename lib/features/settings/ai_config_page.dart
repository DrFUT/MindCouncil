import 'package:flutter/material.dart';

import 'package:mind_council/app/council_scope.dart';
import 'package:mind_council/core/constants.dart';
import 'package:mind_council/models/ai_config.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

/// 模型配置页：Base URL / API Key / Model / 连接测试 / 保存 / 删除。
///
/// 密钥只交给 AiConfigService 写入 Android 安全存储；本页不会把密钥写入
/// 会议记录、日志或任何导出的 JSON，也不会在调试输出里打印它。
class AiConfigPage extends StatefulWidget {
  const AiConfigPage({super.key});

  @override
  State<AiConfigPage> createState() => _AiConfigPageState();
}

class _AiConfigPageState extends State<AiConfigPage> {
  final TextEditingController _baseUrl = TextEditingController();
  final TextEditingController _apiKey = TextEditingController();
  final TextEditingController _model = TextEditingController();
  final TextEditingController _provider = TextEditingController(
    text: 'OpenAI-compatible',
  );
  final TextEditingController _timeout = TextEditingController(text: '45');

  bool _loaded = false;
  bool _obscure = true;
  bool _testing = false;
  bool _saving = false;
  bool _hasStoredKey = false;
  ConnectionTestResult? _testResult;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final config = await CouncilScope.of(context).aiConfig();
    if (!mounted) return;
    _baseUrl.text = config.baseUrl;
    _model.text = config.model;
    _provider.text = config.providerLabel;
    _timeout.text = '${config.requestTimeoutSeconds}';
    setState(() => _hasStoredKey = config.hasApiKey);
  }

  @override
  void dispose() {
    _apiKey.clear();
    _baseUrl.dispose();
    _apiKey.dispose();
    _model.dispose();
    _provider.dispose();
    _timeout.dispose();
    super.dispose();
  }

  Future<void> _save({bool silent = false}) async {
    setState(() => _saving = true);
    final council = CouncilScope.of(context);
    final timeout = int.tryParse(_timeout.text.trim()) ?? 45;
    final config = await council.saveAiConfig(
      baseUrl: _baseUrl.text,
      model: _model.text,
      providerLabel: _provider.text,
      apiKey: _apiKey.text.trim().isEmpty ? null : _apiKey.text,
      requestTimeoutSeconds: timeout,
    );
    _apiKey.clear();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _hasStoredKey = config.hasApiKey;
      _testResult = null;
    });
    if (!silent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            config.isComplete
                ? '配置已保存，API Key 已写入 Android 安全存储。'
                : '配置已保存，但仍缺少 Base URL / 模型名 / API Key。',
          ),
        ),
      );
    }
  }

  /// 连接测试：先落盘当前表单，再发起一次真实模型请求。
  Future<void> _test() async {
    if (_baseUrl.text.trim().isEmpty || _model.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先填写 Base URL 与模型名称。')),
      );
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final council = CouncilScope.of(context);
    await _save(silent: true);
    final result = await council.testConnection();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = result;
      _hasStoredKey = true;
    });
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('删除模型配置'),
        content: const Text(
          '将删除 API Key、Base URL、模型名与超时设置，并切回模拟议事。'
          '已保存的会议记录与用户裁定不会被删除。',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await CouncilScope.of(context).deleteAiConfig();
    _baseUrl.clear();
    _apiKey.clear();
    _model.clear();
    _provider.text = 'OpenAI-compatible';
    _timeout.text = '45';
    setState(() {
      _hasStoredKey = false;
      _testResult = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('配置已删除，已切回模拟议事。')),
    );
  }

  Future<void> _switchEngine(AiEngineMode mode) async {
    final council = CouncilScope.of(context);
    if (mode == AiEngineMode.realAi) {
      final config = await council.aiConfig();
      if (!config.isComplete) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('请先填写并保存 Base URL、API Key 与模型名称。'),
          ),
        );
        return;
      }
    }
    await council.setEngineMode(mode);
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final council = CouncilScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('模型配置')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
          children: <Widget>[
            const InfoBanner(
              'API Key 仅写入 Android 安全存储（EncryptedSharedPreferences / Keystore），'
              '不会写入会议记录、普通 JSON、日志或任何导出内容。'
              '本版本只把议题文本发送给你配置的模型服务，不读取其它 App 的私人数据。',
            ),
            const SizedBox(height: 18),
            const SectionHeader(
              '议事引擎',
              subtitle: '默认保持模拟议事；切换为真实 AI 后会消耗模型调用与 Token',
            ),
            Row(
              children: <Widget>[
                _EngineChip(
                  label: AiEngineMode.simulation.label,
                  selected: council.engineMode == AiEngineMode.simulation,
                  onTap: () => _switchEngine(AiEngineMode.simulation),
                ),
                const SizedBox(width: 9),
                _EngineChip(
                  label: AiEngineMode.realAi.label,
                  selected: council.engineMode == AiEngineMode.realAi,
                  onTap: () => _switchEngine(AiEngineMode.realAi),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 8, 2, 4),
              child: Text(
                council.engineMode.description,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.55,
                ),
              ),
            ),
            const SectionHeader(
              'OpenAI-compatible 接口',
              subtitle: '不绑定供应商；可填任意兼容 /v1/chat/completions 的地址',
            ),
            _field(
              controller: _baseUrl,
              label: 'API Base URL',
              hint: 'https://api.example.com/v1',
              icon: Icons.link_outlined,
            ),
            _field(
              controller: _apiKey,
              label: 'API Key',
              hint: _hasStoredKey ? '已保存，留空表示不修改' : '仅存入本机安全存储',
              icon: Icons.key_outlined,
              obscure: _obscure,
              suffix: IconButton(
                tooltip: _obscure ? '显示' : '隐藏',
                icon: Icon(
                  _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  size: 18,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
            _field(
              controller: _model,
              label: 'Model',
              hint: '例如 gpt-4o-mini / 自建模型名',
              icon: Icons.smart_toy_outlined,
            ),
            _field(
              controller: _provider,
              label: '供应商标签（仅用于会议记录展示）',
              hint: 'OpenAI-compatible',
              icon: Icons.label_outline,
            ),
            _field(
              controller: _timeout,
              label: '单次请求超时（秒，5–180）',
              hint: '45',
              icon: Icons.timer_outlined,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: _saving ? null : () => _save(),
                  icon: _saving
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined, size: 18),
                  label: const Text('保存配置'),
                ),
                OutlinedButton.icon(
                  onPressed: _testing ? null : _test,
                  icon: _testing
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering, size: 18),
                  label: const Text('连接测试（真实请求）'),
                ),
                TextButton.icon(
                  onPressed: _delete,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('删除配置'),
                ),
              ],
            ),
            if (_testResult != null) ...<Widget>[
              const SizedBox(height: 18),
              InfoBanner(
                _testResult!.ok
                    ? '连接成功（${_testResult!.latencyMs} ms）：${_testResult!.message}'
                        '${_testResult!.echo == null ? '' : '\n模型回复：${_testResult!.echo}'}'
                    : '连接失败：${_testResult!.message}',
                color: _testResult!.ok ? AppColors.accent : AppColors.coral,
              ),
            ],
            const SizedBox(height: 22),
            Text(
              '当前状态：${_hasStoredKey ? 'API Key 已保存在安全存储' : '尚未保存 API Key'}'
              ' · 版本 ${AppConstants.version}',
              style: const TextStyle(
                color: AppColors.textFaint,
                fontSize: 11,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboardType,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 13),
    child: TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      autocorrect: false,
      enableSuggestions: false,
      style: const TextStyle(color: AppColors.text, fontSize: 13.5),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 18),
        suffixIcon: suffix,
      ),
    ),
  );
}

class _EngineChip extends StatelessWidget {
  const _EngineChip({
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
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent.withValues(alpha: 0.13)
              : AppColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.7)
                : AppColors.line,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? AppColors.accent : AppColors.textMuted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
