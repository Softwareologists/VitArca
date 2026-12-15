import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_health/core/security/aes_256_gcm.dart';
import 'package:open_health/core/security/pbkdf2.dart';

Uint8List _hex(String input) {
  final clean = input.replaceAll(RegExp(r'\s+'), '');
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _toHex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  const gcm = Aes256Gcm();

  group('Aes256Gcm NIST SP 800-38D vectors', () {
    test('Test Case 13: zero key, zero nonce, empty plaintext, empty AAD', () {
      final key = Uint8List(32);
      final nonce = Uint8List(12);
      final plaintext = Uint8List(0);

      final encrypted = gcm.encrypt(
        key: key,
        nonce: nonce,
        plaintext: plaintext,
      );
      expect(_toHex(encrypted.ciphertext), '');
      expect(_toHex(encrypted.tag), '530f8afbc74536b9a963b4f1c4cb738b');

      final decrypted = gcm.decrypt(
        key: key,
        nonce: nonce,
        ciphertext: encrypted.ciphertext,
        tag: encrypted.tag,
      );
      expect(decrypted, isNotNull);
      expect(decrypted, isEmpty);
    });

    test(
      'Test Case 14: zero key, zero nonce, 16-byte zero plaintext, empty AAD',
      () {
        final key = Uint8List(32);
        final nonce = Uint8List(12);
        final plaintext = Uint8List(16);

        final encrypted = gcm.encrypt(
          key: key,
          nonce: nonce,
          plaintext: plaintext,
        );
        expect(
          _toHex(encrypted.ciphertext),
          'cea7403d4d606b6e074ec5d3baf39d18',
        );
        expect(_toHex(encrypted.tag), 'd0d1c8a799996bf0265b98b5d48ab919');

        final decrypted = gcm.decrypt(
          key: key,
          nonce: nonce,
          ciphertext: encrypted.ciphertext,
          tag: encrypted.tag,
        );
        expect(decrypted, equals(plaintext));
      },
    );

    test('Test Case 16: non-zero key, 60-byte plaintext, 20-byte AAD', () {
      final key = _hex(
        'feffe9928665731c6d6a8f9467308308'
        'feffe9928665731c6d6a8f9467308308',
      );
      final nonce = _hex('cafebabefacedbaddecaf888');
      final plaintext = _hex(
        'd9313225f88406e5a55909c5aff5269a'
        '86a7a9531534f7da2e4c303d8a318a72'
        '1c3c0c95956809532fcf0e2449a6b525'
        'b16aedf5aa0de657ba637b39',
      );
      final aad = _hex('feedfacedeadbeeffeedfacedeadbeefabaddad2');

      final encrypted = gcm.encrypt(
        key: key,
        nonce: nonce,
        plaintext: plaintext,
        aad: aad,
      );
      expect(
        _toHex(encrypted.ciphertext),
        '522dc1f099567d07f47f37a32a84427d'
        '643a8cdcbfe5c0c97598a2bd2555d1aa'
        '8cb08e48590dbb3da7b08b1056828838'
        'c5f61e6393ba7a0abcc9f662',
      );
      expect(_toHex(encrypted.tag), '76fc6ece0f4e1768cddf8853bb2d551b');

      final decrypted = gcm.decrypt(
        key: key,
        nonce: nonce,
        ciphertext: encrypted.ciphertext,
        tag: encrypted.tag,
        aad: aad,
      );
      expect(decrypted, equals(plaintext));
    });

    test('rejects 1-bit tampering in ciphertext, tag, AAD, or nonce', () {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final nonce = Uint8List.fromList(List<int>.generate(12, (i) => i + 10));
      final aad = Uint8List.fromList(utf8.encode('OHBK-header-v1'));
      final plaintext = Uint8List.fromList(
        utf8.encode('Patient health record'),
      );

      final encrypted = gcm.encrypt(
        key: key,
        nonce: nonce,
        plaintext: plaintext,
        aad: aad,
      );

      final tamperedCipher = Uint8List.fromList(encrypted.ciphertext)
        ..[0] ^= 0x01;
      expect(
        gcm.decrypt(
          key: key,
          nonce: nonce,
          ciphertext: tamperedCipher,
          tag: encrypted.tag,
          aad: aad,
        ),
        isNull,
      );

      final tamperedTag = Uint8List.fromList(encrypted.tag)..[15] ^= 0x01;
      expect(
        gcm.decrypt(
          key: key,
          nonce: nonce,
          ciphertext: encrypted.ciphertext,
          tag: tamperedTag,
          aad: aad,
        ),
        isNull,
      );

      final tamperedAad = Uint8List.fromList(aad)..[0] ^= 0x01;
      expect(
        gcm.decrypt(
          key: key,
          nonce: nonce,
          ciphertext: encrypted.ciphertext,
          tag: encrypted.tag,
          aad: tamperedAad,
        ),
        isNull,
      );

      final tamperedNonce = Uint8List.fromList(nonce)..[0] ^= 0x01;
      expect(
        gcm.decrypt(
          key: key,
          nonce: tamperedNonce,
          ciphertext: encrypted.ciphertext,
          tag: encrypted.tag,
          aad: aad,
        ),
        isNull,
      );
    });
  });

  group('pbkdf2HmacSha256', () {
    test('matches standard PBKDF2-HMAC-SHA256 vector', () {
      final dk = pbkdf2HmacSha256(
        password: utf8.encode('password'),
        salt: Uint8List.fromList(utf8.encode('salt')),
        iterations: 4096,
        derivedKeyLength: 32,
      );
      expect(
        _toHex(dk),
        'c5e478d59288c841aa530db6845c4c8d'
        '962893a001ce4e11a4963873aa98134a',
      );
    });
  });
}
