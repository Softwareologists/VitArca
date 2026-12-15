import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Uint8List pbkdf2HmacSha256({
  required List<int> password,
  required Uint8List salt,
  required int iterations,
  required int derivedKeyLength,
}) {
  assert(iterations > 0, 'PBKDF2 iterations must be positive.');
  assert(derivedKeyLength >= 0, 'Derived key length must be non-negative.');
  if (derivedKeyLength == 0) {
    return Uint8List(0);
  }

  const hashLen = 32;
  final blockCount = (derivedKeyLength + hashLen - 1) ~/ hashLen;
  final output = Uint8List(blockCount * hashLen);
  final hmac = Hmac(sha256, password);

  for (var blockIndex = 1; blockIndex <= blockCount; blockIndex++) {
    final blockInput = Uint8List(salt.length + 4)
      ..setRange(0, salt.length, salt)
      ..[salt.length] = (blockIndex >> 24) & 0xff
      ..[salt.length + 1] = (blockIndex >> 16) & 0xff
      ..[salt.length + 2] = (blockIndex >> 8) & 0xff
      ..[salt.length + 3] = blockIndex & 0xff;

    var u = Uint8List.fromList(hmac.convert(blockInput).bytes);
    final t = Uint8List.fromList(u);

    for (var iter = 1; iter < iterations; iter++) {
      u = Uint8List.fromList(hmac.convert(u).bytes);
      for (var i = 0; i < hashLen; i++) {
        t[i] ^= u[i];
      }
    }

    output.setRange((blockIndex - 1) * hashLen, blockIndex * hashLen, t);
  }

  return Uint8List.sublistView(output, 0, derivedKeyLength);
}

bool constantTimeBytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
