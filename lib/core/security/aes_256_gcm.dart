import 'dart:typed_data';

import 'package:open_health/core/security/pbkdf2.dart';

class AesGcmCiphertext {
  const AesGcmCiphertext({required this.ciphertext, required this.tag});

  final Uint8List ciphertext;
  final Uint8List tag;
}

class Aes256Gcm {
  const Aes256Gcm();

  static const int keyLengthBytes = 32;
  static const int nonceLengthBytes = 12;
  static const int tagLengthBytes = 16;

  AesGcmCiphertext encrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List plaintext,
    Uint8List? aad,
  }) {
    _validateKeyAndNonce(key, nonce);
    final roundKeys = _expandKey256(key);

    final h = _aesEncryptBlock(Uint8List(16), roundKeys);
    final j0 = Uint8List(16)
      ..setRange(0, nonceLengthBytes, nonce)
      ..[15] = 1;

    final icb = Uint8List.fromList(j0);
    _inc32(icb);
    final ciphertext = _gctr(roundKeys, icb, plaintext);

    final authInput = _buildAuthTagInput(aad ?? Uint8List(0), ciphertext);
    final s = _ghash(h, authInput);
    final tag = _gctr(roundKeys, j0, s);

    return AesGcmCiphertext(ciphertext: ciphertext, tag: tag);
  }

  Uint8List? decrypt({
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List ciphertext,
    required Uint8List tag,
    Uint8List? aad,
  }) {
    _validateKeyAndNonce(key, nonce);
    if (tag.length != tagLengthBytes) {
      return null;
    }

    final roundKeys = _expandKey256(key);
    final h = _aesEncryptBlock(Uint8List(16), roundKeys);
    final j0 = Uint8List(16)
      ..setRange(0, nonceLengthBytes, nonce)
      ..[15] = 1;

    final authInput = _buildAuthTagInput(aad ?? Uint8List(0), ciphertext);
    final s = _ghash(h, authInput);
    final expectedTag = _gctr(roundKeys, j0, s);

    if (!constantTimeBytesEqual(tag, expectedTag)) {
      return null;
    }

    final icb = Uint8List.fromList(j0);
    _inc32(icb);
    return _gctr(roundKeys, icb, ciphertext);
  }

  static void _validateKeyAndNonce(Uint8List key, Uint8List nonce) {
    if (key.length != keyLengthBytes) {
      throw ArgumentError.value(
        key.length,
        'key',
        'AES-256-GCM requires a 32-byte key.',
      );
    }
    if (nonce.length != nonceLengthBytes) {
      throw ArgumentError.value(
        nonce.length,
        'nonce',
        'AES-256-GCM requires a 12-byte nonce.',
      );
    }
  }

  static Uint8List _gctr(Uint32List roundKeys, Uint8List icb, Uint8List input) {
    if (input.isEmpty) return Uint8List(0);
    final output = Uint8List(input.length);
    final counter = Uint8List.fromList(icb);

    for (var offset = 0; offset < input.length; offset += 16) {
      final keystream = _aesEncryptBlock(counter, roundKeys);
      final blockLen = (input.length - offset < 16)
          ? (input.length - offset)
          : 16;
      for (var i = 0; i < blockLen; i++) {
        output[offset + i] = input[offset + i] ^ keystream[i];
      }
      _inc32(counter);
    }
    return output;
  }

  static void _inc32(Uint8List counterBlock) {
    for (var i = 15; i >= 12; i--) {
      final next = (counterBlock[i] + 1) & 0xff;
      counterBlock[i] = next;
      if (next != 0) break;
    }
  }

  static Uint8List _buildAuthTagInput(Uint8List aad, Uint8List ciphertext) {
    final aadPad = (16 - (aad.length % 16)) % 16;
    final ctPad = (16 - (ciphertext.length % 16)) % 16;
    final total = aad.length + aadPad + ciphertext.length + ctPad + 16;
    final buffer = Uint8List(total);

    var offset = 0;
    buffer.setRange(offset, offset + aad.length, aad);
    offset += aad.length + aadPad;

    buffer.setRange(offset, offset + ciphertext.length, ciphertext);
    offset += ciphertext.length + ctPad;

    _writeUint64BigEndian(buffer, offset, aad.length * 8);
    _writeUint64BigEndian(buffer, offset + 8, ciphertext.length * 8);
    return buffer;
  }

  static void _writeUint64BigEndian(Uint8List out, int offset, int value) {
    final hi = (value ~/ 0x100000000) & 0xffffffff;
    final lo = value & 0xffffffff;
    out[offset] = (hi >> 24) & 0xff;
    out[offset + 1] = (hi >> 16) & 0xff;
    out[offset + 2] = (hi >> 8) & 0xff;
    out[offset + 3] = hi & 0xff;
    out[offset + 4] = (lo >> 24) & 0xff;
    out[offset + 5] = (lo >> 16) & 0xff;
    out[offset + 6] = (lo >> 8) & 0xff;
    out[offset + 7] = lo & 0xff;
  }

  static Uint8List _ghash(Uint8List h, Uint8List paddedInput) {
    final y = Uint8List(16);
    for (var offset = 0; offset < paddedInput.length; offset += 16) {
      for (var i = 0; i < 16; i++) {
        y[i] ^= paddedInput[offset + i];
      }
      _gf128Multiply(y, h);
    }
    return y;
  }

  // NIST SP 800-38D Algorithm 1 over GF(2^128) with reduction polynomial 0xE1.
  static void _gf128Multiply(Uint8List x, Uint8List y) {
    final z = Uint8List(16);
    final v = Uint8List.fromList(y);

    for (var byteIdx = 0; byteIdx < 16; byteIdx++) {
      final b = x[byteIdx];
      for (var bit = 7; bit >= 0; bit--) {
        if (((b >> bit) & 1) != 0) {
          for (var i = 0; i < 16; i++) {
            z[i] ^= v[i];
          }
        }
        final lsb = v[15] & 1;
        for (var i = 15; i > 0; i--) {
          v[i] = ((v[i] >> 1) | ((v[i - 1] & 1) << 7)) & 0xff;
        }
        v[0] = (v[0] >> 1) & 0xff;
        if (lsb != 0) {
          v[0] ^= 0xe1;
        }
      }
    }

    x.setAll(0, z);
  }

  static Uint32List _expandKey256(Uint8List key) {
    const nk = 8;
    const nr = 14;
    const totalWords = 4 * (nr + 1);
    final w = Uint32List(totalWords);

    for (var i = 0; i < nk; i++) {
      w[i] =
          (key[4 * i] << 24) |
          (key[4 * i + 1] << 16) |
          (key[4 * i + 2] << 8) |
          key[4 * i + 3];
    }

    for (var i = nk; i < totalWords; i++) {
      var temp = w[i - 1];
      if (i % nk == 0) {
        temp = _subWord(_rotWord(temp)) ^ (_rcon[i ~/ nk] << 24);
      } else if (i % nk == 4) {
        temp = _subWord(temp);
      }
      w[i] = (w[i - nk] ^ temp) & 0xffffffff;
    }

    return w;
  }

  static int _rotWord(int word) =>
      ((word << 8) & 0xffffffff) | ((word >> 24) & 0xff);

  static int _subWord(int word) {
    return (_sbox[(word >> 24) & 0xff] << 24) |
        (_sbox[(word >> 16) & 0xff] << 16) |
        (_sbox[(word >> 8) & 0xff] << 8) |
        _sbox[word & 0xff];
  }

  static Uint8List _aesEncryptBlock(Uint8List input, Uint32List roundKeys) {
    final state = Uint8List.fromList(input);
    _addRoundKey(state, roundKeys, 0);

    for (var round = 1; round < 14; round++) {
      _subBytes(state);
      _shiftRows(state);
      _mixColumns(state);
      _addRoundKey(state, roundKeys, round * 4);
    }

    _subBytes(state);
    _shiftRows(state);
    _addRoundKey(state, roundKeys, 14 * 4);
    return state;
  }

  static void _addRoundKey(Uint8List state, Uint32List w, int wordOffset) {
    for (var col = 0; col < 4; col++) {
      final k = w[wordOffset + col];
      final base = col * 4;
      state[base] ^= (k >> 24) & 0xff;
      state[base + 1] ^= (k >> 16) & 0xff;
      state[base + 2] ^= (k >> 8) & 0xff;
      state[base + 3] ^= k & 0xff;
    }
  }

  static void _subBytes(Uint8List state) {
    for (var i = 0; i < 16; i++) {
      state[i] = _sbox[state[i]];
    }
  }

  static void _shiftRows(Uint8List s) {
    // Row 1: shift left by 1 (indices 1, 5, 9, 13)
    var tmp = s[1];
    s[1] = s[5];
    s[5] = s[9];
    s[9] = s[13];
    s[13] = tmp;

    // Row 2: shift left by 2 (indices 2, 6, 10, 14)
    tmp = s[2];
    s[2] = s[10];
    s[10] = tmp;
    tmp = s[6];
    s[6] = s[14];
    s[14] = tmp;

    // Row 3: shift left by 3 (indices 3, 7, 11, 15)
    tmp = s[15];
    s[15] = s[11];
    s[11] = s[7];
    s[7] = s[3];
    s[3] = tmp;
  }

  static void _mixColumns(Uint8List s) {
    for (var col = 0; col < 4; col++) {
      final base = col * 4;
      final a0 = s[base];
      final a1 = s[base + 1];
      final a2 = s[base + 2];
      final a3 = s[base + 3];

      s[base] = _xtime(a0) ^ _mul3(a1) ^ a2 ^ a3;
      s[base + 1] = a0 ^ _xtime(a1) ^ _mul3(a2) ^ a3;
      s[base + 2] = a0 ^ a1 ^ _xtime(a2) ^ _mul3(a3);
      s[base + 3] = _mul3(a0) ^ a1 ^ a2 ^ _xtime(a3);
    }
  }

  static int _xtime(int x) {
    final shifted = (x << 1) & 0xff;
    return (x & 0x80) != 0 ? (shifted ^ 0x1b) : shifted;
  }

  static int _mul3(int x) => _xtime(x) ^ x;

  static const List<int> _rcon = [
    0x00,
    0x01,
    0x02,
    0x04,
    0x08,
    0x10,
    0x20,
    0x40,
    0x80,
    0x1b,
    0x36,
  ];

  static const List<int> _sbox = [
    0x63,
    0x7c,
    0x77,
    0x7b,
    0xf2,
    0x6b,
    0x6f,
    0xc5,
    0x30,
    0x01,
    0x67,
    0x2b,
    0xfe,
    0xd7,
    0xab,
    0x76,
    0xca,
    0x82,
    0xc9,
    0x7d,
    0xfa,
    0x59,
    0x47,
    0xf0,
    0xad,
    0xd4,
    0xa2,
    0xaf,
    0x9c,
    0xa4,
    0x72,
    0xc0,
    0xb7,
    0xfd,
    0x93,
    0x26,
    0x36,
    0x3f,
    0xf7,
    0xcc,
    0x34,
    0xa5,
    0xe5,
    0xf1,
    0x71,
    0xd8,
    0x31,
    0x15,
    0x04,
    0xc7,
    0x23,
    0xc3,
    0x18,
    0x96,
    0x05,
    0x9a,
    0x07,
    0x12,
    0x80,
    0xe2,
    0xeb,
    0x27,
    0xb2,
    0x75,
    0x09,
    0x83,
    0x2c,
    0x1a,
    0x1b,
    0x6e,
    0x5a,
    0xa0,
    0x52,
    0x3b,
    0xd6,
    0xb3,
    0x29,
    0xe3,
    0x2f,
    0x84,
    0x53,
    0xd1,
    0x00,
    0xed,
    0x20,
    0xfc,
    0xb1,
    0x5b,
    0x6a,
    0xcb,
    0xbe,
    0x39,
    0x4a,
    0x4c,
    0x58,
    0xcf,
    0xd0,
    0xef,
    0xaa,
    0xfb,
    0x43,
    0x4d,
    0x33,
    0x85,
    0x45,
    0xf9,
    0x02,
    0x7f,
    0x50,
    0x3c,
    0x9f,
    0xa8,
    0x51,
    0xa3,
    0x40,
    0x8f,
    0x92,
    0x9d,
    0x38,
    0xf5,
    0xbc,
    0xb6,
    0xda,
    0x21,
    0x10,
    0xff,
    0xf3,
    0xd2,
    0xcd,
    0x0c,
    0x13,
    0xec,
    0x5f,
    0x97,
    0x44,
    0x17,
    0xc4,
    0xa7,
    0x7e,
    0x3d,
    0x64,
    0x5d,
    0x19,
    0x73,
    0x60,
    0x81,
    0x4f,
    0xdc,
    0x22,
    0x2a,
    0x90,
    0x88,
    0x46,
    0xee,
    0xb8,
    0x14,
    0xde,
    0x5e,
    0x0b,
    0xdb,
    0xe0,
    0x32,
    0x3a,
    0x0a,
    0x49,
    0x06,
    0x24,
    0x5c,
    0xc2,
    0xd3,
    0xac,
    0x62,
    0x91,
    0x95,
    0xe4,
    0x79,
    0xe7,
    0xc8,
    0x37,
    0x6d,
    0x8d,
    0xd5,
    0x4e,
    0xa9,
    0x6c,
    0x56,
    0xf4,
    0xea,
    0x65,
    0x7a,
    0xae,
    0x08,
    0xba,
    0x78,
    0x25,
    0x2e,
    0x1c,
    0xa6,
    0xb4,
    0xc6,
    0xe8,
    0xdd,
    0x74,
    0x1f,
    0x4b,
    0xbd,
    0x8b,
    0x8a,
    0x70,
    0x3e,
    0xb5,
    0x66,
    0x48,
    0x03,
    0xf6,
    0x0e,
    0x61,
    0x35,
    0x57,
    0xb9,
    0x86,
    0xc1,
    0x1d,
    0x9e,
    0xe1,
    0xf8,
    0x98,
    0x11,
    0x69,
    0xd9,
    0x8e,
    0x94,
    0x9b,
    0x1e,
    0x87,
    0xe9,
    0xce,
    0x55,
    0x28,
    0xdf,
    0x8c,
    0xa1,
    0x89,
    0x0d,
    0xbf,
    0xe6,
    0x42,
    0x68,
    0x41,
    0x99,
    0x2d,
    0x0f,
    0xb0,
    0x54,
    0xbb,
    0x16,
  ];
}
