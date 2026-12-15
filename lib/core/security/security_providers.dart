import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_health/core/security/biometric_auth_client.dart';
import 'package:open_health/core/security/method_channel_biometric_auth_client.dart';
import 'package:open_health/core/security/method_channel_secure_key_store.dart';
import 'package:open_health/core/security/secure_key_store.dart';
import 'package:open_health/core/security/vault_key_manager.dart';

final secureKeyStoreProvider = Provider<SecureKeyStore>(
  (ref) => MethodChannelSecureKeyStore(),
);

final biometricAuthClientProvider = Provider<BiometricAuthClient>(
  (ref) => MethodChannelBiometricAuthClient(),
);

final vaultKeyManagerProvider = Provider<VaultKeyManager>(
  (ref) => VaultKeyManager(keyStore: ref.watch(secureKeyStoreProvider)),
);
