import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mind_council/core/backup_config.dart';
import 'package:mind_council/services/backup_crypto.dart';

/// PBKDF2-HMAC-SHA256 的公开标准向量（RFC 7914 §11 引用、被广泛复现的一组）。
/// 用它证明「我们真的在做 PBKDF2-HMAC-SHA256」，而不是某个自造的派生函数。
const Map<int, String> _pbkdf2Vectors = <int, String>{
  1:
      '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
  2:
      'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
  4096:
      'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
};

String _hex(List<int> bytes) =>
    bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('PBKDF2-HMAC-SHA256 与标准向量一致', () {
    for (final MapEntry<int, String> entry in _pbkdf2Vectors.entries) {
      test('password/salt @ ${entry.key} 次迭代', () async {
        const BackupCrypto crypto = BackupCrypto(iterations: 4096);
        final SecretKey key = await crypto.deriveKey(
          password: 'password',
          salt: utf8.encode('salt'),
          iterationsOverride: entry.key,
        );
        final List<int> bytes = await key.extractBytes();
        expect(bytes.length, 32, reason: '必须是 256 位密钥');
        expect(_hex(bytes), entry.value);
      });
    }
  });

  group('加密与解密', () {
    const BackupCrypto crypto = BackupCrypto(iterations: 10000);
    const List<int> aad = <int>[1, 2, 3, 4];

    Future<BackupSealed> seal(String plain) => crypto.seal(
      plaintext: utf8.encode(plain),
      password: 'correct-horse-2026',
      aad: aad,
      salt: crypto.newSalt(),
      nonce: crypto.newNonce(),
    );

    test('往返后原文一字不差', () async {
      const String plain = '会议记录：要不要提前还房贷？\n'
          '备注含「引号」、反引号 ` 与 emoji 🧠。';
      final BackupSealed sealed = await seal(plain);
      final List<int> clear = await crypto.open(
        cipherBytes: sealed.cipherBytes,
        password: 'correct-horse-2026',
        aad: aad,
        salt: sealed.salt,
        nonce: sealed.nonce,
        kdfIterations: 10000,
      );
      expect(utf8.decode(clear), plain);
    });

    test('口令错误时失败，且错误信息不区分「口令错」与「被篡改」', () async {
      final BackupSealed sealed = await seal('数据');
      await expectLater(
        crypto.open(
          cipherBytes: sealed.cipherBytes,
          password: 'wrong-password-here',
          aad: aad,
          salt: sealed.salt,
          nonce: sealed.nonce,
          kdfIterations: 10000,
        ),
        throwsA(
          isA<BackupCryptoException>().having(
            (BackupCryptoException e) => e.failure,
            'failure',
            BackupCryptoFailure.decryptFailed,
          ),
        ),
      );
    });

    test('篡改密文任意一位都会失败（GCM 认证）', () async {
      final BackupSealed sealed = await seal('一段足够长的会议正文，用于测试篡改。');
      final List<int> tampered = List<int>.from(sealed.cipherBytes);
      tampered[3] ^= 0x01;
      await expectLater(
        crypto.open(
          cipherBytes: tampered,
          password: 'correct-horse-2026',
          aad: aad,
          salt: sealed.salt,
          nonce: sealed.nonce,
          kdfIterations: 10000,
        ),
        throwsA(isA<BackupCryptoException>()),
      );
    });

    test('篡改 GCM 标签同样失败', () async {
      final BackupSealed sealed = await seal('正文');
      final List<int> tampered = List<int>.from(sealed.cipherBytes);
      tampered[tampered.length - 1] ^= 0xFF;
      await expectLater(
        crypto.open(
          cipherBytes: tampered,
          password: 'correct-horse-2026',
          aad: aad,
          salt: sealed.salt,
          nonce: sealed.nonce,
          kdfIterations: 10000,
        ),
        throwsA(isA<BackupCryptoException>()),
      );
    });

    test('AAD 被改动（等价于备份头被改）会失败', () async {
      final BackupSealed sealed = await seal('正文');
      await expectLater(
        crypto.open(
          cipherBytes: sealed.cipherBytes,
          password: 'correct-horse-2026',
          aad: <int>[1, 2, 3, 5],
          salt: sealed.salt,
          nonce: sealed.nonce,
          kdfIterations: 10000,
        ),
        throwsA(isA<BackupCryptoException>()),
      );
    });

    test('salt 不同则同一口令派生的密钥不同', () async {
      const BackupCrypto crypto = BackupCrypto(iterations: 10000);
      final SecretKey a = await crypto.deriveKey(
        password: 'same-password',
        salt: crypto.newSalt(),
      );
      final SecretKey b = await crypto.deriveKey(
        password: 'same-password',
        salt: crypto.newSalt(),
      );
      expect(await a.extractBytes(), isNot(await b.extractBytes()));
    });

    test('每次加密都产生新的 salt 与 nonce', () async {
      final BackupSealed first = await seal('同样的内容');
      final BackupSealed second = await seal('同样的内容');
      expect(first.salt, isNot(second.salt));
      expect(first.nonce, isNot(second.nonce));
      expect(first.cipherBytes, isNot(second.cipherBytes));
    });
  });

  group('口令与参数校验', () {
    const BackupCrypto crypto = BackupCrypto(iterations: 10000);

    test('空口令被拒绝', () async {
      await expectLater(
        crypto.seal(
          plaintext: <int>[1],
          password: '',
          aad: const <int>[],
          salt: crypto.newSalt(),
          nonce: crypto.newNonce(),
        ),
        throwsA(
          isA<BackupCryptoException>().having(
            (BackupCryptoException e) => e.failure,
            'failure',
            BackupCryptoFailure.emptyPassword,
          ),
        ),
      );
    });

    test('过短口令被拒绝', () async {
      await expectLater(
        crypto.seal(
          plaintext: <int>[1],
          password: '1234567',
          aad: const <int>[],
          salt: crypto.newSalt(),
          nonce: crypto.newNonce(),
        ),
        throwsA(
          isA<BackupCryptoException>().having(
            (BackupCryptoException e) => e.failure,
            'failure',
            BackupCryptoFailure.passwordTooShort,
          ),
        ),
      );
    });

    test('salt / nonce 长度不对直接拒绝', () async {
      await expectLater(
        crypto.seal(
          plaintext: <int>[1],
          password: 'correct-horse-2026',
          aad: const <int>[],
          salt: <int>[1, 2, 3],
          nonce: crypto.newNonce(),
        ),
        throwsA(isA<BackupCryptoException>()),
      );
      await expectLater(
        crypto.seal(
          plaintext: <int>[1],
          password: 'correct-horse-2026',
          aad: const <int>[],
          salt: crypto.newSalt(),
          nonce: <int>[1, 2],
        ),
        throwsA(isA<BackupCryptoException>()),
      );
    });

    test('解密时迭代次数超出允许区间会被拒绝（防 DoS）', () async {
      final BackupSealed sealed = await crypto.seal(
        plaintext: <int>[1, 2, 3],
        password: 'correct-horse-2026',
        aad: const <int>[],
        salt: crypto.newSalt(),
        nonce: crypto.newNonce(),
      );
      await expectLater(
        crypto.open(
          cipherBytes: sealed.cipherBytes,
          password: 'correct-horse-2026',
          aad: const <int>[],
          salt: sealed.salt,
          nonce: sealed.nonce,
          kdfIterations: 999999999,
        ),
        throwsA(isA<BackupCryptoException>()),
      );
    });

    test('默认迭代次数与格式契约一致', () {
      expect(const BackupCrypto().iterations, BackupConfig.kdfIterations);
      expect(BackupConfig.kdfIterations >= BackupConfig.minKdfIterations, isTrue);
    });
  });
}
