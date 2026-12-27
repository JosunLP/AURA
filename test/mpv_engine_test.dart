@Tags(['native'])
library;

import 'dart:io';

import 'package:aura/playback/crossfade_engine.dart';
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

  String generate(String name, double seconds, {int rate = 44100, int channels = 2}) {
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
      '$channels',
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
      // The reason comes through mpv's log and may arrive a little after the end.
      for (var i = 0; i < 100 && !events.contains('failed'); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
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

  test('reports chapters and repeats a passage', () async {
    final meta = File('${dir.path}/chapters.txt')
      ..writeAsStringSync(
        ';FFMETADATA1\n'
        '[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=2000\ntitle=One "1"\n'
        '[CHAPTER]\nTIMEBASE=1/1000\nSTART=2000\nEND=4000\ntitle=Zwölf\n',
      );
    final book = '${dir.path}/book.m4a';
    final result = Process.runSync('ffmpeg', [
      '-v', 'error', '-y', '-i', generate('plain.m4a', 4), '-i', meta.path, '-map_metadata', '1', '-c', 'copy', book, //
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    await engine.load(book, start: const Duration(seconds: 1));
    Future<List<(String, int)>> chapters() async => [
      for (final chapter in await engine.chapters()) (chapter.title, chapter.start.inSeconds),
    ];
    const expected = [('One "1"', 0), ('Zwölf', 2)];
    expect(await chapters(), expected, reason: 'asked before mpv has opened the file');
    final plain = generate('plain.mp3', 1);
    await engine.load(plain, next: book);
    expect(await chapters(), isEmpty, reason: 'not those of the previous file');
    await engine.advanced.first;
    expect(await chapters(), expected, reason: 'after a gapless transition');

    await engine.setLoop((start: const Duration(seconds: 2), end: const Duration(seconds: 3)));
    await engine.seek(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final positions = <int>[];
    final subscription = engine.position.listen((p) => positions.add(p.inMilliseconds));
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    await subscription.cancel();
    expect(positions, everyElement(inInclusiveRange(1950, 3050)));
    var returns = 0;
    for (var i = 1; i < positions.length; i++) {
      if (positions[i] < positions[i - 1]) returns++;
    }
    expect(returns, inInclusiveRange(2, 3), reason: '$positions');

    await engine.setLoop(null);
    await engine.completed.first.timeout(const Duration(seconds: 4));
  });

  test('sound settings also work for mono recordings with a low sample rate', () async {
    final source = generate('speech.wav', 0.6, rate: 22050, channels: 1);
    Future<List<double>> levels(String name, AppSettings settings) async {
      final output = '${dir.path}/low_$name.wav';
      final recorder = MpvEngine(options: {'ao': 'pcm', 'ao-pcm-file': output, 'audio-format': 'float'});
      await recorder.setFilterGraph(settings.filterGraph);
      final completed = recorder.completed.first;
      await recorder.load(source);
      await completed.timeout(const Duration(seconds: 5));
      await recorder.dispose();
      return [
        for (final channel in [0, 1])
          () {
            final result = Process.runSync('ffmpeg', [
              '-hide_banner', '-ss', '0.2', '-t', '0.2', '-i', output, //
              '-af', 'aformat=channel_layouts=stereo,pan=mono|c0=c$channel,volumedetect', '-f', 'null', '-',
            ]);
            return double.parse(RegExp(r'mean_volume: (\S+) dB').firstMatch('${result.stderr}')!.group(1)!);
          }(),
      ];
    }

    // Boosting only the 16 kHz band lowers everything else by the headroom, so a refused band would show.
    final treble = EqSettings(enabled: true, bands: [const EqBand(440, gainDb: 6), const EqBand(16000, gainDb: 12)]);
    final [flat, _] = await levels('flat', const AppSettings());
    final [boosted, _] = await levels('treble', AppSettings(equalizer: treble));
    expect(boosted - flat, closeTo(treble.responseDb(440) + treble.headroomDb, 0.3));
    final [left, right] = await levels('balance', const AppSettings(balance: -0.5));
    expect(left - right, closeTo(6, 0.2));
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

  test('crossfade: the successor starts early and everything ends at the right time', () async {
    final fading = CrossfadeEngine(() => MpvEngine(options: {'ao': 'null'}));
    addTearDown(fading.dispose);
    var advances = 0;
    fading.advanced.listen((_) => advances++);
    final a = generate('fade_a.flac', 3);
    final b = generate('fade_b.mp3', 3);
    final start = clock.elapsedMilliseconds;
    await fading.load(a, next: b, fade: const Duration(seconds: 1));
    await fading.advanced.first;
    expect(clock.elapsedMilliseconds - start, inInclusiveRange(1500, 2700));
    await fading.position.firstWhere((position) => position > const Duration(milliseconds: 1500));
    expect((await fading.describe()).codec, contains('mp3'));
    await fading.completed.first;
    expect(clock.elapsedMilliseconds - start, inInclusiveRange(4500, 6300));
    expect(advances, 1);
  });
}
