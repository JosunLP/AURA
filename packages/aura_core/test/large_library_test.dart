import 'dart:math';

import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

/// Guards against accidental quadratic behaviour. The product targets have to be measured on real devices.
void main() {
  test('100,000 tracks', () {
    final random = Random(7);
    String word() => String.fromCharCodes([for (var i = 3 + random.nextInt(8); i > 0; i--) 97 + random.nextInt(26)]);
    final words = [for (var i = 0; i < 20000; i++) word()];
    String phrase(int n) => [for (var i = 0; i < n; i++) words[random.nextInt(words.length)]].join(' ');
    final artists = [for (var i = 0; i < 4000; i++) phrase(2)];
    final items = [
      for (var i = 0; i < 100000; i++)
        item(i, phrase(3), artist: artists[random.nextInt(artists.length)], album: phrase(2)),
    ];
    T timed<T>(String label, T Function() action) {
      final watch = Stopwatch()..start();
      final result = action();
      printOnFailure('$label: ${watch.elapsedMilliseconds} ms');
      // ignore: avoid_print
      print('$label: ${watch.elapsedMilliseconds} ms');
      return result;
    }

    final index = timed('build index', () => SearchIndex(items));
    timed('group albums', () => groupItems(items, GroupKind.album));
    timed('smart shuffle', () => smartShuffle(items, LibrarySnapshot(items), nowMs: 0));
    final queries = [
      for (var i = 0; i < 200; i++)
        switch (items[random.nextInt(items.length)]) {
          final it when i % 4 == 0 => it.title,
          final it when i % 4 == 1 => it.title.substring(0, 2),
          final it when i % 4 == 2 => '${it.artist} ${it.title.substring(0, 3)}',
          final it => '${it.title.split(' ').first}q',
        },
    ];
    queries.forEach(index.search);
    final times = [
      for (final query in queries)
        (Stopwatch()
                  ..start()
                  ..also((_) => index.search(query)))
                .elapsedMicroseconds /
            1000,
    ]..sort();
    // ignore: avoid_print
    print('search: p50 ${times[100]} ms, p95 ${times[190]} ms');
    expect(times[190], lessThan(150));
  });
}

extension<T> on T {
  void also(void Function(T) action) => action(this);
}
