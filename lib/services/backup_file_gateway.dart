import 'package:flutter/services.dart';

/// 用户选择保存位置后返回的事实。`null`（而不是异常）表示用户取消。
class SavedBackupLocation {
  const SavedBackupLocation({
    required this.name,
    required this.byteLength,
    this.uri,
  });

  final String name;
  final int byteLength;
  final String? uri;
}

/// 用户选中的备份文件。
class PickedBackupFile {
  const PickedBackupFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class BackupFileException implements Exception {
  const BackupFileException(this.message);

  final String message;

  @override
  String toString() => 'BackupFileException: $message';
}

/// 备份文件的读写出口。
///
/// 抽象成接口的两个原因：
/// 1. **可测**：单元测试用内存实现，不依赖 Android 文件选择器；
/// 2. **可替换**：将来若接入其它平台，只换实现不改业务逻辑。
abstract class BackupFileGateway {
  /// 让用户选择保存位置并写入。返回 null 表示用户取消。
  Future<SavedBackupLocation?> save(Uint8List bytes, String suggestedName);

  /// 让用户选择要读取的备份文件。返回 null 表示用户取消。
  Future<PickedBackupFile?> pick();
}

/// Android 实现：走系统文件选择器（SAF）。
///
/// 为什么必须是 SAF 而不是 App 私有目录：私有目录会随卸载一起删除，
/// 而签名迁移的第一步就是卸载旧版——存私有目录等于没备份。
class MethodChannelBackupFileGateway implements BackupFileGateway {
  const MethodChannelBackupFileGateway();

  static const MethodChannel _channel = MethodChannel('mind_council/backup');

  @override
  Future<SavedBackupLocation?> save(
    Uint8List bytes,
    String suggestedName,
  ) async {
    try {
      final Map<Object?, Object?>? result =
          await _channel.invokeMethod<Map<Object?, Object?>>(
        'saveBackup',
        <String, Object?>{'bytes': bytes, 'name': suggestedName},
      );
      if (result == null) return null;
      return SavedBackupLocation(
        name: result['name']?.toString() ?? suggestedName,
        byteLength: result['bytes'] is int
            ? result['bytes']! as int
            : bytes.length,
        uri: result['uri']?.toString(),
      );
    } on PlatformException catch (error) {
      throw BackupFileException(
        error.message ?? '保存备份失败（${error.code}）',
      );
    } on MissingPluginException {
      throw const BackupFileException('当前环境不支持系统文件选择器。');
    }
  }

  @override
  Future<PickedBackupFile?> pick() async {
    try {
      final Map<Object?, Object?>? result =
          await _channel.invokeMethod<Map<Object?, Object?>>('pickBackup');
      if (result == null) return null;
      final Object? rawBytes = result['bytes'];
      if (rawBytes is! Uint8List) {
        throw const BackupFileException('读取到的备份内容为空。');
      }
      return PickedBackupFile(
        name: result['name']?.toString() ?? 'backup.mcbak',
        bytes: rawBytes,
      );
    } on PlatformException catch (error) {
      throw BackupFileException(
        error.message ?? '读取备份失败（${error.code}）',
      );
    } on MissingPluginException {
      throw const BackupFileException('当前环境不支持系统文件选择器。');
    }
  }
}

/// 内存实现：测试与「无文件选择器」环境的替身。
class InMemoryBackupFileGateway implements BackupFileGateway {
  InMemoryBackupFileGateway({
    this.cancelled = false,
    String? pickedName,
    Uint8List? pickedBytes,
  }) : _pickedName = pickedName,
       _pickedBytes = pickedBytes;

  /// true 时两个方法都返回 null，模拟用户点了取消。
  bool cancelled;

  Uint8List? lastSavedBytes;
  String? lastSuggestedName;

  String? _pickedName;
  Uint8List? _pickedBytes;

  void providePickedFile(String name, Uint8List bytes) {
    _pickedName = name;
    _pickedBytes = bytes;
  }

  @override
  Future<SavedBackupLocation?> save(
    Uint8List bytes,
    String suggestedName,
  ) async {
    lastSavedBytes = bytes;
    lastSuggestedName = suggestedName;
    if (cancelled) return null;
    return SavedBackupLocation(
      name: suggestedName,
      byteLength: bytes.length,
      uri: 'memory://$suggestedName',
    );
  }

  @override
  Future<PickedBackupFile?> pick() async {
    if (cancelled) return null;
    final Uint8List? bytes = _pickedBytes;
    if (bytes == null) return null;
    return PickedBackupFile(name: _pickedName ?? 'backup.mcbak', bytes: bytes);
  }
}
