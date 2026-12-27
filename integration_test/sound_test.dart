import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';

import '../test/sound_checks.dart';

/// Runs on a device, with the libraries the app really comes with: `flutter test integration_test`
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(MediaKit.ensureInitialized);
  testWidgets(
    'sound settings change the sound exactly as shown',
    (_) => checkSoundSettings(),
    timeout: const Timeout(Duration(minutes: 5)), // there is none by default
  );
}
