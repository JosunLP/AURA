@Tags(['native'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'sound_checks.dart';

void main() {
  setUpAll(MediaKit.ensureInitialized);
  test('sound settings change the sound exactly as shown', checkSoundSettings);
  test('a file can be listened to without a sound', checkAnalysis);
  test('tracks of a cue sheet join without a gap', checkPassages);
}
