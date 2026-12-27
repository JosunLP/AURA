import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

var _id = 0;

MediaItem copy(
  String title,
  String path, {
  String? artist = 'Müller',
  int ms = 200000,
  int bytes = 1000,
  String mime = 'audio/mpeg',
  MediaKind kind = MediaKind.music,
}) => MediaItem(
  id: ++_id,
  file: ScannedFile(
    path: path,
    uri: path,
    title: title,
    artist: artist,
    durationMs: ms,
    sizeBytes: bytes,
    mimeType: mime,
    kind: kind,
  ),
);

List<List<String>> paths(List<MediaItem> items) => [
  for (final group in findDuplicates(items)) [for (final item in group) item.file.path],
];

void main() {
  test('finds copies despite spelling and format, best quality first', () {
    expect(
      paths([
        copy('Zebra', 'z1'),
        copy('Zebra', 'z2'),
        copy('Blaue Stunde', 'small.mp3', bytes: 3000),
        copy('blaue stunde', 'large.mp3', artist: 'MÜLLER', ms: 201500, bytes: 9000),
        copy('Blaue Stunde', 'a.flac', ms: 199000, bytes: 5000, mime: 'audio/flac'),
      ]),
      [
        ['a.flac', 'large.mp3', 'small.mp3'],
        ['z1', 'z2'],
      ],
    );
  });

  test('keeps different recordings apart', () {
    expect(
      paths([
        copy('Lied', 'studio'),
        copy('Lied', 'live', ms: 260000),
        copy('Lied', 'cover version', artist: 'Schmidt'),
        copy('Lied', 'podcast', kind: MediaKind.podcast),
        copy('Track 1', 'a', artist: null),
        copy('Track 1', 'b', artist: null),
        copy('Kaputt', 'c', ms: 0),
        copy('Kaputt', 'd', ms: 0),
      ]),
      isEmpty,
    );
  });
}
