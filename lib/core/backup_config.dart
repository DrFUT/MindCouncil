/// v0.4.0 加密备份的固定参数。
///
/// 这里的所有常量都是「格式契约」的一部分：写进备份头、导入时逐项核对，
/// 任何一个不匹配都直接拒绝，而不是「尽力兼容」。
class BackupConfig {
  /// 文件魔数：出现在 `.mcbak` 第一行，便于人工确认文件类型。
  static const String magic = 'MCBAK';

  /// 当前容器格式版本。载荷结构或加密参数变化时才升。
  static const int formatVersion = 1;

  static const String fileExtension = '.mcbak';
  static const String mimeType = 'application/octet-stream';

  static const String appName = '主脑议会';
  static const String packageName = 'com.mindcouncil.mind_council';

  /// 加密参数。备份永远加密，不存在「明文备份」分支——
  /// 会议记录里有用户的家庭与财务细节，明文落盘本身就是缺陷。
  static const String encryptionAlgorithm = 'AES-256-GCM';
  static const String kdfAlgorithm = 'PBKDF2-HMAC-SHA256';
  static const int keyLengthBits = 256;
  static const int saltLength = 16;
  static const int nonceLength = 12;

  /// PBKDF2 迭代次数。210000 是 OWASP 对 PBKDF2-HMAC-SHA256 的建议下限量级。
  static const int kdfIterations = 210000;

  /// 允许的迭代次数区间。上限用于防止恶意备份头要求 10 亿次迭代把 App 卡死。
  static const int minKdfIterations = 10000;
  static const int maxKdfIterations = 2000000;

  /// 口令长度约束。空口令直接拒绝，不做「确认空口令」交互。
  static const int minPasswordLength = 8;
  static const int maxPasswordLength = 256;

  /// 备份文件体积上限。当前数据量级是几十 KB，64MB 已远超合理范围，
  /// 但足够容纳一个重度用户多年的会议记录。
  static const int maxFileBytes = 64 * 1024 * 1024;

  /// 解密后载荷的 JSON 嵌套深度上限，防御恶意构造的深层嵌套。
  static const int maxJsonDepth = 64;

  /// 单一容器的条数上限，防止「一个数组塞 100 万条」撑爆内存。
  static const int maxRecordsPerContainer = 20000;

  /// 载荷作用域。v0.4.0 只支持完整备份：部分导出会让引用断裂，
  /// 详见 docs/migration/DATA_INVENTORY.md 第 8 节。
  static const String scopeFull = 'full';

  /// 备份文件建议名称，例如 `MindCouncil-20260214-1530.mcbak`。
  static String suggestedFileName(DateTime at) {
    String two(int v) => v.toString().padLeft(2, '0');
    final String date =
        '${at.year}${two(at.month)}${two(at.day)}';
    final String time = '${two(at.hour)}${two(at.minute)}';
    return 'MindCouncil-$date-$time$fileExtension';
  }
}
