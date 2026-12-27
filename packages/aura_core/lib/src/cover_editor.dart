part of 'tag_editor.dart';

/// An image that can be stored in music files. All players understand JPEG and PNG, and only those.
final class Cover {
  const Cover._(this.bytes, this.mimeType);

  /// Larger ones would blow up every file of an album.
  static const maxBytes = 5 * 1024 * 1024;

  final Uint8List bytes;
  final String mimeType;

  /// `null` for other formats and for images that are too large. Whether the image is intact is not checked.
  static Cover? tryParse(Uint8List bytes) {
    if (bytes.length > maxBytes) return null;
    if (_startsWith(bytes, const [0xFF, 0xD8, 0xFF])) return Cover._(bytes, 'image/jpeg');
    if (_startsWith(bytes, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return Cover._(bytes, 'image/png');
    return null;
  }
}

/// Replaces the front cover, while a picture of the back, for example, stays. Without a [cover], all pictures go.
final class CoverChange {
  const CoverChange(this.cover);

  final Cover? cover;
}

bool _startsWith(Uint8List data, List<int> magic) =>
    data.length >= magic.length && Iterable<int>.generate(magic.length).every((i) => data[i] == magic[i]);

const _frontCover = 3;

/// Programs that do not care about the purpose of a picture store it as "other".
bool _isReplaced(int? pictureType) => pictureType == _frontCover || pictureType == 0;

/// Applies [change] to the entries of a tag. The new cover goes before all other pictures, as some players only look
/// at the first one.
void _changeCover<T>(
  List<T> entries,
  CoverChange change, {
  required bool Function(T entry) isPicture,
  required int? Function(T entry) typeOf,
  required T Function(Cover cover) create,
}) {
  final first = entries.indexWhere(isPicture);
  final cover = change.cover;
  entries.removeWhere((entry) => isPicture(entry) && (cover == null || _isReplaced(typeOf(entry))));
  if (cover != null) entries.insert(first < 0 ? entries.length : first, create(cover));
}

Uint8List _joined(List<List<int>> parts) {
  final builder = BytesBuilder(copy: false);
  parts.forEach(builder.add);
  return builder.takeBytes();
}

void _changeId3Cover(List<_Frame> frames, int version, CoverChange change) => _changeCover(
  frames,
  change,
  isPicture: (frame) => frame.id == 'APIC',
  typeOf: (frame) {
    // Encoding, MIME type, zero, picture type
    final data = _frameContent(frame, version);
    final zero = data?.indexOf(0, 1) ?? -1;
    return zero < 0 || zero + 1 >= data!.length ? null : data[zero + 1];
  },
  create: (cover) => (
    id: 'APIC',
    flags: 0,
    data: _joined([
      [0, ...latin1.encode(cover.mimeType), 0, _frontCover, 0],
      cover.bytes,
    ]),
  ),
);

/// The picture block of FLAC, which Ogg stores as text. Size and depth of the image are optional and left at zero.
Uint8List _flacPicture(Cover cover) => _joined([
  _toUint32(_frontCover),
  _toUint32(cover.mimeType.length),
  latin1.encode(cover.mimeType),
  Uint8List(4 + 16),
  _toUint32(cover.bytes.length),
  cover.bytes,
]);

const _oggPicture = 'METADATA_BLOCK_PICTURE';

void _changeOggCover(List<Uint8List> entries, CoverChange change) => _changeCover(
  entries,
  change,
  // The other two are how it was done before there was a standard.
  isPicture: (entry) => const {_oggPicture, 'COVERART', 'COVERARTMIME'}.contains(_vorbisName(entry)),
  typeOf: (entry) {
    if (_vorbisName(entry) != _oggPicture) return _frontCover;
    try {
      // The first 8 characters hold 6 bytes.
      final start = _oggPicture.length + 1;
      return _uint32(base64.decode(_ascii(entry, start, start + 8)), 0);
    } on FormatException {
      return null;
    }
  },
  create: (cover) => latin1.encode('$_oggPicture=${base64.encode(_flacPicture(cover))}'),
);

void _changeMp4Cover(List<_Atom> items, CoverChange change) => _changeCover(
  items,
  change,
  isPicture: (item) => item.type == 'covr',
  typeOf: (_) => _frontCover, // there is no other kind
  create: (cover) => (
    type: 'covr',
    data: _atom(
      'covr',
      _atom(
        'data',
        _joined([
          [0, 0, 0, cover.mimeType == 'image/png' ? 14 : 13, 0, 0, 0, 0],
          cover.bytes,
        ]),
      ),
    ),
  ),
);
