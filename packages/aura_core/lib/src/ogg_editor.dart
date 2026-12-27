part of 'tag_editor.dart';

// ---- Ogg with Vorbis or Opus: the comments are the second packet, spread over numbered pages with checksums

const _oggHeaderBytes = 27;
const _oggContinued = 1;
const _oggFirst = 2;
const _oggLast = 4;

final _oggTable = Uint32List.fromList([
  for (var i = 0; i < 256; i++)
    Iterable<int>.generate(8)
        .fold(i << 24, (crc, _) => (crc << 1 ^ (crc & 0x80000000 != 0 ? 0x04C11DB7 : 0)) & 0xFFFFFFFF),
]);

/// The checksum of a page, whose own checksum field counts as zero.
int _oggChecksum(Uint8List page) {
  var crc = 0;
  for (var i = 0; i < page.length; i++) {
    final byte = i >= 22 && i < 26 ? 0 : page[i];
    crc = (crc << 8 & 0xFFFFFFFF) ^ _oggTable[crc >> 24 ^ byte];
  }
  return crc;
}

final class _OggPage {
  _OggPage(this.bytes) : _view = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData _view;

  int get flags => bytes[5];
  int get serial => _view.getUint32(14, Endian.little);
  int get number => _view.getUint32(18, Endian.little);
  Uint8List get lacing => Uint8List.sublistView(bytes, _oggHeaderBytes, _oggHeaderBytes + bytes[26]);
  Uint8List get content => Uint8List.sublistView(bytes, _oggHeaderBytes + bytes[26]);
  bool get isIntact => _view.getUint32(22, Endian.little) == _oggChecksum(bytes);

  void renumber(int number) {
    _view.setUint32(18, number, Endian.little);
    seal();
  }

  void seal() => _view.setUint32(22, _oggChecksum(bytes), Endian.little);
}

/// Refuses damaged pages: giving them a valid checksum would hide the damage from players.
_OggPage _oggPage(_Reader file, int at) {
  final header = file.read(at, _oggHeaderBytes);
  if (_ascii(header, 0, 4) != 'OggS' || header[4] != 0) throw const UneditableFileException('damaged Ogg page');
  final lacing = file.read(at + _oggHeaderBytes, header[26]);
  final page = _OggPage(file.read(at, lacing.fold(_oggHeaderBytes + lacing.length, (sum, value) => sum + value)));
  if (!page.isIntact) throw const UneditableFileException('damaged Ogg page');
  return page;
}

typedef _OggHeader = ({
  int serial,

  /// What comes before the comments in their packet.
  Uint8List magic,

  /// The packets after the first page: comments, and the codebooks in case of Vorbis.
  List<Uint8List> packets,
  int start,
  int end,
  int pages,
});

_OggHeader _readOgg(_Reader file) {
  final first = _oggPage(file, 0);
  final id = first.content;
  bool startsWith(Uint8List data, List<int> magic) =>
      data.length >= magic.length && Iterable<int>.generate(magic.length).every((i) => data[i] == magic[i]);
  Uint8List vorbis(int type) => Uint8List.fromList([type, ...latin1.encode('vorbis')]);
  final List<Uint8List> magics;
  if (startsWith(id, vorbis(1))) {
    magics = [vorbis(3), vorbis(5)];
  } else if (startsWith(id, latin1.encode('OpusHead'))) {
    magics = [latin1.encode('OpusTags')];
  } else {
    throw const UneditableFileException('neither Vorbis nor Opus');
  }
  final firstLacing = first.lacing;
  if (first.flags & _oggFirst == 0 ||
      firstLacing.last == 255 ||
      firstLacing.take(firstLacing.length - 1).any((v) => v != 255)) {
    throw const UneditableFileException('unexpected Ogg pages');
  }

  final packets = <Uint8List>[];
  final packet = BytesBuilder();
  var at = first.bytes.length;
  var pages = 1;
  var size = 0;
  while (packets.length < magics.length) {
    final page = _oggPage(file, at);
    // Several streams side by side are videos or the like.
    if (page.serial != first.serial ||
        page.number != first.number + pages ||
        page.flags & (_oggFirst | _oggLast) != 0 ||
        (page.flags & _oggContinued != 0) != packet.isNotEmpty) {
      throw const UneditableFileException('unexpected Ogg pages');
    }
    if ((size += page.bytes.length) > _maxMetadataBytes) throw const UneditableFileException('metadata too large');
    final content = page.content;
    var from = 0;
    for (final (i, length) in page.lacing.indexed) {
      packet.add(Uint8List.sublistView(content, from, from += length));
      if (length == 255) continue;
      packets.add(packet.takeBytes());
      // Sound begins on a page of its own.
      if (packets.length == magics.length && i != page.lacing.length - 1) {
        throw const UneditableFileException('unexpected Ogg pages');
      }
    }
    at += page.bytes.length;
    pages++;
  }
  for (final (i, magic) in magics.indexed) {
    if (!startsWith(packets[i], magic)) throw const UneditableFileException('unexpected Ogg packets');
  }
  return (
    serial: first.serial,
    magic: magics.first,
    packets: packets,
    start: first.bytes.length,
    end: at,
    pages: pages - 1,
  );
}

Uint8List _oggComments(_OggHeader header) => Uint8List.sublistView(header.packets.first, header.magic.length);

List<_Part> _editOgg(_Reader file, Map<TagKey, String> changes) {
  final header = _readOgg(file);
  final comments = _editVorbis(_oggComments(header), changes, keepRest: true);
  final firstNumber = _oggPage(file, 0).number + 1;
  final pages = _oggPages(
    [
      Uint8List.fromList([...header.magic, ...comments]),
      ...header.packets.skip(1),
    ],
    header.serial,
    firstNumber,
  );
  final shift = pages.length - header.pages;
  return [
    _Copy(0, header.start),
    for (final page in pages) _Bytes(page.bytes),
    if (shift == 0) _Copy(header.end, file.length) else _OggRenumbered(file, header.end, header.serial, shift),
  ];
}

List<_OggPage> _oggPages(List<Uint8List> packets, int serial, int number) {
  final lacing = [
    for (final packet in packets) ...[for (var i = 0; i < packet.length ~/ 255; i++) 255, packet.length % 255],
  ];
  final content = (BytesBuilder(copy: false)..add([for (final packet in packets) ...packet])).takeBytes();
  final pages = <_OggPage>[];
  var from = 0;
  for (var i = 0; i < lacing.length; i += 255) {
    final values = lacing.sublist(i, min(i + 255, lacing.length));
    final to = values.fold(from, (sum, value) => sum + value);
    final bytes = Uint8List(_oggHeaderBytes + values.length + to - from)
      ..setAll(0, latin1.encode('OggS'))
      ..[5] = i > 0 && lacing[i - 1] == 255 ? _oggContinued : 0
      // The position is 0, or -1 on a page on which no packet ends.
      ..fillRange(6, 14, values.every((value) => value == 255) ? 0xFF : 0)
      ..[26] = values.length
      ..setAll(_oggHeaderBytes, values)
      ..setRange(_oggHeaderBytes + values.length, _oggHeaderBytes + values.length + to - from, content, from);
    ByteData.sublistView(bytes).setUint32(14, serial, Endian.little);
    pages.add(_OggPage(bytes)..renumber(number + pages.length));
    from = to;
  }
  return pages;
}

/// The sound, unchanged except for the numbers of its pages.
final class _OggRenumbered extends _Part {
  _OggRenumbered(this.file, this.start, this.serial, this.shift);

  final _Reader file;
  final int start;
  final int serial;
  final int shift;

  @override
  void writeTo(RandomAccessFile output, RandomAccessFile input) {
    var at = start;
    for (var last = false; !last && at < file.length;) {
      final page = _oggPage(file, at);
      if (page.serial != serial) throw const UneditableFileException('unexpected Ogg pages');
      last = page.flags & _oggLast != 0;
      at += page.bytes.length;
      page.renumber(page.number + shift);
      output.writeFromSync(page.bytes);
    }
    // Another recording may follow, which has numbers of its own.
    _Copy(at, file.length).writeTo(output, input);
  }
}
