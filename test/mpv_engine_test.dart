@Tags(['native'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:aura/library/cue_tracks.dart';
import 'package:aura/library/local_streams.dart';
import 'package:aura/playback/crossfade_engine.dart';
import 'package:aura/playback/mpv_engine.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'sound_checks.dart';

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

  test('passages of one file play like files of their own, without a gap', () async {
    for (final extension in ['flac', 'mp3', 'm4a']) {
      final path = '${dir.path}/ä,b;%.$extension';
      // The rising tone tells every position apart.
      final made = Process.runSync('ffmpeg', [
        '-v', 'error', '-y', '-f', 'lavfi', '-i', 'aevalsrc=0.5*sin(2*PI*(200*t+150*t*t)):s=44100:d=5', path, //
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      String passage(int start, int length) =>
          passageUri(path, ScannedFile(path: '$path#01', uri: path, title: '', startMs: start, durationMs: length));

      Future<(Int16List, List<Duration>)> record(String uri, [String? next]) async {
        final output = File('${dir.path}/recorded');
        final recorder = MpvEngine(
          options: {'ao': 'pcm', 'ao-pcm-file': output.path, 'ao-pcm-waveheader': 'no', 'audio-format': 's16'},
        );
        final durations = <Duration>[];
        recorder.duration.listen(durations.add);
        await recorder.load(uri, next: next);
        await recorder.completed.first.timeout(const Duration(seconds: 10));
        await recorder.dispose();
        await waitForSize(output, (2750 * 44.1 - 4).floor() * 2);
        return (Int16List.sublistView(output.readAsBytesSync()), durations.where((d) => d > Duration.zero).toList());
      }

      final (whole, _) = await record(passage(1000, 2750));
      final (parts, durations) = await record(passage(1000, 1500), passage(2500, 1250));
      expect(durations, const [Duration(milliseconds: 1500), Duration(milliseconds: 1250)]);
      expect(parts.length, closeTo(whole.length, 4), reason: extension);
      // Behind the seam as well, the sound is where it would be without one, give or take a sample.
      final (first, last) = (44100, parts.length - 5000);
      for (final at in [first, last]) {
        final shifts = [
          for (var shift = -3; shift <= 3; shift++)
            Iterable<int>.generate(1000).every((i) => (parts[at + i] - whole[at + i + shift]).abs() < 200),
        ];
        expect(shifts, contains(true), reason: '$extension at $at');
      }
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

  test('no file can make the player go online', () async {
    final asked = <String>[];
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      asked.add(request.uri.path);
      request.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}';
    final traps = {
      'list.mp3': '#EXTM3U\n#EXTINF:1,x\n$url/m3u\n',
      'list.m3u': '$url/plain\n',
      'live.mp3':
          '#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXT-X-MEDIA-SEQUENCE:0\n#EXTINF:1,\n$url/hls.ts\n#EXT-X-ENDLIST\n',
      'list.pls': '[playlist]\nFile1=$url/pls\nNumberOfEntries=1\n',
      'parts.mp3': '# mpv EDL v0\n$url/edl\n',
      'parts.flac': 'ffconcat version 1.0\nfile $url/concat\n',
      'film.sdp': 'v=0\no=- 0 0 IN IP4 127.0.0.1\nc=IN IP4 127.0.0.1\nm=audio ${server.port} RTP/AVP 0\n',
    };
    for (final (name, isPassage) in [
      for (final name in traps.keys) ...[(name, false), (name, true)],
    ]) {
      final trap = File('${dir.path}/$name')..writeAsStringSync(traps[name]!);
      final passage = ScannedFile(path: '', uri: '', title: '', durationMs: 500, sizeBytes: 0, startMs: 100);
      await engine.load(isPassage ? passageUri(trap.path, passage) : trap.path);
      await engine.completed.first.timeout(const Duration(seconds: 1), onTimeout: () {});
    }
    expect(asked, isEmpty);
  });

  test('plays what the app itself hands over', () async {
    final streams = LocalStreams();
    addTearDown(streams.close);
    final content = File(generate('stream.flac', 1)).readAsBytesSync();
    final url = await streams.publish((
      size: content.length,
      mimeType: 'audio/flac',
      read: (start, end) => Stream.value(content.sublist(start, end)),
    ), name: 'stream.flac');
    await engine.load(url);
    await engine.completed.first.timeout(const Duration(seconds: 5));
    expect(events, isNot(contains('failed')));
    expect(events, contains('playing'));
  });
}
