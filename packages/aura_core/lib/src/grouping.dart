import 'package:collection/collection.dart';

import 'albums.dart';
import 'media.dart';
import 'text_folding.dart';

enum GroupKind { album, artist, genre, folder }

final class MediaGroup {
  const MediaGroup({required this.kind, required this.key, this.name, this.subtitle, required this.items});

  final GroupKind kind;
  final String key;

  /// `null` when the tag is absent; the UI supplies a localized "Unknown".
  final String? name;
  final String? subtitle;
  final List<MediaItem> items;
}

const _last = 1 << 30;

int _byAlbumOrder(MediaItem a, MediaItem b) {
  final disc = (a.file.discNumber ?? 1).compareTo(b.file.discNumber ?? 1);
  if (disc != 0) return disc;
  final track = (a.file.trackNumber ?? _last).compareTo(b.file.trackNumber ?? _last);
  return track != 0 ? track : a.file.path.compareTo(b.file.path);
}

int _byYearThenAlbum(MediaItem a, MediaItem b) {
  final year = (a.file.year ?? _last).compareTo(b.file.year ?? _last);
  if (year != 0) return year;
  final album = (a.album ?? '').compareTo(b.album ?? '');
  return album != 0 ? album : _byAlbumOrder(a, b);
}

/// Whether [next] comes right after [item] on the same album of the [library], where the transition is part of the work.
bool followsOnAlbum(MediaItem item, MediaItem next, {Iterable<MediaItem> library = const []}) {
  final (track, nextTrack) = (item.file.trackNumber, next.file.trackNumber);
  return track != null &&
      nextTrack == track + 1 &&
      item.album != null &&
      next.album != null &&
      discOf(item) == discOf(next) &&
      onSameAlbum(item, next, library: library);
}

List<MediaItem> sortedByTitle(Iterable<MediaItem> items) {
  final keyed = [for (final item in items) (fold(item.title), item)];
  keyed.sort((a, b) {
    final title = a.$1.compareTo(b.$1);
    return title != 0 ? title : a.$2.file.path.compareTo(b.$2.file.path);
  });
  return [for (final (_, item) in keyed) item];
}

/// The letter under which [name] is found in a sorted list; `#` for everything that does not begin with one.
String indexLetter(String? name) {
  final folded = fold(name ?? '');
  if (folded.isEmpty) return '#';
  final first = String.fromCharCode(folded.runes.first).toUpperCase();
  // Only letters have two cases, or else belong to scripts without any.
  return first != first.toLowerCase() || folded.runes.first > 0x2E7F ? first : '#';
}

/// Something new in the library: an album, or a song that belongs to none.
typedef Addition = ({MediaGroup? album, MediaItem item});

/// The newest first. An album counts once, however many of its songs are new.
List<Addition> recentlyAdded(Iterable<MediaItem> items, Iterable<MediaGroup> albums, {int limit = 20}) {
  final albumOf = {
    for (final album in albums)
      if (album.name != null)
        for (final item in album.items) item.id: album,
  };
  final newest = [...items];
  mergeSort(newest, compare: (a, b) => b.addedAtMs.compareTo(a.addedAtMs));
  final seen = <MediaGroup>{};
  final result = <Addition>[];
  for (final item in newest) {
    if (result.length >= limit) break;
    final album = albumOf[item.id];
    if (album == null || seen.add(album)) result.add((album: album, item: album?.items.first ?? item));
  }
  return result;
}

enum SongSort { title, artist, added, duration }

enum AlbumSort { name, artist, year, added }

/// Songs in the order of [sort]; the newest and the longest come first.
List<MediaItem> sortSongs(Iterable<MediaItem> items, SongSort sort) {
  final songs = sortedByTitle(items);
  switch (sort) {
    case SongSort.title:
      break;
    case SongSort.added:
      mergeSort(songs, compare: (a, b) => b.addedAtMs.compareTo(a.addedAtMs));
    case SongSort.duration:
      mergeSort(songs, compare: (a, b) => b.file.durationMs.compareTo(a.file.durationMs));
    case SongSort.artist:
      return [for (final artist in groupItems(songs, GroupKind.artist)) ...artist.items];
  }
  return songs;
}

/// Albums in the order of [sort], the newest first; what lacks the detail comes last.
List<MediaGroup> sortAlbums(List<MediaGroup> albums, AlbumSort sort) {
  List<MediaGroup> by<K extends Comparable<K>>(K? Function(MediaGroup) keyOf, {bool descending = false}) {
    final keyed = [for (final album in albums) (keyOf(album), album)];
    mergeSort(
      keyed,
      compare: (a, b) => switch ((a.$1, b.$1)) {
        (null, null) => 0,
        (null, _) => 1,
        (_, null) => -1,
        (final a?, final b?) => descending ? b.compareTo(a) : a.compareTo(b),
      },
    );
    return [for (final (_, album) in keyed) album];
  }

  return switch (sort) {
    AlbumSort.name => albums,
    AlbumSort.artist => by<String>((album) => album.subtitle == null ? null : fold(album.subtitle!)),
    AlbumSort.year => by<num>(
      (album) => album.items.map((item) => item.file.year).nonNulls.maxOrNull,
      descending: true,
    ),
    AlbumSort.added => by<num>((album) => album.items.map((item) => item.addedAtMs).max, descending: true),
  };
}

/// Groups sorted by name; the group without a name comes last.
List<MediaGroup> groupItems(Iterable<MediaItem> items, GroupKind kind) {
  final groups = [
    if (kind == GroupKind.album)
      for (final album in findAlbums(items))
        (
          fold(album.name ?? ''),
          MediaGroup(kind: kind, key: album.key, name: album.name, subtitle: album.artist, items: album.items),
        )
    else
      for (final MapEntry(:key, :value) in items.groupListsBy((item) => _keyOf(item, kind)).entries)
        (fold(_nameOf(value.first, kind) ?? ''), _toGroup(kind, key, value)),
  ];
  groups.sort((a, b) {
    if ((a.$2.name == null) != (b.$2.name == null)) return a.$2.name == null ? 1 : -1;
    final name = a.$1.compareTo(b.$1);
    return name != 0 ? name : a.$2.key.compareTo(b.$2.key);
  });
  return [for (final (_, group) in groups) group];
}

String _keyOf(MediaItem item, GroupKind kind) => switch (kind) {
  GroupKind.album => throw UnsupportedError('Takes more than one item to tell'),
  GroupKind.artist => fold(item.groupingArtist ?? ''),
  GroupKind.genre => fold(item.file.genre ?? ''),
  GroupKind.folder => item.file.folder,
};

String? _nameOf(MediaItem item, GroupKind kind) => switch (kind) {
  GroupKind.album => item.album,
  GroupKind.artist => item.groupingArtist,
  GroupKind.genre => item.file.genre,
  GroupKind.folder => switch (item.file.folder.split('/').last) {
    '' => null,
    final name => name,
  },
};

MediaGroup _toGroup(GroupKind kind, String key, List<MediaItem> members) {
  return MediaGroup(
    kind: kind,
    key: key,
    name: _nameOf(members.first, kind),
    subtitle: kind == GroupKind.folder ? key : null,
    items: switch (kind) {
      GroupKind.album => members, // see findAlbums
      GroupKind.artist => members.sorted(_byYearThenAlbum),
      GroupKind.genre => sortedByTitle(members),
      GroupKind.folder => members.sorted((a, b) => a.file.path.compareTo(b.file.path)),
    },
  );
}
