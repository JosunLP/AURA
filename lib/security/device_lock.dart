import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

/// Asks whoever holds the device to prove that it is theirs, in the way they set up for the device itself.
abstract interface class DeviceLock {
  /// Whether the device has such a way.
  Future<bool> isSetUp();

  /// [reason] is shown by the system.
  Future<bool> unlock(String reason);
}

final deviceLockProvider = Provider<DeviceLock>((ref) => const SystemLock());

final class SystemLock implements DeviceLock {
  const SystemLock();

  @override
  Future<bool> isSetUp() async => !Platform.isLinux && await LocalAuthentication().isDeviceSupported();

  @override
  Future<bool> unlock(String reason) async {
    try {
      // Face or fingerprint, or else the code of the device.
      return await LocalAuthentication().authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } on LocalAuthException catch (refusal) {
      // Taking the lock off the device takes its code, too. Nobody should lose their music over that.
      return refusal.code == LocalAuthExceptionCode.noCredentialsSet;
    }
  }
}
