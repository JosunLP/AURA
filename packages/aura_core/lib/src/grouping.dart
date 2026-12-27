import 'package:collection/collection.dart';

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

/// Whether [next] comes right after [item] on the same album, where the transition is part of the work.
bool followsOnAlbum(MediaItem item, MediaItem next) {
  final (track, nextTrack) = (item.file.trackNumber, next.file.trackNumber);
  return track != null &&
      nextTrack == track + 1 &&
      (item.file.discNumber ?? 1) == (next.file.discNumber ?? 1) &&
      item.album != null &&
      _keyOf(item, GroupKind.album) == _keyOf(next, GroupKind.album);
}

List<MediaItem> sortedByTitle(Iterable<MediaItem> items) {
  final keyed = [for (final item in items) (fold(item.title), item)];
  keyed.sort((a, b) {
    final title = a.$1.compareTo(b.$1);
    return title != 0 ? title : a.$2.file.path.compareTo(b.$2.file.path);
  });
  return [for (final (_, item) in keyed) item];
}

/// Groups sorted by name; the group without a name comes last.
List<MediaGroup> groupItems(Iterable<MediaItem> items, GroupKind kind) {
  final groups = [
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
  // Without an album-artist tag, tracks of one folder still belong together (samplers, features).
  GroupKind.album when item.album != null =>
    '${fold(item.album!)}\u0000${item.file.albumArtist == null ? item.file.folder : fold(item.file.albumArtist!)}',
  GroupKind.album => '',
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
  String? artists() {
    final names = {for (final item in members) ?item.groupingArtist};
    return names.isEmpty ? null : names.take(3).join(', ');
  }

  return MediaGroup(
    kind: kind,
    key: key,
    name: _nameOf(members.first, kind),
    subtitle: switch (kind) {
      GroupKind.album => artists(),
      GroupKind.folder => key,
      _ => null,
    },
    items: switch (kind) {
      GroupKind.album => members.sorted(_byAlbumOrder),
      GroupKind.artist => members.sorted(_byYearThenAlbum),
      GroupKind.genre => sortedByTitle(members),
      GroupKind.folder => members.sorted((a, b) => a.file.path.compareTo(b.file.path)),
    },
  );
}
