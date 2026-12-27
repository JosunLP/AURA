import 'package:aura/playback/crossfade_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  const s = Duration(seconds: 1);
  const minute = Duration(minutes: 1);
  late List<FakeEngine> engines;
  late CrossfadeEngine engine;
  late List<String> events;

  /// Called by each test itself, because only there timers follow the simulated time.
  void create() {
    engines = [];
    engine = CrossfadeEngine(() {
      engines.add(FakeEngine());
      return engines.last;
    });
    events = [];
    engine.advanced.listen((_) => events.add('advanced'));
    engine.completed.listen((_) => events.add('completed'));
  }

  /// Plays a file of one minute up to [position].
  Future<void> playTo(Duration position, {Duration fade = const Duration(seconds: 4)}) async {
    await engine.load('a', next: 'b', fade: fade);
    engines[0].measured.add(minute);
    engines[0].listen(Duration.zero, position);
  }

  testWidgets('without a fade there is one engine, which knows the successor', (tester) async {
    create();
    await playTo(minute, fade: Duration.zero);
    expect(engines.single.next, 'b');
    engines.single.finish();
    expect(events, ['advanced']);
  });

  testWidgets('fades with constant power and then stops the old file', (tester) async {
    create();
    final positions = <Duration>[];
    engine.position.listen(positions.add);
    await playTo(s * 55);
    expect(events, isEmpty);
    engines[0].listen(s * 56, s * 56);
    expect(events, ['advanced']);
    expect(engines[1].log.last, 'load b@0');
    expect(positions.last, s * 55, reason: 'the old position must not appear under the new title');
    await tester.pump(s * 2);
    expect(engines[0].volume, closeTo(0.707, 0.02));
    expect(engines[1].volume, closeTo(0.707, 0.02));
    await engine.setVolume(0.5);
    expect(engines[1].volume, closeTo(0.354, 0.02));
    engines[0].finish();
    expect(events, ['advanced'], reason: 'the end of the old file no longer matters');
    await tester.pump(s * 2);
    expect((engines[0].volume, engines[1].volume, engines[0].log.last), (0, 0.5, 'stop'));

    // And back again on the first engine.
    await engine.setNext('c', fade: s * 4);
    engines[1].measured.add(minute);
    engines[1].listen(s * 57, s * 57);
    expect(engines[0].log.last, 'load c@0');
    await tester.pump(s * 3);
    expect((engines[0].volume, engines[1].volume, engines.length), (0.5, 0, 2));
  });

  testWidgets('a pause holds the fade, and a jump ends it', (tester) async {
    create();
    await playTo(s * 56);
    await tester.pump(s);
    await engine.pause();
    final volume = engines[0].volume;
    await tester.pump(minute);
    expect(engines[0].volume, volume);
    await engine.play();
    await tester.pump(s);
    expect(engines[0].volume, closeTo(0.707, 0.02));
    await engine.seek(s * 10);
    expect((engines[0].log.last, engines[1].log.last), ('stop', 'seek 10'));
    expect((engines[0].volume, engines[1].volume), (0, 1));
  });

  testWidgets('choosing another file during a fade silences the old one', (tester) async {
    create();
    await playTo(s * 56);
    await engine.load('x');
    expect((engines[0].log.last, engines[1].log.last), ('stop', 'load x@0'));
    expect(engines[1].volume, 1);
    await tester.pump(s * 5);
    expect(events, ['advanced']);
  });

  testWidgets('moves on without a fade where there was no chance for one', (tester) async {
    create();
    await engine.load('a', next: 'b', fade: s * 4);
    engines[0].finish(); // unplayable, so its length never became known
    expect(events, ['advanced']);
    expect(engines[0].log.last, 'load b@0');
    engines[0].finish();
    expect(events, ['advanced', 'completed']);
  });

  testWidgets('short files, a repeated passage and speed are taken into account', (tester) async {
    create();
    await engine.load('a', next: 'b', fade: s * 12);
    engines[0].measured.add(s * 10);
    engines[0].listen(Duration.zero, s * 4);
    expect(events, isEmpty);
    await engine.setLoop((start: s * 2, end: s * 8));
    engines[0].listen(s * 5, s * 8);
    expect(events, isEmpty);
    await engine.setLoop(null);

    await engine.load('a', next: 'b', fade: s * 4);
    await engine.setSpeed(2);
    engines[0].measured.add(minute);
    engines[0].listen(s * 50, s * 51);
    expect(events, isEmpty);
    engines[0].listen(s * 52, s * 52);
    expect(events, ['advanced']);
    await tester.pump(s * 4);
  });
}
