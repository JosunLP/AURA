import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Passwords and keys, kept where the system protects them.
abstract interface class Secrets {
  Future<String?> read(String name);
  Future<void> write(String name, String value);
  Future<void> delete(String name);
}

final secretsProvider = Provider<Secrets>((ref) => const SystemSecrets());

final class SystemSecrets implements Secrets {
  const SystemSecrets();

  static const _storage = FlutterSecureStorage(
    // The default would delete everything on the first error, and with it the key to the vault.
    aOptions: AndroidOptions(resetOnError: false),
    // Stays out of backups and other devices; readable while music plays and the device is locked.
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read(String name) => _storage.read(key: name);
  @override
  Future<void> write(String name, String value) => _storage.write(key: name, value: value);
  @override
  Future<void> delete(String name) => _storage.delete(key: name);
}
