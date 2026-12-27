@Tags(['native'])
library;

import 'dart:io';

import 'package:aura/playback/mpv_engine.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

/// Runs against the real libmpv with generated files. Needs `libmpv` and `ffmpeg` (see README).
void main() {
  late Directory dir;
  late MpvEngine engine;
  late List<String> events;
  final clock = Stopwatch()..start();

  String generate(String name, double seconds, {int rate = 44100}) {
    final path = '${dir.path}/$name';
    final result = Process.runSync('ffmpeg', [
      '-v',
      'error',
      '-y',
      '-f',
      'lavfi',
      '-i',
      'sine=f=440:d=$seconds:r=$rate',
      '-ac',
      '2',
      if (name.contains('alac')) ...['-c:a', 'alac'],
      path, //
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return path;
  }

  setUpAll(() {
    MediaKit.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('aura_engine');
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  setUp(() {
    engine = MpvEngine(options: {'ao': 'null'});
    events = [];
    engine.advanced.listen((_) => events.add('advanced'));
    engine.completed.listen((_) => events.add('completed'));
    engine.failures.listen((_) => events.add('failed'));
    engine.playing.listen((playing) => events.add(playing ? 'playing' : 'paused'));
  });
  tearDown(() => engine.dispose());

  test('moves on to the successor and completes only when everything was heard', () async {
    final start = clock.elapsedMilliseconds;
    await engine.load(generate('a.flac', 1.2), next: generate('b.ogg', 1.2));
    await engine.advanced.first;
    final transition = clock.elapsedMilliseconds - start;
    await engine.setNext(generate('unused.mp3', 1));
    await engine.setNext(generate('c.opus', 1.2));
    await engine.completed.first;
    final total = clock.elapsedMilliseconds - start;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events.skipWhile((event) => event == 'paused'), ['playing', 'advanced', 'advanced', 'paused', 'completed']);
    expect(transition, inInclusiveRange(800, 1800));
    expect(total, inInclusiveRange(3300, 4800), reason: 'three times 1.2 s, without cutting the end off');
  });

  test('every P0 format is decodable', () async {
    for (final name in ['x.mp3', 'x.flac', 'x.wav', 'x.aac', 'x.m4a', 'x.alac.m4a', 'x.ogg', 'x.opus']) {
      await engine.load(generate(name, 0.4));
      await engine.completed.first.timeout(const Duration(seconds: 5));
    }
    expect(events, isNot(contains('failed')));
  });

  test('skips an unplayable file, and stops if it is the last', () async {
    final bad = (File('${dir.path}/bad.mp3')..writeAsStringSync('not audio')).path;
    await engine.load(bad, next: generate('good.flac', 0.5));
    await engine.completed.first.timeout(const Duration(seconds: 5));
    expect(events, containsAllInOrder(['advanced', 'completed']));
    expect(events.where((event) => event == 'failed'), hasLength(1));

    for (final path in [bad, '/does/not/exist.mp3']) {
      events.clear();
      await engine.load(path);
      if (!events.contains('completed')) await engine.completed.first.timeout(const Duration(seconds: 5));
      expect(events.where((event) => event == 'failed'), hasLength(1), reason: path);
    }
  });

  test('pausing, stopping and starting in the middle', () async {
    final file = generate('long.flac', 5, rate: 96000);
    await engine.load(file, start: const Duration(seconds: 3), play: false);
    final position = await engine.position.firstWhere((p) => p > Duration.zero).timeout(const Duration(seconds: 3));
    expect(position.inMilliseconds, closeTo(3000, 60));
    await engine.play();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final path = await engine.describe();
    expect((path.codec, path.sourceRate, path.outputDriver), ('flac', 96000, 'null'));
    await engine.pause();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await engine.stop();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(events, isNot(contains('completed')));
    expect(events.last, 'paused');
  });

  test('the equalizer changes the sound exactly as predicted', () async {
    // mpv writes what it would send to the speaker into a file.
    final settings = {
      for (final preset in EqPreset.values) preset.name: EqSettings(enabled: true, bands: preset.bands),
      for (final type in FilterType.values)
        type.name: EqSettings(enabled: true, bands: [EqBand(440, gainDb: 6, q: 0.7, type: type)]),
    };
    final source = generate('eq.flac', 0.6, rate: 48000);
    Future<double> level(String name, String graph) async {
      final output = '${dir.path}/$name.wav';
      final recorder = MpvEngine(options: {'ao': 'pcm', 'ao-pcm-file': output, 'audio-format': 'float'});
      await recorder.setFilterGraph(graph);
      final completed = recorder.completed.first;
      await recorder.load(source);
      await completed.timeout(const Duration(seconds: 5));
      await recorder.dispose();
      final result = await Process.run('ffmpeg', [
        '-hide_banner', '-ss', '0.2', '-t', '0.2', '-i', output, '-af', 'volumedetect', '-f', 'null', '-', //
      ]);
      return double.parse(RegExp(r'mean_volume: (\S+) dB').firstMatch('${result.stderr}')!.group(1)!);
    }

    final original = await level('original', '');
    for (final MapEntry(key: name, value: eq) in settings.entries) {
      final expected = eq.isActive ? eq.responseDb(440) + eq.headroomDb : 0;
      expect(await level(name, eq.toFilterGraph()) - original, closeTo(expected, 0.25), reason: name);
    }
  });
}
