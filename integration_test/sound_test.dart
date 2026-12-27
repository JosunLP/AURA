import 'dart:io';

import 'package:aura/library/opened_files.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import '../test/sound_checks.dart';

/// Runs on a device, with the libraries the app really comes with: `flutter test integration_test`
///
/// Flutter cannot connect to apps in some iOS simulators. As an app of its own this works as well, with the result in
/// a file.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // The system may ask for semantics while the test runs, which would then be taken for something left behind.
  binding.platformDispatcher.semanticsEnabledTestValue = false;
  setUpAll(MediaKit.ensureInitialized);
  tearDownAll(() => File('${Directory.systemTemp.path}/sound_result.txt').writeAsStringSync('${binding.results}'));
  testWidgets(
    'sound settings',
    (_) async {
      await checkSoundSettings();
      await checkPassages();
      await checkAnalysis();
    },
    timeout: const Timeout(Duration(minutes: 5)), // there is none by default
  );
  testWidgets(
    'opened file',
    (tester) => tester.runAsync(() async {
      final library = await getApplicationDocumentsDirectory();
      final files = iosOpenedFiles(library);
      // CI opens the file as soon as it exists.
      final file = File('${library.path}/Geöffnet.wav')..writeAsStringSync('broken');
      final opened = await files.first;
      expect(file.existsSync(), isTrue, reason: 'music stays where it is');
      expect(opened.libraryPath, 'Geöffnet.wav', reason: opened.file.path);
    }),
    skip: !const bool.fromEnvironment('OPENED_FILE'), // needs someone to open it
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
