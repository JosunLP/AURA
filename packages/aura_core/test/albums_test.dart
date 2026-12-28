import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

/// A song given by its path; ids count up from 0.
typedef Song = ({
  String path,
  String? album,
  String? artist,
  String? albumArtist,
  int? track,
  int? disc,
  String? title,
});

Song song(String path, {String? album, String? artist, String? albumArtist, int? track, int? disc, String? title}) =>
    (path: path, album: album, artist: artist, albumArtist: albumArtist, track: track, disc: disc, title: title);

List<MediaItem> items(List<Song> songs) => [
  for (final (id, song) in songs.indexed)
    MediaItem(
      id: id,
      file: ScannedFile(
        path: song.path,
        uri: song.path,
        title: song.title ?? song.path.split('/').last,
        artist: song.artist,
        album: song.album,
        albumArtist: song.albumArtist,
        trackNumber: song.track,
        discNumber: song.disc,
      ),
    ),
];

/// Name, artist and ids of every album.
List<(String?, String?, String)> albums(List<Song> songs) => [
  for (final group in groupItems(items(songs), GroupKind.album))
    (group.name, group.subtitle, group.items.map((item) => item.id).join(' ')),
];

void main() {
  group('several discs are one album', () {
    test('with folders of their own', () {
      expect(
        albums([
          song('M/Wall/CD2/01.mp3', album: 'The Wall', artist: 'PF', track: 1),
          song('M/Wall/CD1/01.mp3', album: 'The Wall', artist: 'PF', track: 1),
          song('M/Wall/Disc 1 - Live/02.mp3', album: 'The Wall', artist: 'PF', track: 2),
        ]),
        [('The Wall', 'PF', '1 2 0')],
      );
    });

    test('with titles of their own, in all their spellings', () {
      for (final (one, two) in [
        ('Best (Disc 1)', 'Best (Disc 2)'),
        ('Best [CD 1]', 'Best [CD2]'),
        ('Best CD1', 'Best, CD 2'),
        ('Best - Disc 1', 'Best - disc 2'),
        ('Best (Disc 1: Studio)', 'Best (Disc 2: Live)'),
        ('Best (CD 1 of 2)', 'Best (CD 2 of 2)'),
        ('Best (Disc One)', 'Best (Disc Two)'),
      ]) {
        expect(
          albums([
            song('a/x.mp3', album: two, artist: 'A', track: 1),
            song('a/y.mp3', album: one, artist: 'A', track: 1),
          ]),
          [('Best', 'A', '1 0')],
          reason: one,
        );
      }
    });

    test('a sampler in folders next to each other', () {
      expect(
        albums([
          song('M/Hits CD1/1.mp3', album: 'Hits', artist: 'A', track: 1),
          song('M/Hits CD1/2.mp3', album: 'Hits', artist: 'B', track: 2),
          song('M/Hits CD2/1.mp3', album: 'Hits', artist: 'C', track: 1),
          song('M/Hits CD2/2.mp3', album: 'Hits', artist: 'D', track: 2),
        ]),
        [('Hits', 'A, B, C …', '0 1 2 3')],
      );
    });

    test('titles that only look like it are left alone', () {
      const titles = ['Disco 3', 'Hits Vol. 1', 'Hits Vol. 2', 'Best of CD 2000', 'ABCD 1', 'Part 2'];
      final found = albums([for (final title in titles) song('$title/1.mp3', album: title, artist: 'A', track: 1)]);
      expect(found.map((album) => album.$1), unorderedEquals(titles));
    });
  });

  group('tags that do not quite agree', () {
    test('spelling, guests and missing album artists do not split an album', () {
      expect(
        albums([
          song('M/x/1.mp3', album: "Don't Stop", artist: 'The Band', albumArtist: 'The Band', track: 1),
          song('M/x/2.mp3', album: 'Don’t stop', artist: 'Band feat. Guest', track: 2),
          song('M/x/3.mp3', album: "Don't Stop", artist: 'Somebody', track: 3),
        ]),
        [("Don't Stop", 'The Band', '0 1 2')],
      );
      expect(
        albums([
          song('M/x/1.mp3', album: 'Solo', artist: 'Ä', track: 1),
          song('M/x/2.mp3', album: 'Solo', artist: 'Ä ft. B', track: 2),
        ]),
        [('Solo', 'Ä', '0 1')],
      );
    });

    test('a sampler whose songs all claim to be from an album by their artist', () {
      expect(
        albums([
          for (final (i, artist) in ['A', 'B', 'C'].indexed)
            song('M/Hits/$i.mp3', album: 'Hits', artist: artist, albumArtist: artist, track: i + 1),
        ]),
        [('Hits', 'A, B, C', '0 1 2')],
      );
    });

    test('the many names of various artists', () {
      expect(
        albums([
          song('a/1.mp3', album: 'Hits', artist: 'A', albumArtist: 'Various Artists', track: 1),
          song('b/2.mp3', album: 'Hits', artist: 'B', albumArtist: 'VA', track: 2),
          song('c/3.mp3', album: 'Hits', artist: 'C', albumArtist: 'Verschiedene Interpreten', track: 3),
        ]),
        [('Hits', 'Various Artists', '0 1 2')],
      );
    });

    test('an album of one artist spread over folders', () {
      expect(
        albums([
          song('a/1.mp3', album: 'X', artist: 'A', track: 1, title: 'Eins'),
          song('b/2.mp3', album: 'X', artist: 'A', track: 2, title: 'Zwei'),
          song('c/1.flac', album: 'X', artist: 'A', track: 1, title: 'Eins'),
        ]),
        [('X', 'A', '0 2 1')],
      );
    });
  });

  group('equal titles stay apart', () {
    test('of different artists, also in one folder', () {
      expect(
        albums([
          song('M/1.mp3', album: 'Greatest Hits', artist: 'A', track: 1),
          song('M/2.mp3', album: 'Greatest Hits', artist: 'B', track: 1),
          song('M/3.mp3', album: 'Other', artist: 'B', track: 1),
          song('N/4.mp3', album: 'Greatest Hits', artist: 'C', track: 1),
        ]),
        unorderedEquals([
          ('Greatest Hits', 'A', '0'),
          ('Greatest Hits', 'B', '1'),
          ('Greatest Hits', 'C', '3'),
          ('Other', 'B', '2'),
        ]),
      );
    });

    test('of one artist, if they hold different songs', () {
      expect(
        albums([
          for (final year in [1977, 1978])
            for (var i = 1; i <= 2; i++)
              song('PG/$year/$i.mp3', album: 'PG', artist: 'PG', track: i, title: '$year $i'),
        ]),
        [('PG', 'PG', '0 1'), ('PG', 'PG', '2 3')],
      );
    });
  });

  group('without tags', () {
    test('a numbered folder is an album, with the discs in it', () {
      expect(
        albums([
          for (final name in ['CD1/02 B', 'CD1/01 A', 'CD2/01 C'])
            song('M/Band - 1999 - Album (1999) [FLAC]/$name.mp3'),
        ]),
        [('Album', 'Band', '1 0 2')],
      );
      expect(albums([for (var i = 1; i <= 3; i++) song('M/1984/2-0$i - x.mp3')]).single, ('1984', null, '0 1 2'));
    });

    test('other folders are none', () {
      for (final names in [
        ['Download/01 a', 'Download/02 b', 'Download/03 c'],
        ['Mix/a', 'Mix/b', 'Mix/c'],
        ['Mix/01 a', 'Mix/02 b'],
        ['Mix/01 a', 'Mix/01 b', 'Mix/02 c'],
        ['Mix/7 Years', 'Mix/99 Luftballons', 'Mix/20 Jahre'],
      ]) {
        expect(albums([for (final name in names) song('$name.mp3')]).single.$1, isNull, reason: '$names');
      }
    });

    test('a file among tagged ones belongs to them', () {
      Song tagged(int i) => song('M/X/$i.mp3', album: 'Real', artist: 'A', track: i);
      expect(albums([tagged(1), tagged(2), tagged(4), song('M/X/03 Lost.mp3')]), [('Real', 'A', '0 1 3 2')]);
      expect(albums([tagged(1), tagged(2), tagged(4), song('M/X/02 Lost.mp3')]).last, (null, null, '3'));
    });

    test('Android puts the name of the folder in place of the album', () {
      expect(
        albums([
          song('Music/Band - Album/CD1/x.mp3', album: 'CD1'),
          song('Music/Band - Album/CD2/x.mp3', album: 'CD2'),
          song('Download/x.mp3', album: 'Download'),
          song('Music/Music/1.mp3', album: 'Music', artist: 'Madonna', albumArtist: 'Madonna', track: 1),
        ]),
        [('Album', 'Band', '0 1'), ('Music', 'Madonna', '3'), (null, null, '2')],
      );
    });
  });

  test('order follows numbers in names, also beyond nine', () {
    expect(
      albums([
        for (final i in [10, 2, 1]) song('X/Song $i.mp3', album: 'X'),
      ]).single.$3,
      '2 1 0',
    );
  });

  test('albums of one artist that share a title stay apart for playback, and keep their keys', () {
    final all = items([
      for (final year in [1977, 1978])
        for (var i = 1; i <= 2; i++) song('PG/$year/$i.mp3', album: 'PG', artist: 'PG', track: i, title: '$year $i'),
    ]);
    expect(followsOnAlbum(all[0], all[1], library: all), isTrue);
    expect(followsOnAlbum(all[0], all[3], library: all), isFalse);
    expect(groupItems(all.skip(2), GroupKind.album).single.key, groupItems(all, GroupKind.album).last.key);
  });

  test('a song that claims a taken place is not drawn into the album of its folder', () {
    expect(
      albums([
        song('X/a.mp3', album: 'Hits', artist: 'A', albumArtist: 'A', track: 1),
        song('X/b.mp3', album: 'Hits', artist: 'B', track: 1),
      ]),
      unorderedEquals([('Hits', 'A', '0'), ('Hits', 'B', '1')]),
    );
  });

  test('songs that follow each other are recognised across titles of discs', () {
    final [a, b, c] = items([
      song('X/CD1/1.mp3', album: 'X', artist: 'A', track: 1),
      song('X/CD1/2.mp3', album: 'X', artist: 'B', track: 2),
      song('X/CD2/2.mp3', album: 'X', artist: 'B', track: 2),
    ]);
    expect((followsOnAlbum(a, b), followsOnAlbum(a, c), discOf(c)), (true, false, 2));
  });
}
