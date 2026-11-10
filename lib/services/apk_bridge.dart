import 'dart:async';

import 'package:flutter/services.dart';

/// 已安装 App 的运行时信息：版本、SDK、自身签名指纹与安装权限状态。
///
/// `signingCertificateSha256` 是**本机当前安装包**的证书指纹，用来做
/// 「新 APK 必须来自同一个签名证书」的比较；这是 Android 覆盖安装的
/// 硬性前提，也是防止被换成他人重签包的最终防线。
class InstalledAppInfo {
  const InstalledAppInfo({
    required this.versionCode,
    required this.versionName,
    required this.sdkInt,
    required this.signingCertificateSha256,
    required this.canRequestPackageInstalls,
  });

  final int versionCode;
  final String versionName;
  final int sdkInt;
  final String signingCertificateSha256;
  final bool canRequestPackageInstalls;

  static const InstalledAppInfo unknown = InstalledAppInfo(
    versionCode: 0,
    versionName: '',
    sdkInt: 0,
    signingCertificateSha256: '',
    canRequestPackageInstalls: false,
  );
}

/// 对下载到本地的 APK 做独立体检的结果（由 Android 系统解析得到）。
class ApkInspection {
  const ApkInspection({
    required this.packageName,
    required this.versionCode,
    required this.versionName,
    required this.signingCertificateSha256,
  });

  final String packageName;
  final int versionCode;
  final String versionName;
  final String signingCertificateSha256;
}

/// 安装流程的最终状态。
enum InstallStatus {
  /// 已把安装会话交给系统，正在等用户确认。
  started,
  /// 系统弹出了「是否安装」确认界面。
  userAction,
  /// 系统报告安装成功（不含「已打开」）。
  installed,
  /// 用户主动取消。
  aborted,
  /// 系统因签名/包名/降级等原因拒绝。
  blocked,
  /// 与已安装版本不兼容。
  incompatible,
  /// 与已安装包冲突（通常是签名不同）。
  conflict,
  /// 存储空间不足。
  storage,
  /// 其它失败。
  failure,
}

class InstallEvent {
  const InstallEvent(this.status, {this.message = ''});

  final InstallStatus status;
  final String message;

  bool get isTerminal =>
      status == InstallStatus.installed ||
      status == InstallStatus.aborted ||
      status == InstallStatus.blocked ||
      status == InstallStatus.incompatible ||
      status == InstallStatus.conflict ||
      status == InstallStatus.storage ||
      status == InstallStatus.failure;
}

/// 安装桥接异常：把原生侧的失败原因原样带到 Dart 层分类展示。
class ApkBridgeException implements Exception {
  ApkBridgeException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'ApkBridgeException($code): $message';
}

/// Android 原生能力抽象。抽成接口的目的只有一个：更新器逻辑可以在
/// 纯 Dart 测试里跑，不需要真机。
abstract class ApkBridge {
  /// 读取本机已安装 App 的版本与签名指纹。
  Future<InstalledAppInfo> installedInfo();

  /// 用系统解析器读取一个 APK 文件的包名/版本/签名指纹。
  /// 文件损坏时抛 [ApkBridgeException]（code = `invalid_apk`）。
  Future<ApkInspection> inspectApk(String path);

  /// 是否已被授予「安装未知应用」权限。
  Future<bool> canRequestPackageInstalls();

  /// 跳转系统设置页，引导用户为本 App 打开「安装未知应用」。
  Future<void> openUnknownSourcesSettings();

  /// 把 APK 交给系统安装程序（PackageInstaller 会话 + 系统确认界面）。
  /// 本方法只表示「已提交」，最终结果通过 [installEvents] 返回。
  Future<void> startInstall(String path);

  /// 更新文件存放目录（App 私有缓存目录下的 updates/）。
  Future<String> updatesDirectory();

  /// 安装过程中的状态事件。
  Stream<InstallEvent> get installEvents;
}

/// 通过 MethodChannel 调用 MainActivity 里的原生实现。
class MethodChannelApkBridge implements ApkBridge {
  MethodChannelApkBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  static const String channelName = 'mind_council/updater';

  final MethodChannel _channel;
  final StreamController<InstallEvent> _events =
      StreamController<InstallEvent>.broadcast();
  InstalledAppInfo _cached = InstalledAppInfo.unknown;

  @override
  Stream<InstallEvent> get installEvents => _events.stream;

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'installEvent') {
      final Object? args = call.arguments;
      if (args is Map) {
        final String raw = '${args['status'] ?? ''}';
        _events.add(
          InstallEvent(
            _statusFromNative(raw),
            message: '${args['message'] ?? ''}',
          ),
        );
      }
      return null;
    }
    return null;
  }

  static InstallStatus _statusFromNative(String raw) {
    switch (raw) {
      case 'installed':
        return InstallStatus.installed;
      case 'user_action':
        return InstallStatus.userAction;
      case 'aborted':
        return InstallStatus.aborted;
      case 'blocked':
        return InstallStatus.blocked;
      case 'incompatible':
        return InstallStatus.incompatible;
      case 'conflict':
        return InstallStatus.conflict;
      case 'storage':
        return InstallStatus.storage;
      case 'started':
        return InstallStatus.started;
      default:
        return InstallStatus.failure;
    }
  }

  @override
  Future<InstalledAppInfo> installedInfo() async {
    try {
      final Map<Object?, Object?>? result = await _channel
          .invokeMapMethod<Object?, Object?>('getInstalledInfo');
      if (result == null) return _cached;
      _cached = InstalledAppInfo(
        versionCode: _asInt(result['versionCode']),
        versionName: '${result['versionName'] ?? ''}',
        sdkInt: _asInt(result['sdkInt']),
        signingCertificateSha256:
            '${result['signingCertificateSha256'] ?? ''}'.toLowerCase(),
        canRequestPackageInstalls: result['canRequestPackageInstalls'] == true,
      );
      return _cached;
    } on PlatformException catch (e) {
      throw ApkBridgeException(e.code, e.message ?? '读取应用信息失败');
    } on MissingPluginException {
      // 非 Android 环境（桌面/测试）没有原生实现：返回未知，不崩溃。
      return _cached;
    }
  }

  @override
  Future<ApkInspection> inspectApk(String path) async {
    try {
      final Map<Object?, Object?>? result = await _channel
          .invokeMapMethod<Object?, Object?>('inspectApk', <String, Object?>{
            'path': path,
          });
      if (result == null) {
        throw ApkBridgeException('invalid_apk', '系统无法解析该安装包');
      }
      return ApkInspection(
        packageName: '${result['packageName'] ?? ''}',
        versionCode: _asInt(result['versionCode']),
        versionName: '${result['versionName'] ?? ''}',
        signingCertificateSha256:
            '${result['signingCertificateSha256'] ?? ''}'.toLowerCase(),
      );
    } on PlatformException catch (e) {
      throw ApkBridgeException(e.code, e.message ?? '解析安装包失败');
    } on MissingPluginException {
      throw ApkBridgeException('unsupported', '当前平台不支持校验安装包');
    }
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    try {
      final bool? result = await _channel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openUnknownSourcesSettings() async {
    try {
      await _channel.invokeMethod<void>('openUnknownSourcesSettings');
    } on MissingPluginException {
      throw ApkBridgeException('unsupported', '当前平台不支持安装应用');
    }
  }

  @override
  Future<void> startInstall(String path) async {
    try {
      await _channel.invokeMethod<void>('startInstall', <String, Object?>{
        'path': path,
      });
    } on PlatformException catch (e) {
      throw ApkBridgeException(e.code, e.message ?? '启动安装程序失败');
    } on MissingPluginException {
      throw ApkBridgeException('unsupported', '当前平台不支持安装应用');
    }
  }

  @override
  Future<String> updatesDirectory() async {
    try {
      final String? result = await _channel.invokeMethod<String>(
        'getUpdatesDirectory',
      );
      return result ?? '';
    } on MissingPluginException {
      return '';
    }
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}
