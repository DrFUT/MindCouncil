import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'package:mind_council/core/backup_config.dart';

/// 加密层失败原因。刻意把「口令错误」与「文件被篡改」合并成同一个码：
/// GCM 的认证失败在密码学上无法区分这两者，分开报错只会给攻击者送信息。
enum BackupCryptoFailure {
  emptyPassword('请设置备份口令'),
  passwordTooShort('备份口令至少 ${BackupConfig.minPasswordLength} 位'),
  passwordTooLong('备份口令过长'),
  invalidParameters('备份参数非法'),
  decryptFailed('口令错误，或备份文件已被修改'),
  unsupportedEnvironment('当前设备不支持所需加密算法');

  const BackupCryptoFailure(this.message);

  final String message;
}

class BackupCryptoException implements Exception {
  const BackupCryptoException(this.failure, {this.cause});

  final BackupCryptoFailure failure;
  final Object? cause;

  String get message => failure.message;

  @override
  String toString() => 'BackupCryptoException(${failure.name})';
}

/// 一次加密产出的全部材料（盐与 nonce 是公开随机量，可以进备份头）。
class BackupSealed {
  const BackupSealed({
    required this.cipherBytes,
    required this.salt,
    required this.nonce,
  });

  final Uint8List cipherBytes;
  final Uint8List salt;
  final Uint8List nonce;
}

/// `.mcbak` 的加密实现：PBKDF2-HMAC-SHA256 派生密钥 + AES-256-GCM 认证加密。
///
/// 为什么选这两个：
/// * AES-GCM 是认证加密（AEAD），密文自带完整性标签。文件被改一位、被截断、
///   被拼接，解密都会直接失败，不存在「改坏了还能读出一半会议」的情况；
/// * PBKDF2 是口令派生的最保守选择（不像 Argon2 需要额外原生依赖），
///   NIST / OWASP 都给出明确的迭代下限，可审计。
///
/// 两个算法都由 `cryptography` 包提供，本项目**不自研任何密码学原语**。
class BackupCrypto {
  const BackupCrypto({
    this.iterations = BackupConfig.kdfIterations,
    Random? random,
  }) : _random = random;

  /// 派生迭代次数。默认取格式契约值；测试可传小值加速，但解密侧一律
  /// 以备份头里记录的值为准，不信任调用方。
  final int iterations;

  final Random? _random;

  Random get _source => _random ?? Random.secure();

  /// 派生 256 位密钥。salt 与 iterations 都参与，因此同一口令在不同备份里
  /// 得到的密钥不同（每次导出重新随机 salt，防止跨文件比对）。
  ///
  /// 这里**不**校验迭代次数的合理区间：本方法既用于加密（次数来自本机常量），
  /// 也用于解密（次数来自可能被篡改的备份头）。把区间校验放在信任边界
  /// （[open]）而不是原语上，才能既保住 DoS 防护、又让本方法可用于
  /// RFC 标准向量测试。
  Future<SecretKey> deriveKey({
    required String password,
    required List<int> salt,
    int? iterationsOverride,
  }) async {
    _validatePassword(password);
    final int rounds = iterationsOverride ?? iterations;
    if (rounds < 1) {
      throw const BackupCryptoException(BackupCryptoFailure.invalidParameters);
    }
    // 只要求 salt 非空：**16 字节这个长度由格式层保证**
    // （BackupManifest.parse 与 BackupService 都逐字节核对），
    // 原语这一层不锁死长度，才能直接用 RFC 标准向量验证派生结果。
    if (salt.isEmpty) {
      throw const BackupCryptoException(BackupCryptoFailure.invalidParameters);
    }
    final Pbkdf2 pbkdf2 = Pbkdf2.hmacSha256(
      iterations: rounds,
      bits: BackupConfig.keyLengthBits,
    );
    try {
      return await pbkdf2.deriveKey(
        secretKey: SecretKey(utf8.encode(password)),
        nonce: salt,
      );
    } on Object catch (error) {
      throw BackupCryptoException(
        BackupCryptoFailure.unsupportedEnvironment,
        cause: error,
      );
    }
  }

  /// 生成新的 salt（16 字节）。每次导出都重新随机，因此同一口令在不同备份里
  /// 派生出不同密钥，两个备份文件无法通过比对密文判断「是不是同一份数据」。
  Uint8List newSalt() => _randomBytes(BackupConfig.saltLength);

  /// 生成新的 nonce（12 字节，GCM 标准长度）。
  Uint8List newNonce() => _randomBytes(BackupConfig.nonceLength);

  /// 加密载荷。`salt` / `nonce` 由调用方先算好，因为备份头里要写入它们、
  /// 而备份头又作为 AAD 参与认证——顺序必须是：先有 salt/nonce → 组头 → 再加密。
  Future<BackupSealed> seal({
    required List<int> plaintext,
    required String password,
    required List<int> aad,
    required List<int> salt,
    required List<int> nonce,
  }) async {
    if (salt.length != BackupConfig.saltLength ||
        nonce.length != BackupConfig.nonceLength) {
      throw const BackupCryptoException(BackupCryptoFailure.invalidParameters);
    }
    final SecretKey key = await deriveKey(password: password, salt: salt);
    final AesGcm cipher = AesGcm.with256bits();
    final SecretBox box = await cipher.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
      aad: aad,
    );
    // 密文按「cipherText || mac」拼接：nonce 与 salt 已经在备份头里，
    // 不重复存放，避免出现「头里一套、密文里一套」的不一致。
    final List<int> combined = <int>[
      ...box.cipherText,
      ...box.mac.bytes,
    ];
    return BackupSealed(
      cipherBytes: Uint8List.fromList(combined),
      salt: Uint8List.fromList(salt),
      nonce: Uint8List.fromList(nonce),
    );
  }

  /// 解密载荷。失败一律抛 [BackupCryptoFailure.decryptFailed]。
  Future<Uint8List> open({
    required List<int> cipherBytes,
    required String password,
    required List<int> aad,
    required List<int> salt,
    required List<int> nonce,
    required int kdfIterations,
  }) async {
    _validatePassword(password);
    // 信任边界校验：迭代次数来自备份头（可能被篡改），
    // 过高会让导入卡死几十分钟，过低会让离线爆破变便宜，两头都必须拦住。
    if (kdfIterations < BackupConfig.minKdfIterations ||
        kdfIterations > BackupConfig.maxKdfIterations) {
      throw const BackupCryptoException(BackupCryptoFailure.invalidParameters);
    }
    final AesGcm cipher = AesGcm.with256bits();
    final int macLength = cipher.macAlgorithm.macLength;
    if (cipherBytes.length <= macLength ||
        nonce.length != BackupConfig.nonceLength) {
      throw const BackupCryptoException(BackupCryptoFailure.invalidParameters);
    }
    final List<int> body = cipherBytes.sublist(0, cipherBytes.length - macLength);
    final List<int> mac = cipherBytes.sublist(cipherBytes.length - macLength);
    final SecretKey key = await deriveKey(
      password: password,
      salt: salt,
      iterationsOverride: kdfIterations,
    );
    try {
      final List<int> clear = await cipher.decrypt(
        SecretBox(body, nonce: nonce, mac: Mac(mac)),
        secretKey: key,
        aad: aad,
      );
      return Uint8List.fromList(clear);
    } on Object {
      // 认证失败、口令错误、密文被截断、AAD 不一致都落到这里，且不可区分。
      throw const BackupCryptoException(BackupCryptoFailure.decryptFailed);
    }
  }

  void _validatePassword(String password) {
    if (password.isEmpty) {
      throw const BackupCryptoException(BackupCryptoFailure.emptyPassword);
    }
    if (password.length < BackupConfig.minPasswordLength) {
      throw const BackupCryptoException(BackupCryptoFailure.passwordTooShort);
    }
    if (password.length > BackupConfig.maxPasswordLength) {
      throw const BackupCryptoException(BackupCryptoFailure.passwordTooLong);
    }
  }

  Uint8List _randomBytes(int length) {
    final Uint8List bytes = Uint8List(length);
    for (int i = 0; i < length; i++) {
      bytes[i] = _source.nextInt(256);
    }
    return bytes;
  }
}
