import 'dart:async';

import 'package:flutter/material.dart';

import 'package:mind_council/core/constants.dart';
import 'package:mind_council/core/update_config.dart';
import 'package:mind_council/models/update_manifest.dart';
import 'package:mind_council/services/apk_bridge.dart';
import 'package:mind_council/services/update_preferences.dart';
import 'package:mind_council/services/update_service.dart';
import 'package:mind_council/theme/app_colors.dart';
import 'package:mind_council/widgets/common.dart';

enum _Phase {
  booting,
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  waitingInstall,
  installed,
  error,
}

/// 软件更新页：检查 → 展示更新日志 → 用户确认 → 下载 → 校验 → 交给系统安装。
///
/// 硬约束：
/// * 永不自动下载、永不静默安装；每一步都要用户点。
/// * 只把正式稳定版当作默认目标（预发布要从别的入口显式选）。
/// * 任何校验失败都停在这里，不会「跳过校验继续装」。
class UpdatePage extends StatefulWidget {
  const UpdatePage({
    super.key,
    this.service,
    this.preferences,
    this.installedInfo,
    this.autoCheckOnOpen = false,
  });

  /// 供测试注入；为空时使用真实的 HTTP + MethodChannel 实现。
  final UpdateService? service;
  final UpdatePreferences? preferences;
  final InstalledAppInfo? installedInfo;

  /// 从「启动自检」跳进来时不再重复检查一次。
  final bool autoCheckOnOpen;

  @override
  State<UpdatePage> createState() => _UpdatePageState();
}

class _UpdatePageState extends State<UpdatePage> {
  late final UpdateService _service = widget.service ?? UpdateService();
  late final UpdatePreferences _prefs = widget.preferences ?? UpdatePreferences();

  _Phase _phase = _Phase.booting;
  InstalledAppInfo _installed = InstalledAppInfo.unknown;
  UpdateCheckResult? _result;
  DownloadProgress? _progress;
  String _message = '';
  UpdateFailureCode? _failureCode;
  bool _autoCheck = true;
  DateTime? _lastCheck;
  UpdateCancelToken? _cancelToken;
  StreamSubscription<InstallEvent>? _installSub;

  @override
  void initState() {
    super.initState();
    _installSub = _service.bridge.installEvents.listen(_onInstallEvent);
    _bootstrap();
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _installSub?.cancel();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final InstalledAppInfo installed =
        widget.installedInfo ?? await _service.bridge.installedInfo();
    final bool autoCheck = await _prefs.autoCheckEnabled();
    final DateTime? last = await _prefs.lastCheckAt();
    if (!mounted) return;
    setState(() {
      _installed = installed;
      _autoCheck = autoCheck;
      _lastCheck = last;
      _phase = _Phase.idle;
    });
    if (!widget.autoCheckOnOpen &&
        autoCheck &&
        UpdatePreferences.isAutoCheckDue(last)) {
      await _check(silent: true);
    }
  }

  Future<void> _check({bool silent = false}) async {
    if (_phase == _Phase.checking ||
        _phase == _Phase.downloading ||
        _phase == _Phase.verifying) {
      return;
    }
    setState(() {
      _phase = _Phase.checking;
      _message = '';
      _failureCode = null;
      _progress = null;
    });
    final UpdateCheckResult result = await _service.checkForUpdate(
      currentVersionCode: _installed.versionCode,
      deviceSdkInt: _installed.sdkInt,
    );
    final DateTime checkedAt = DateTime.now();
    await _prefs.recordCheck(checkedAt);
    if (result.manifest != null) {
      await _prefs.cacheManifest(result.manifest!);
    }
    if (!mounted) return;
    setState(() {
      _result = result;
      _lastCheck = checkedAt;
      _message = result.message;
      _failureCode = result.failureCode;
      switch (result.status) {
        case UpdateCheckStatus.updateAvailable:
          _phase = _Phase.available;
          break;
        case UpdateCheckStatus.upToDate:
          _phase = _Phase.upToDate;
          break;
        case UpdateCheckStatus.deviceIncompatible:
        case UpdateCheckStatus.invalidManifest:
        case UpdateCheckStatus.networkError:
        case UpdateCheckStatus.newerThanChannel:
          _phase = _Phase.error;
          break;
      }
    });
    if (silent && result.status == UpdateCheckStatus.networkError) {
      // 启动静默检查失败时不要用红字打断用户，退回「可手动检查」状态。
      if (!mounted) return;
      setState(() {
        _phase = _Phase.idle;
        _message = '';
      });
    }
  }

  Future<void> _startDownload() async {
    final UpdateManifest? manifest = _result?.manifest;
    if (manifest == null) return;

    final bool allowed = await _service.bridge.canRequestPackageInstalls();
    if (!allowed) {
      if (!mounted) return;
      await _promptInstallPermission();
      return;
    }

    final UpdateCancelToken token = UpdateCancelToken();
    setState(() {
      _phase = _Phase.downloading;
      _progress = const DownloadProgress(received: 0, total: 0);
      _message = '';
      _cancelToken = token;
    });

    try {
      final VerifiedApk apk = await _service.downloadAndVerify(
        manifest: manifest,
        currentVersionCode: _installed.versionCode,
        installed: _installed,
        cancelToken: token,
        onProgress: (DownloadProgress p) {
          if (!mounted) return;
          setState(() {
            _progress = p;
            // 数据收完就进入校验阶段：后面是 SHA-256 与签名校验，
            // 对 50MB 包来说肉眼可见，值得单独一个状态。
            if (p.total > 0 && p.received >= p.total) {
              _phase = _Phase.verifying;
            }
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _phase = _Phase.waitingInstall;
        _message = '校验通过：SHA-256、包名、版本号与签名证书指纹均一致。';
      });
      await _service.bridge.startInstall(apk.path);
    } on UpdateException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = e.code == UpdateFailureCode.cancelled ? _Phase.available : _Phase.error;
        _message = e.userMessage;
        _failureCode = e.code == UpdateFailureCode.cancelled ? null : e.code;
        _progress = null;
      });
    } on ApkBridgeException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _message = e.message;
        _failureCode = UpdateFailureCode.installFailed;
        _progress = null;
      });
    } finally {
      if (mounted && _cancelToken == token) {
        setState(() => _cancelToken = null);
      }
    }
  }

  void _onInstallEvent(InstallEvent event) {
    if (!mounted) return;
    switch (event.status) {
      case InstallStatus.installed:
        setState(() {
          _phase = _Phase.installed;
          _message = '安装完成。重新打开应用后生效。';
          _progress = null;
        });
        break;
      case InstallStatus.aborted:
        setState(() {
          _phase = _Phase.available;
          _message = '已取消安装，当前版本与本地数据均未改动。';
          _progress = null;
        });
        break;
      case InstallStatus.userAction:
      case InstallStatus.started:
        setState(() => _phase = _Phase.waitingInstall);
        break;
      case InstallStatus.blocked:
      case InstallStatus.incompatible:
      case InstallStatus.conflict:
      case InstallStatus.storage:
      case InstallStatus.failure:
        setState(() {
          _phase = _Phase.error;
          _message = event.message.isEmpty
              ? UpdateFailureCode.installFailed.userMessage
              : event.message;
          _failureCode = UpdateFailureCode.installFailed;
          _progress = null;
        });
        break;
    }
  }

  Future<void> _promptInstallPermission() async {
    final bool confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            backgroundColor: AppColors.surface,
            title: const Text(
              '需要安装权限',
              style: TextStyle(color: AppColors.text, fontSize: 16),
            ),
            content: const Text(
              'Android 要求由你手动允许「安装未知应用」后才能安装新版本。'
              '打开系统设置后，请为「主脑议会」打开该开关，再回到这里重新下载。\n\n'
              '本应用不会绕过系统的安装确认界面。',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 12.5,
                height: 1.6,
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('暂不开启'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('去设置'),
              ),
            ],
          ),
        ) ??
        false;
    if (confirmed != true) return;
    try {
      await _service.bridge.openUnknownSourcesSettings();
    } on ApkBridgeException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _message = e.message;
      });
    }
  }

  void _cancelDownload() {
    _cancelToken?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('软件更新')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 36),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: _currentVersionCard(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: InfoBanner(
                '更新走 GitHub 官方接口查询公开发行仓库 ${UpdateConfig.releasesRepo} 的正式稳定版，'
                '并从公开 Release 资产读取清单；下载后会依次核对体积、SHA-256、包名、版本号与签名证书指纹，'
                '全部一致才会交给系统安装。',
                color: AppColors.accent,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: _actionRow(),
            ),
            if (_phase != _Phase.idle) ...<Widget>[
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: _statusBlock(),
              ),
            ],
            const SectionHeader('更新设置', subtitle: '启动检查只做一次，不会后台轮询'),
            _autoCheckTile(),
            const SectionHeader('关于更新安全'),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const <Widget>[
                  _Bullet('应用内不保存任何 GitHub Token；主通道是匿名只读的 GitHub 官方接口与公开 Release 资产。'),
                  _Bullet('官方接口不可用时才回退到原来的 Raw 清单地址，接口成功时不会再用备用通道覆盖结果。'),
                  _Bullet('SHA-256 只证明文件与清单一致，不能证明发布者身份；发布者身份由 APK 签名证书独立校验。'),
                  _Bullet('签名证书必须与当前已安装版本一致，否则 Android 会拒绝覆盖安装——这一层由系统兜底，App 也会提前拦截。'),
                  _Bullet('不下载、不安装任何 Draft 或预发布版本；稳定通道只接受正式发行。'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _currentVersionCard() => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
            const Text(
              '当前版本',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                letterSpacing: 0.4,
              ),
            ),
            const Spacer(),
            if (_installed.versionCode > 0)
              TinyTag(
                'versionCode ${_installed.versionCode}',
                color: AppColors.graphite,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'v${AppConstants.version}',
          key: const Key('update_current_version'),
          style: const TextStyle(
            color: AppColors.text,
            fontSize: 22,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '包名 ${UpdateConfig.packageName}',
          style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
        ),
        if (_installed.signingCertificateSha256.isNotEmpty) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '签名证书 ${_shortCert(_installed.signingCertificateSha256)}',
            style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
          ),
        ],
        if (_lastCheck != null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '上次检查 ${formatWhen(_lastCheck!)}',
            style: const TextStyle(color: AppColors.textFaint, fontSize: 11),
          ),
        ],
      ],
    ),
  );

  Widget _actionRow() {
    final bool busy =
        _phase == _Phase.checking ||
        _phase == _Phase.downloading ||
        _phase == _Phase.verifying;
    return Row(
      children: <Widget>[
        Expanded(
          child: OutlinedButton.icon(
            key: const Key('update_check_button'),
            onPressed: busy ? null : () => _check(),
            icon: busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  )
                : const Icon(Icons.sync, size: 17),
            label: Text(_phase == _Phase.checking ? '检查中…' : '检查更新'),
          ),
        ),
      ],
    );
  }

  Widget _statusBlock() {
    switch (_phase) {
      case _Phase.checking:
        return const _StatusCard(
          icon: Icons.cloud_download_outlined,
          color: AppColors.blue,
          title: '正在检查更新…',
          body: '通过 GitHub 官方接口查询公开发行仓库的正式稳定版。',
        );
      case _Phase.upToDate:
        return _StatusCard(
          icon: Icons.check_circle_outline,
          color: AppColors.green,
          title: '已是最新稳定版',
          body: _result?.manifest == null
              ? (_message.isEmpty ? '当前没有可安装的更新。' : _message)
              : '线上稳定版为 v${_result!.manifest!.versionName}，与本机一致。'
                  '${_sourceLine()}',
          key: const Key('update_up_to_date'),
        );
      case _Phase.available:
        final UpdateManifest m = _result!.manifest!;
        return _availableCard(m);
      case _Phase.downloading:
        return _downloadingCard();
      case _Phase.verifying:
        return const _StatusCard(
          icon: Icons.verified_outlined,
          color: AppColors.accent,
          title: '正在校验安装包…',
          body: '核对 SHA-256、包名、版本号与签名证书指纹。',
        );
      case _Phase.waitingInstall:
        return _StatusCard(
          icon: Icons.install_mobile_outlined,
          color: AppColors.amber,
          title: '等待系统安装',
          body: _message.isEmpty ? '请在系统的安装确认界面继续。' : _message,
        );
      case _Phase.installed:
        return _StatusCard(
          icon: Icons.task_alt,
          color: AppColors.green,
          title: '安装已完成',
          body: _message,
        );
      case _Phase.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _StatusCard(
              icon: Icons.error_outline,
              color: AppColors.coral,
              title: _errorTitle(_failureCode),
              body: _errorBody(),
              key: const Key('update_error'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('update_retry_button'),
              onPressed: () => _check(),
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('重试'),
            ),
          ],
        );
      case _Phase.booting:
      case _Phase.idle:
        return const SizedBox.shrink();
    }
  }

  Widget _availableCard(UpdateManifest m) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      color: AppColors.accent.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Icon(
              Icons.system_update_alt,
              size: 18,
              color: AppColors.accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '发现新版本 v${m.versionName}',
                key: const Key('update_available_title'),
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '${m.releaseName} · ${m.apkSizeLabel} · ${formatDay(m.publishedAt)} 发布',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
        ),
        const SizedBox(height: 10),
        Text(
          m.releaseNotes,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 12.5,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'SHA-256 ${m.sha256.substring(0, 16)}…',
          style: const TextStyle(
            color: AppColors.textFaint,
            fontSize: 10.5,
            fontFamily: 'monospace',
          ),
        ),
        if (_result?.source != UpdateManifestSource.none) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '更新来源：${_result?.source.label ?? ''}',
            key: const Key('update_source'),
            style: const TextStyle(color: AppColors.textFaint, fontSize: 10.5),
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('update_download_button'),
            onPressed: _startDownload,
            icon: const Icon(Icons.download, size: 18),
            label: Text('下载并安装 v${m.versionName}'),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '下载完成后会先校验再调用系统安装程序，不会静默安装。',
          style: TextStyle(color: AppColors.textFaint, fontSize: 10.5),
        ),
        if (_message.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            _message,
            key: const Key('update_available_message'),
            style: const TextStyle(color: AppColors.amber, fontSize: 11.5),
          ),
        ],
      ],
    ),
  );

  Widget _downloadingCard() {
    final DownloadProgress p =
        _progress ?? const DownloadProgress(received: 0, total: 0);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.blue.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.blue.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '正在下载安装包',
            style: TextStyle(
              color: AppColors.text,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              key: const Key('update_progress'),
              value: p.fraction,
              minHeight: 6,
              backgroundColor: AppColors.line,
              valueColor: const AlwaysStoppedAnimation<Color>(AppColors.blue),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${(p.fraction * 100).toStringAsFixed(0)}% · '
            '${_mb(p.received)} / ${_mb(p.total)}',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('update_cancel_button'),
            onPressed: _cancelDownload,
            icon: const Icon(Icons.close, size: 16),
            label: const Text('取消下载'),
          ),
        ],
      ),
    );
  }

  Widget _autoCheckTile() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: AppColors.line),
      ),
      // 带底色容器里的 ListTile 需要自己的透明 Material，
      // 否则 Flutter 会判定 ink splash 被遮挡并断言失败。
      child: Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
          key: const Key('update_auto_check'),
          value: _autoCheck,
          onChanged: (bool value) async {
            setState(() => _autoCheck = value);
            await _prefs.setAutoCheckEnabled(value);
          },
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          title: const Text(
            '启动时检查更新',
            style: TextStyle(color: AppColors.text, fontSize: 13),
          ),
          subtitle: const Text(
            '每 12 小时最多检查一次；只查清单，不自动下载。',
            style: TextStyle(color: AppColors.textFaint, fontSize: 11),
          ),
        ),
      ),
    ),
  );

  /// 真机验收时用来一眼看出「这次到底走的哪条网络通道」。
  String _sourceLine() {
    final UpdateManifestSource source =
        _result?.source ?? UpdateManifestSource.none;
    if (source == UpdateManifestSource.none) return '';
    return '\n更新来源：${source.label}';
  }

  /// 按失败码给出具体标题，不再把所有错误都叫「本次更新未完成」。
  String _errorTitle(UpdateFailureCode? code) {
    if (code == null) return '本次更新未完成';
    switch (code) {
      case UpdateFailureCode.githubApiFailed:
      case UpdateFailureCode.githubApiRateLimited:
      case UpdateFailureCode.network:
      case UpdateFailureCode.timeout:
      case UpdateFailureCode.httpStatus:
        return '连接更新服务失败';
      case UpdateFailureCode.manifestDownloadFailed:
        return '更新清单下载失败';
      case UpdateFailureCode.malformedManifest:
      case UpdateFailureCode.releaseMetadataInvalid:
      case UpdateFailureCode.manifestDigestMismatch:
      case UpdateFailureCode.releaseAssetMismatch:
      case UpdateFailureCode.manifestSigningCertificateMismatch:
      case UpdateFailureCode.untrustedUrl:
        return '更新清单校验失败';
      case UpdateFailureCode.apkDownloadFailed:
      case UpdateFailureCode.downloadSizeMismatch:
      case UpdateFailureCode.storage:
        return '安装包下载失败';
      case UpdateFailureCode.checksumMismatch:
        return '安装包 SHA-256 校验失败';
      case UpdateFailureCode.signatureMismatch:
      case UpdateFailureCode.signatureMigrationRequired:
        return '安装包签名校验失败';
      default:
        return '本次更新未完成';
    }
  }

  /// 失败文案 + 逐通道诊断，便于在真机上判断是哪一段网络不通。
  String _errorBody() {
    final List<String> lines = <String>[
      if (_message.isNotEmpty) _message,
    ];
    final List<String> diagnostics =
        _result?.diagnostics ?? const <String>[];
    if (diagnostics.isNotEmpty) {
      lines.add('诊断：${diagnostics.join('\n')}');
    }
    return lines.join('\n');
  }

  static String _shortCert(String cert) => cert.length <= 16
      ? cert
      : '${cert.substring(0, 8)}…${cert.substring(cert.length - 8)}';

  static String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    super.key,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 17, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (body.isNotEmpty) ...<Widget>[
                const SizedBox(height: 5),
                Text(
                  body,
                  key: const Key('update_status_text'),
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11.5,
                    height: 1.55,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Padding(
          padding: EdgeInsets.only(top: 6, right: 7),
          child: SizedBox(
            width: 4,
            height: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.textFaint,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: AppColors.textFaint,
              fontSize: 11.5,
              height: 1.55,
            ),
          ),
        ),
      ],
    ),
  );
}
