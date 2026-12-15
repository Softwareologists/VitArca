import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/security/method_channel_secure_key_store.dart';
import 'package:open_health/core/security/secure_key_store.dart';

final secureKeyStoreProvider = Provider<SecureKeyStore>(
  (ref) => MethodChannelSecureKeyStore(),
);
