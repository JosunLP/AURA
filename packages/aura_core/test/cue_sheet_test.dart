import 'package:aura_core/aura_core.dart';
import 'package:test/test.dart';

void main() {
  List<(String, int)> parse(String text, [String name = 'Album.flac']) => [
    for (final chapter in parseCueSheet(text, audioName: name)?.chapters ?? const <Chapter>[])
      (chapter.title, chapter.start.inMilliseconds),
  ];

  test('tracks begin at index 01 and name guests', () {
    const sheet =
        '\uFEFFREM GENRE Rock\r\nPERFORMER "Band"\r\nTITLE "Album"\r\nFILE "Album (1999).wav" WAVE\r\n'
        '  TRACK 01 AUDIO\r\n    TITLE "Der "große" Tag"\r\n    PERFORMER "Band"\r\n    INDEX 01 00:00:00\r\n'
        '  TRACK 02 AUDIO\r\n    TITLE Ohne Zeichen\r\n    PERFORMER "Gast"\r\n'
        '    INDEX 00 03:58:00\r\n    INDEX 01 04:01:37\r\n    INDEX 02 05:00:00\r\n'
        '  track 03 audio\r\n    index 1 75:00:74\r\n';
    expect(parse(sheet), [('Der "große" Tag', 0), ('Gast – Ohne Zeichen', 241493), ('', 4500987)]);
  });

  test('everything about the album and its tracks is read', () {
    final sheet = parseCueSheet(
      'REM GENRE "Post Rock"\nREM DATE 1999-05\nREM COMMENT "x"\nTITLE "Album"\nPERFORMER "Band"\nFILE "a.wav" WAVE\n'
      'TRACK 05 AUDIO\nTITLE "Eins"\nINDEX 01 00:00:00\nTRACK 06 AUDIO\nPERFORMER "Gast"\nINDEX 01 02:00:00\n',
      audioName: 'a.flac',
    )!;
    expect((sheet.title, sheet.artist, sheet.genre, sheet.year), ('Album', 'Band', 'Post Rock', 1999));
    expect(sheet.tracks, [
      (number: 5, title: 'Eins', artist: null, start: Duration.zero),
      (number: 6, title: '', artist: 'Gast', start: const Duration(minutes: 2)),
    ]);
  });

  test('of several files only the tracks of the right one count', () {
    String file(String name, List<int> minutes) =>
        'FILE "$name" WAVE\n${[for (final m in minutes) 'TRACK 01 AUDIO\nTITLE "$name $m"\nINDEX 01 $m:00:00'].join('\n')}\n';
    final sheet = file(r'C:\Rip\CD1.wav', [0, 5]) + file('CD2.wav', [0, 7, 9]) + file('single.wav', [0]);
    expect(parse(sheet, 'cd1.FLAC'), hasLength(2));
    expect(parse(sheet, 'CD2.flac'), hasLength(3));
    expect(parse(sheet, 'single.flac'), isEmpty, reason: 'one track is the file itself');
    expect(parse(sheet, 'other.flac'), isEmpty);
  });

  test('nonsense is ignored', () {
    for (final text in ['', 'TITLE', 'INDEX 01 00:00:00', 'TRACK 01 AUDIO\nTITLE "x"', 'FILE "x" WAVE\nINDEX 01 1:2']) {
      expect(parse(text), isEmpty);
    }
    expect(parse('FILE a.wav WAVE\nTRACK 1\nINDEX 01 x\nTRACK 2\nINDEX 01 0:1:0\nTRACK 3\nINDEX 01 0:0:0'), [
      ('', 0),
      ('', 1000),
    ]);
  });
}
