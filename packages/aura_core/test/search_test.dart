import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  final index = SearchIndex([
    item(1, 'Straße nach Süden', artist: 'Müller', album: 'Unterwegs'),
    item(2, "Mueller's Theme", artist: 'Orchester'),
    item(3, 'Thunderstruck', artist: 'AC/DC', album: 'The Razors Edge'),
    item(4, 'Edge of Glory', artist: 'Lady Example'),
    item(5, "Don't Stop Me", artist: 'Someone'),
    item(6, 'Кино', artist: 'Группа'),
    item(7, 'Edge', artist: 'Someone Else'),
  ]);

  test('umlauts are found in every spelling', () {
    expect(index.search('muller'), [1]);
    expect(index.search('mueller'), unorderedEquals([1, 2]));
    expect(index.search('Müller'), unorderedEquals([1, 2]));
    expect(index.search('Mu\u0308ller'), unorderedEquals([1, 2]), reason: 'decomposed, as macOS writes file names');
    expect(index.search('STRASSE'), [1]);
  });

  test('all words must match, across fields', () {
    expect(index.search('thunder razors'), [3]);
    expect(index.search('thunder glory'), isEmpty);
  });

  test('punctuation does not get in the way', () {
    expect(index.search('acdc'), [3]);
    expect(index.search('ac/dc'), [3]);
    expect(index.search('dont stop'), [5]);
    expect(index.search('don’t-stop me'), [5]);
  });

  test('tolerates typos', () {
    expect(index.search('thunderstrukc'), [3]);
    expect(index.search('thundrstruck'), [3]);
    expect(isSimilar('abcd', 'abdc', 1), isTrue);
    expect(isSimilar('abcd', 'badc', 1), isFalse);
  });

  test('ranks exact title, then prefix, then album', () => expect(index.search('edge'), [7, 4, 3]));

  test('other scripts and empty queries', () {
    expect(index.search('кино'), [6]);
    expect(index.search('  '), isEmpty);
    expect(index.search('!?'), isEmpty);
    expect(fold('Café Straße Æther'), 'cafe strasse aether');
  });
}
