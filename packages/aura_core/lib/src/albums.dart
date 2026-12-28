/// Which files belong to the same album. Tags alone do not tell: discs have titles or folders of their own, some files
/// name the artist of the album and others do not, and whole folders have no tags at all.
library;

import 'package:collection/collection.dart';

import 'media.dart';
import 'text_folding.dart';

/// An album as it was found: [key] identifies it, [name] and [artist] are how it is shown.
final class Album {
  const Album._({required this.key, required this.name, required this.artist, required this.items});

  final String key;

  /// `null` for everything that belongs to no album.
  final String? name;
  final String? artist;

  /// By disc and number.
  final List<MediaItem> items;
}

/// The disc [item] is on, from its folder, the title of its album or its tag; 1 if nothing tells.
int discOf(MediaItem item) => _Reader().read(item).disc;

/// Whether both are on the same album. That can depend on what else there is in the [library].
bool onSameAlbum(MediaItem a, MediaItem b, {Iterable<MediaItem> library = const []}) {
  // Only what shares a folder or a title with them has a say, which spares sorting the whole library.
  final folders = {a.file.folder, b.file.folder};
  final titles = {?a.file.album, ?b.file.album};
  final related = {
    for (final item in library)
      if (titles.contains(item.file.album) || folders.contains(item.file.folder)) item.id: item,
    a.id: a,
    b.id: b,
  };
  bool holds(Album album, MediaItem item) => album.items.any((other) => other.id == item.id);
  return findAlbums(related.values).any((album) => album.name != null && holds(album, a) && holds(album, b));
}

/// Everything that belongs to no album comes in one without a name.
List<Album> findAlbums(Iterable<MediaItem> items) {
  final reader = _Reader();
  final tracks = [for (final item in items) reader.read(item)];
  final folders = tracks.groupListsBy((track) => track.folder);
  folders.forEach(_nameUntagged);

  // Folders that hold a single album are strong evidence that differing tags are mistakes.
  final dedicated = {
    for (final MapEntry(:key, :value) in folders.entries)
      if ({for (final track in value) track.title}.length == 1) key,
  };

  final albums = <Album>[];
  for (final MapEntry(key: title, value: members) in tracks.groupListsBy((track) => track.title).entries) {
    if (title == null) {
      albums.add(
        Album._(key: '', name: null, artist: null, items: [for (final track in _inOrder(members)) track.item]),
      );
      continue;
    }
    final parts = [
      for (final MapEntry(key: folder, value: tracks) in members.groupListsBy((track) => track.folder).entries)
        ..._partsOf(folder, tracks, dedicated: dedicated.contains(folder)),
    ];
    for (final MapEntry(key: artist, value: ofArtist) in parts.groupListsBy((part) => part.artist).entries) {
      if (artist == null) {
        albums.addAll([for (final part in ofArtist) _toAlbum('$title\u0000${part.folder}', part.tracks)]);
        continue;
      }
      // Several albums of one artist can share a title, such as "Live": their numbers then stand for other songs.
      final separate = <List<_Track>>[];
      for (final part in ofArtist.sortedBy((part) => part.folder)) {
        final same = separate.where((tracks) => !_contradict(tracks, part.tracks)).firstOrNull;
        if (same != null) {
          same.addAll(part.tracks);
          continue;
        }
        separate.add([...part.tracks]);
      }
      // The folder is always part of the key, so that no album takes over that of another one which has disappeared.
      for (final tracks in separate) {
        albums.add(_toAlbum('$title\u0000$artist\u0000${tracks.first.folder}', tracks));
      }
    }
  }
  return albums;
}

final class _Track {
  _Track(this.item, {required this.folder, required this.folderName, required this.disc, required this.number});

  final MediaItem item;

  /// Without the part that only names the disc.
  final String folder;
  final String folderName;
  final int disc;
  final int? number;

  /// What titles are compared by; `null` without an album.
  String? title;
  String? name;

  /// As the folder names it, for files that do not.
  String? folderArtist;
  String? albumArtist;
  String? artist;

  (int, int)? get place => number == null ? null : (disc, number!);
}

typedef _Part = ({String folder, String? artist, List<_Track> tracks});

/// The tracks with one title in one folder, which are one album unless something speaks against it.
List<_Part> _partsOf(String folder, List<_Track> tracks, {required bool dedicated}) {
  final named = tracks.where((track) => track.albumArtist != null).groupListsBy((track) => track.albumArtist!);
  final loose = tracks.where((track) => track.albumArtist == null).toList();

  // Some programs store the artist of every single song as that of the album.
  if (named.length > 1 && dedicated && !_collide(tracks, allNumbered: true)) {
    return [(folder: folder, artist: null, tracks: tracks)];
  }
  if (named.length == 1 && dedicated && !_collide(tracks)) {
    return [(folder: folder, artist: named.keys.single, tracks: tracks)];
  }

  final homeless = <_Track>[];
  for (final track in loose) {
    (named[track.artist] ?? homeless).add(track);
  }
  final artists = {for (final track in homeless) track.artist};
  return [
    for (final MapEntry(:key, :value) in named.entries) (folder: folder, artist: key, tracks: value),
    if (homeless.isNotEmpty)
      if (artists.length == 1)
        (folder: folder, artist: artists.single, tracks: homeless)
      else if (dedicated || !_collide(homeless))
        (folder: folder, artist: null, tracks: homeless)
      else
        for (final MapEntry(:key, :value) in homeless.groupListsBy((track) => track.artist).entries)
          (folder: folder, artist: key, tracks: value),
  ];
}

/// Whether two of [tracks] claim the same place on an album.
bool _collide(Iterable<_Track> tracks, {bool allNumbered = false}) {
  final places = <(int, int)>{};
  for (final track in tracks) {
    final place = track.place;
    if (place == null ? allNumbered : !places.add(place)) return true;
  }
  return false;
}

/// Whether the same numbers mostly stand for different songs.
bool _contradict(List<_Track> a, List<_Track> b) {
  final titles = {for (final track in a) ?track.place: fold(track.item.title)};
  var (shared, different) = (0, 0);
  for (final track in b) {
    final other = titles[track.place];
    if (other == null) continue;
    shared++;
    if (other != fold(track.item.title)) different++;
  }
  return different * 2 > shared;
}

/// Files without tags take the album from the others in their folder, or from the name of the folder if they are
/// numbered like an album.
void _nameUntagged(String folder, List<_Track> tracks) {
  final untagged = tracks.where((track) => track.title == null).toList();
  if (untagged.isEmpty) return;
  final tagged = tracks.where((track) => track.title != null).toList();
  if (untagged.any((track) => track.number == null)) return;
  if (tagged.length >= 3 && {for (final track in tagged) track.title}.length == 1) {
    if (_collide(tracks)) return;
    final example = tagged.first;
    for (final track in untagged) {
      track
        ..title = example.title
        ..name = example.name;
    }
    return;
  }
  if (untagged.length < 3 || _collide(untagged) || untagged.every((track) => track.number! > 2)) return;
  final (:artist, :album) = _parseFolder(untagged.first.folderName);
  if (album == null) return;
  for (final track in untagged) {
    track
      ..title = _comparable(album)
      ..name = album
      ..folderArtist = artist;
  }
}

Album _toAlbum(String key, List<_Track> members) {
  final tracks = _inOrder(members);
  String? mostCommon(Iterable<String?> names) {
    final counts = <String, int>{};
    for (final name in names.nonNulls) {
      counts[name] = (counts[name] ?? 0) + 1;
    }
    return counts.entries.fold<MapEntry<String, int>?>(null, (a, b) => a == null || b.value > a.value ? b : a)?.key;
  }

  String? artists() {
    final byKey = <String, String>{};
    final named = tracks.where((track) => track.albumArtist != null);
    final one = {for (final track in named) track.albumArtist}.length == 1;
    if (one) return mostCommon(named.map((track) => track.item.file.albumArtist));
    for (final track in tracks) {
      if (track.artist case final key?) byKey[key] ??= _primary(track.item.artist ?? track.item.file.albumArtist!);
    }
    if (byKey.isEmpty) return mostCommon(tracks.map((track) => track.folderArtist));
    return byKey.length <= 3 ? byKey.values.join(', ') : '${byKey.values.take(3).join(', ')} …';
  }

  return Album._(
    key: key,
    name: mostCommon(tracks.map((track) => track.name)),
    artist: artists(),
    items: [for (final track in tracks) track.item],
  );
}

const _last = 1 << 30;

List<_Track> _inOrder(List<_Track> tracks) => tracks.sorted((a, b) {
  final disc = a.disc.compareTo(b.disc);
  if (disc != 0) return disc;
  final number = (a.number ?? _last).compareTo(b.number ?? _last);
  return number != 0 ? number : compareNatural(a.item.file.path, b.item.file.path);
});

/// Reads tags and paths. Remembers what it has worked out, as most files share it with others.
final class _Reader {
  final _names = <String, ({String base, int? disc})>{};
  final _keys = <String, String>{};
  final _artists = <String, String>{};
  final _places = <String, bool>{};
  final _folders = <String, ({String path, String name, int? disc})>{};

  _Track read(MediaItem item) {
    final file = item.file;
    final folder = _folders[file.folder] ??= _splitFolder(file.folder);
    // A file within another one has no name of its own.
    final fromName = file.isPassage || file.trackNumber != null ? null : _numberIn(file.fileName);

    // Android gives files without an album the name of their folder.
    final album = file.album;
    final isPlace =
        album != null &&
        file.albumArtist == null &&
        file.folder.endsWith(album) &&
        (_places[album] ??= _isPlace(album));
    final untagged =
        album != null &&
        file.albumArtist == null &&
        (file.artist == null || isPlace) &&
        file.folder.split('/').last == album;
    final tag = untagged && isPlace && file.trackNumber == null ? null : album;
    final split = tag == null ? null : _names[tag] ??= _splitDisc(tag);

    final track = _Track(
      item,
      folder: folder.path,
      folderName: folder.name,
      disc: folder.disc ?? split?.disc ?? file.discNumber ?? fromName?.disc ?? 1,
      number: file.trackNumber ?? fromName?.number,
    );
    if (split != null) {
      var name = split.base;
      if (name.isEmpty || untagged) {
        // "CD 1" says nothing about the album, the folder around it does.
        final parsed = folder.disc != null || untagged ? _parseFolder(folder.name) : (artist: null, album: null);
        name = parsed.album ?? (name.isEmpty ? tag! : name);
        track.folderArtist = parsed.artist;
      }
      track
        ..name = name
        ..title = _keys[name] ??= _comparable(name);
    }
    if (file.albumArtist case final artist?) track.albumArtist = _artists[artist] ??= _artistKey(artist);
    if (file.artist ?? file.albumArtist case final artist?) track.artist = _artists[artist] ??= _artistKey(artist);
    return track;
  }
}

String _comparable(String text) {
  final words = foldedWords(text).map((variants) => variants.first).join(' ');
  return words.isEmpty ? fold(text) : words;
}

const _various = {
  'various', 'various artists', 'various artist', 'va', 'v a', 'verschiedene', 'verschiedene interpreten', //
  'verschiedene kunstler',
  'diverse',
  'diverse interpreten',
  'diverse kunstler',
  'diverse artister',
  'blandade artister',
};

String _artistKey(String artist) {
  final key = _comparable(_primary(artist));
  return _various.contains(key)
      ? 'various artists'
      : key.startsWith('the ')
      ? key.substring(4)
      : key;
}

final _guest = RegExp(r'\s*(?:[(\[]\s*)?\b(?:feat\.?|ft\.|featuring)\s.*$|\s*;.*$', caseSensitive: false);

final _mayNameGuest = RegExp('[fF][eEtT]|;');

/// [artist] without guests, who change from song to song.
String _primary(String artist) {
  if (!artist.contains(_mayNameGuest)) return artist;
  final primary = artist.replaceFirst(_guest, '').trim();
  return primary.isEmpty ? artist : primary;
}

const _disc = '(?:disc|disk|cd|dvd|disque|skiva)';
final _discInBrackets = RegExp(
  '[\\s,;:_–—-]*[(\\[{]\\s*$_disc\\s*[.#:_-]?\\s*(\\d{1,2}|one|two|three|four|i{1,3}|iv)\\b[^)\\]}]*[)\\]}]',
  caseSensitive: false,
);
final _discAtEnd = RegExp(
  '(?:^|[\\s,;:_–—-]+)$_disc\\s*[.#_-]?\\s*(\\d{1,2})(?:\\s*(?:of|von|av|/)\\s*\\d{1,2})?\\s*\$',
  caseSensitive: false,
);
final _discFolder = RegExp('^$_disc\\s*[.#_-]?\\s*(\\d{1,2})(?!\\d)(?:[\\s_:.,–—(\\[-].*)?\$', caseSensitive: false);
final _mayNameDisc = RegExp('dis[ckq]|cd|dvd|skiva', caseSensitive: false);
const _numerals = {'one': 1, 'two': 2, 'three': 3, 'four': 4, 'i': 1, 'ii': 2, 'iii': 3, 'iv': 4};

/// "Live (Disc 2)" is disc 2 of "Live". Volumes and parts are left alone: they are usually albums of their own.
({String base, int? disc}) _splitDisc(String name) {
  // Large libraries have thousands of names, of which few need a closer look.
  if (!name.contains(_mayNameDisc)) return (base: name.trim(), disc: null);
  final match = _discInBrackets.firstMatch(name) ?? _discAtEnd.firstMatch(name);
  if (match == null) return (base: name.trim(), disc: null);
  final number = match[1]!.toLowerCase();
  return (base: name.replaceRange(match.start, match.end, '').trim(), disc: int.tryParse(number) ?? _numerals[number]);
}

({String path, String name, int? disc}) _splitFolder(String folder) {
  final slash = folder.lastIndexOf('/');
  if (!folder.contains(_mayNameDisc)) return (path: folder, name: folder.substring(slash + 1), disc: null);
  final (parent, name) = (slash < 0 ? '' : folder.substring(0, slash), folder.substring(slash + 1));
  final only = _discFolder.firstMatch(name);
  if (only != null && parent.isNotEmpty) {
    return (path: parent, name: parent.substring(parent.lastIndexOf('/') + 1), disc: int.parse(only[1]!));
  }
  final (:base, :disc) = _splitDisc(name);
  if (disc == null || base.isEmpty) return (path: folder, name: name, disc: disc);
  return (path: slash < 0 ? base : '$parent/$base', name: base, disc: disc);
}

final _discAndNumber = RegExp(r'^(\d{1,2})[-.](\d{2})(?=[\s._-])');
final _number = RegExp(r'^(\d{1,3})(?=[\s._)-])');

/// "03 Song.mp3" or "2-03 Song.mp3".
({int? disc, int? number})? _numberIn(String fileName) {
  final both = _discAndNumber.firstMatch(fileName);
  if (both != null) return (disc: int.parse(both[1]!), number: int.parse(both[2]!));
  final number = _number.firstMatch(fileName);
  return number == null ? null : (disc: null, number: int.parse(number[1]!));
}

/// Folders in which files of all kinds end up.
bool _isPlace(String name) => const {
  '', '0', 'music', 'musik', 'my music', 'eigene musik', 'songs', 'audio', 'media', 'download', 'downloads', //
  'documents', 'dokumente', 'audiobooks', 'horbucher', 'ljudbocker', 'podcasts', 'recordings', 'mp3', 'flac',
  'whatsapp audio', 'telegram', 'telegram audio', 'bluetooth', 'aura', 'various', 'sonstiges', 'unsorted', 'new folder',
  'neuer ordner', 'playlist', 'playlists', 'favorites', 'favoriten',
}.contains(_comparable(name));

final _details = RegExp(
  r'\s*(?:\((?:19|20)\d\d\)|\[[^\]]*\]|\((?:mp3|flac|m4a|aac|ogg|opus|wav|web|\d{2,3} ?kbps)[^)]*\))',
  caseSensitive: false,
);
final _year = RegExp(r'^(?:19|20)\d\d$');
final _leadingYear = RegExp(r'^[(\[](?:19|20)\d\d[)\]]\s*');

/// "Artist - 1999 - Album (1999) [FLAC]" and shorter forms of it.
({String? artist, String? album}) _parseFolder(String name) {
  if (_isPlace(name) || name.startsWith('@')) return (artist: null, album: null);
  final clean = name.replaceAll('_', ' ').replaceFirst(_leadingYear, '').replaceAll(_details, '').trim();
  final parts = [
    for (final part in clean.split(RegExp(r'\s+[-–—]\s+')))
      if (part.trim().isNotEmpty) part.trim(),
  ];
  // "1984" may well be the album.
  final named = parts.length < 2 ? parts : parts.whereNot(_year.hasMatch).toList();
  if (named.isEmpty) return (artist: null, album: parts.lastOrNull ?? name);
  return named.length == 1
      ? (artist: null, album: named.single)
      : (artist: named.first, album: named.skip(1).join(' - '));
}
