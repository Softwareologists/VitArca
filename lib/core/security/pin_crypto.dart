import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';

class PinEnvelope extends Equatable {
  const PinEnvelope({
    required this.saltBase64,
    required this.wrappedDekBase64,
    required this.macBase64,
    required this.iterations,
  });

  factory PinEnvelope.fromJson(Map<String, Object?> json) {
    final salt = json['salt'];
    final wrappedDek = json['wrappedDek'];
    final mac = json['mac'];
    final iterations = json['iterations'];
    if (salt is! String ||
        wrappedDek is! String ||
        mac is! String ||
        iterations is! int) {
      throw const FormatException('Invalid PIN envelope payload.');
    }
    return PinEnvelope(
      saltBase64: salt,
      wrappedDekBase64: wrappedDek,
      macBase64: mac,
      iterations: iterations,
    );
  }

  final String saltBase64;
  final String wrappedDekBase64;
  final String macBase64;
  final int iterations;

  Map<String, Object?> toJson() => {
    'salt': saltBase64,
    'wrappedDek': wrappedDekBase64,
    'mac': macBase64,
    'iterations': iterations,
  };

  @override
  List<Object?> get props => [
    saltBase64,
    wrappedDekBase64,
    macBase64,
    iterations,
  ];
}

class PinCrypto {
  PinCrypto({this.iterations = defaultIterations, Random? random})
    : assert(iterations > 0, 'PBKDF2 iterations must be positive.'),
      _random = random ?? Random.secure();

  static const int defaultIterations = 60000;
  static const int _saltLengthBytes = 16;
  static const int _macLengthBytes = 32;

  final int iterations;
  final Random _random;

  PinEnvelope wrapDatabaseKey({
    required String pin,
    required String databaseKey,
  }) {
    final dekBytes = Uint8List.fromList(utf8.encode(databaseKey));
    final salt = Uint8List.fromList(
      List<int>.generate(_saltLengthBytes, (_) => _random.nextInt(256)),
    );
    final dk = _pbkdf2HmacSha256(
      password: utf8.encode(pin),
      salt: salt,
      iterations: iterations,
      derivedKeyLength: dekBytes.length + _macLengthBytes,
    );

    final encKey = dk.sublist(0, dekBytes.length);
    final macKey = dk.sublist(dekBytes.length);

    final wrapped = Uint8List(dekBytes.length);
    for (var i = 0; i < dekBytes.length; i++) {
      wrapped[i] = dekBytes[i] ^ encKey[i];
    }

    final mac = Hmac(sha256, macKey).convert([...salt, ...wrapped]).bytes;
    return PinEnvelope(
      saltBase64: base64Encode(salt),
      wrappedDekBase64: base64Encode(wrapped),
      macBase64: base64Encode(mac),
      iterations: iterations,
    );
  }

  String? unwrapDatabaseKey({
    required String pin,
    required PinEnvelope envelope,
  }) {
    if (envelope.iterations <= 0) {
      return null;
    }
    final Uint8List salt;
    final Uint8List wrapped;
    final Uint8List mac;
    try {
      salt = base64Decode(envelope.saltBase64);
      wrapped = base64Decode(envelope.wrappedDekBase64);
      mac = base64Decode(envelope.macBase64);
    } on FormatException {
      return null;
    }

    if (salt.isEmpty || wrapped.isEmpty || mac.length != _macLengthBytes) {
      return null;
    }

    final dk = _pbkdf2HmacSha256(
      password: utf8.encode(pin),
      salt: salt,
      iterations: envelope.iterations,
      derivedKeyLength: wrapped.length + _macLengthBytes,
    );
    final encKey = dk.sublist(0, wrapped.length);
    final macKey = dk.sublist(wrapped.length);

    final expectedMac = Hmac(
      sha256,
      macKey,
    ).convert([...salt, ...wrapped]).bytes;
    if (!_constantTimeEquals(mac, expectedMac)) {
      return null;
    }

    final dekBytes = Uint8List(wrapped.length);
    for (var i = 0; i < wrapped.length; i++) {
      dekBytes[i] = wrapped[i] ^ encKey[i];
    }

    try {
      return utf8.decode(dekBytes);
    } on FormatException {
      return null;
    }
  }

  static Uint8List _pbkdf2HmacSha256({
    required List<int> password,
    required Uint8List salt,
    required int iterations,
    required int derivedKeyLength,
  }) {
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

    return output.sublist(0, derivedKeyLength);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
