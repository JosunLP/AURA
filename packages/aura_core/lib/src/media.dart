enum MediaKind { music, audiobook, podcast, video }

/// What a platform scanner reports about one file, or about one track of it. [path] identifies it; [uri] is how to
/// open the file and may change.
final class ScannedFile {
  const ScannedFile({
    required this.path,
    required this.uri,
    required this.title,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.composer,
    this.year,
    this.trackNumber,
    this.discNumber,
    this.startMs,
    this.durationMs = 0,
    this.sizeBytes = 0,
    this.modifiedAtMs = 0,
    this.mimeType = '',
    this.kind = MediaKind.music,
  });

  final String path;
  final String uri;
  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final String? composer;
  final int? year;
  final int? trackNumber;
  final int? discNumber;

  /// Where the track begins, if several share one file. Their [path] is then that of the file, `#` and a number.
  final int? startMs;
  final int durationMs;
  final int sizeBytes;
  final int modifiedAtMs;
  final String mimeType;
  final MediaKind kind;

  /// How the path of a file begins that lies on a server.
  static const remotePrefix = 'server:';
  bool get isRemote => path.startsWith(remotePrefix);

  /// The [modifiedAtMs] of a file on a server whose tags are still to be read.
  static const unread = -1;
  bool get isUnread => modifiedAtMs == unread;

  /// Comes from the vault, so that its name must not appear outside of the app.
  bool get isSecret => path.startsWith('vault:');

  bool get isPassage => startMs != null;

  /// The file itself, also for a track that is only a part of it.
  String get audioPath => isPassage ? path.substring(0, path.lastIndexOf('#')) : path;

  String get fileName => path.substring(path.lastIndexOf('/') + 1);

  String get folder {
    final slash = path.lastIndexOf('/');
    return slash < 0 ? '' : path.substring(0, slash);
  }

  Duration get duration => Duration(milliseconds: durationMs);

  ScannedFile copyWith({MediaKind? kind, int? durationMs, int? sizeBytes, int? modifiedAtMs}) => ScannedFile(
    path: path,
    uri: uri,
    title: title,
    artist: artist,
    album: album,
    albumArtist: albumArtist,
    genre: genre,
    composer: composer,
    year: year,
    trackNumber: trackNumber,
    discNumber: discNumber,
    startMs: startMs,
    durationMs: durationMs ?? this.durationMs,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    modifiedAtMs: modifiedAtMs ?? this.modifiedAtMs,
    mimeType: mimeType,
    kind: kind ?? this.kind,
  );

  (Object?, Object?) get _fields => (
    (path, uri, title, artist, album, albumArtist, genre, composer),
    (year, trackNumber, discNumber, startMs, durationMs, sizeBytes, modifiedAtMs, mimeType, kind),
  );

  @override
  bool operator ==(Object other) => other is ScannedFile && other._fields == _fields;

  @override
  int get hashCode => _fields.hashCode;
}

final class MediaItem {
  const MediaItem({required this.id, required this.file, this.addedAtMs = 0, this.missing = false});

  final int id;
  final ScannedFile file;
  final int addedAtMs;
  final bool missing;

  /// From another app, the vault or a server and not part of the library, so nothing may be stored about it.
  bool get isGuest => id < 0;

  String get title => file.title;
  String? get artist => file.artist;
  String? get album => file.album;

  /// Artist an album is filed under.
  String? get groupingArtist => file.albumArtist ?? file.artist;

  /// AAC and ALAC share audio/mp4, so the container alone never proves a file is lossless.
  bool get isLossless => _losslessTypes.contains(file.mimeType.toLowerCase());

  static const _losslessTypes = {
    'audio/flac', 'audio/x-flac', 'audio/wav', 'audio/x-wav', 'audio/wave', 'audio/vnd.wave', //
    'audio/alac', 'audio/aiff', 'audio/x-aiff', 'audio/x-ape', 'audio/x-wavpack',
  };
}

final class MediaStats {
  const MediaStats({
    this.favorite = false,
    this.rating = 0,
    this.excluded = false,
    this.playCount = 0,
    this.skipCount = 0,
    this.lastPlayedAtMs,
    this.resumePositionMs = 0,
  });

  static const none = MediaStats();

  final bool favorite;
  final int rating;

  /// Left out of shuffles and mixes, still playable directly.
  final bool excluded;
  final int playCount;
  final int skipCount;
  final int? lastPlayedAtMs;
  final int resumePositionMs;
}

/// A chapter stored in the file itself.
final class Chapter {
  const Chapter({required this.title, required this.start});

  /// Empty if the file does not name it.
  final String title;
  final Duration start;
}

/// Index of the chapter playing at [position], or -1 before the first one.
int chapterIndexAt(List<Chapter> chapters, Duration position) =>
    chapters.lastIndexWhere((chapter) => chapter.start <= position);

final class Bookmark {
  const Bookmark({required this.id, required this.mediaId, required this.position, this.name = ''});

  final int id;
  final int mediaId;
  final Duration position;
  final String name;
}

/// An immutable view of the library; every feature works on this rather than on the database.
final class LibrarySnapshot {
  LibrarySnapshot(this.items, [this._stats = const {}, this._guests = const {}]);

  static final empty = LibrarySnapshot(const []);

  final List<MediaItem> items;
  final Map<int, MediaStats> _stats;

  /// Can be looked up, but does not appear among [items].
  final Map<int, MediaItem> _guests;
  late final Map<int, MediaItem> _byId = {for (final item in items) item.id: item};

  MediaItem? operator [](int id) => id < 0 ? _guests[id] : _byId[id];
  MediaStats statsOf(int id) => _stats[id] ?? MediaStats.none;
}
