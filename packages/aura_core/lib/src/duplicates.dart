import 'package:collection/collection.dart';

import 'media.dart';
import 'text_folding.dart';

/// How far copies of one recording differ in length, depending on format and encoder.
const _tolerance = Duration(seconds: 2);

/// Files that probably hold the same recording: same title, same artist, same length. Sorted by title; within a group
/// the best quality comes first. Files without an artist are left out, as "Track 1" says nothing, and so are those on
/// a server, which take no space here.
List<List<MediaItem>> findDuplicates(Iterable<MediaItem> items) {
  final candidates = items
      .where((item) => item.artist != null && item.file.durationMs > 0 && !item.file.isRemote)
      .groupListsBy((item) => (item.file.kind, fold(item.title), fold(item.artist!)));
  final groups = [
    for (final candidate in candidates.values)
      if (candidate.length > 1)
        for (final group
            in candidate
                .sortedBy<num>((item) => item.file.durationMs)
                .splitBetween((a, b) => b.file.durationMs - a.file.durationMs > _tolerance.inMilliseconds))
          if (group.length > 1) group.sorted(_byQuality),
  ];
  return groups.sortedBy((group) => fold(group.first.title));
}

int _byQuality(MediaItem a, MediaItem b) {
  if (a.isLossless != b.isLossless) return a.isLossless ? -1 : 1;
  final size = b.file.sizeBytes.compareTo(a.file.sizeBytes);
  return size != 0 ? size : a.file.path.compareTo(b.file.path);
}
