import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 一次成功检查的缓存快照，用于 `ETag / If-None-Match / 304 Not Modified`。
///
/// 304 响应没有 body，所以必须把「上一次的 Release 元数据」和「上一次的
/// 清单原文」都留下来，才能在 304 时复用，并且照样跑完整的交叉校验。
/// 缓存里只有公开的发行元数据，不含任何凭据或用户数据。
class CachedReleaseCheck {
  const CachedReleaseCheck({
    required this.etag,
    required this.channel,
    required this.tagName,
    required this.releaseJson,
    required this.manifestJson,
  });

  final String etag;
  final String channel;
  final String tagName;
  final String releaseJson;
  final String manifestJson;

  bool get isUsable =>
      channel.isNotEmpty &&
      tagName.isNotEmpty &&
      releaseJson.isNotEmpty &&
      manifestJson.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'etag': etag,
    'channel': channel,
    'tagName': tagName,
    'releaseJson': releaseJson,
    'manifestJson': manifestJson,
  };

  String encode() => jsonEncode(toJson());

  static CachedReleaseCheck? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Map<String, dynamic> map = Map<String, dynamic>.from(decoded);
      final CachedReleaseCheck value = CachedReleaseCheck(
        etag: _asString(map['etag']),
        channel: _asString(map['channel']),
        tagName: _asString(map['tagName']),
        releaseJson: _asString(map['releaseJson']),
        manifestJson: _asString(map['manifestJson']),
      );
      return value.isUsable ? value : null;
    } catch (_) {
      return null;
    }
  }

  static String _asString(Object? value) => value is String ? value : '';
}

/// 缓存读写接口。测试注入内存实现；生产用 SharedPreferences。
abstract class UpdateCacheStore {
  Future<CachedReleaseCheck?> read();
  Future<void> write(CachedReleaseCheck value);
  Future<void> clear();
}

class InMemoryUpdateCacheStore implements UpdateCacheStore {
  InMemoryUpdateCacheStore([this.value]);

  CachedReleaseCheck? value;

  @override
  Future<CachedReleaseCheck?> read() async => value;

  @override
  Future<void> write(CachedReleaseCheck value) async => this.value = value;

  @override
  Future<void> clear() async => value = null;
}

/// 生产实现。缓存是**可选的加速**，任何读写失败都只当没有缓存，
/// 绝不因为偏好存储异常而让「检查更新」失败。
class SharedPreferencesUpdateCacheStore implements UpdateCacheStore {
  static const String cacheKey = 'mind_council.update.release_cache.v1';

  @override
  Future<CachedReleaseCheck?> read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      return CachedReleaseCheck.tryParse(prefs.getString(cacheKey));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(CachedReleaseCheck value) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(cacheKey, value.encode());
    } catch (_) {
      // 缓存写不进去不影响本次检查结果。
    }
  }

  @override
  Future<void> clear() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(cacheKey);
    } catch (_) {
      // 同上。
    }
  }
}
