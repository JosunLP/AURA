import 'dart:math';

import 'shuffle.dart';

/// One queue slot. [uid] keeps slots apart when the same track is queued twice.
typedef QueueEntry = ({int uid, int mediaId});

enum QueueRepeat { off, all, one }

/// Immutable queue. [entries] is the order of play; [_original] is the order before shuffling, which is
/// restored when shuffle is switched off. The current entry is never interrupted by any operation.
final class PlayQueue {
  const PlayQueue._(this.entries, this._original, this.index, this.shuffle, this._nextUid);

  static const empty = PlayQueue._([], [], 0, ShuffleMode.off, 0);

  factory PlayQueue.of(List<int> mediaIds, {int startIndex = 0}) {
    final entries = [for (final (i, id) in mediaIds.indexed) (uid: i, mediaId: id)];
    final index = entries.isEmpty ? 0 : startIndex.clamp(0, entries.length - 1);
    return PlayQueue._(entries, entries, index, ShuffleMode.off, entries.length);
  }

  /// Throws if [json] is not a consistent queue.
  factory PlayQueue.fromJson(Map<String, Object?> json) {
    List<QueueEntry> entries(String key) {
      final flat = (json[key]! as List).cast<int>();
      return [for (var i = 0; i + 1 < flat.length; i += 2) (uid: flat[i], mediaId: flat[i + 1])];
    }

    final order = entries('entries');
    final index = json['index']! as int;
    if (order.isNotEmpty) RangeError.checkValidIndex(index, order);
    return PlayQueue._(
      order,
      entries('original'),
      index,
      ShuffleMode.values.byName(json['shuffle']! as String),
      json['nextUid']! as int,
    );
  }

  final List<QueueEntry> entries;
  final List<QueueEntry> _original;
  final int index;
  final ShuffleMode shuffle;
  final int _nextUid;

  QueueEntry? get current => entries.elementAtOrNull(index);
  bool get isEmpty => entries.isEmpty;

  /// Index that follows the current one, or `null` at the end. Repeating one track is a matter of the caller:
  /// skipping manually has to leave it.
  int? nextIndex(QueueRepeat repeat) {
    if (index + 1 < entries.length) return index + 1;
    return repeat == QueueRepeat.all && entries.isNotEmpty ? 0 : null;
  }

  PlayQueue _copy({
    List<QueueEntry>? entries,
    List<QueueEntry>? original,
    int? index,
    ShuffleMode? shuffle,
    int? nextUid,
  }) => PlayQueue._(
    entries ?? this.entries,
    original ?? _original,
    index ?? this.index,
    shuffle ?? this.shuffle,
    nextUid ?? _nextUid,
  );

  PlayQueue withIndex(int newIndex) => newIndex >= 0 && newIndex < entries.length ? _copy(index: newIndex) : this;

  /// Keeps the current entry playing and puts [reorder]'s arrangement of all others after it. [reorder] may
  /// leave ids out.
  PlayQueue shuffled(ShuffleMode mode, List<int> Function(List<int> mediaIds) reorder) {
    final playing = current;
    if (mode == ShuffleMode.off) {
      final restored = _original.indexWhere((entry) => entry.uid == playing?.uid);
      return _copy(entries: _original, index: restored < 0 ? 0 : restored, shuffle: mode);
    }
    if (playing == null) return _copy(shuffle: mode);
    final others = [
      for (final entry in _original)
        if (entry.uid != playing.uid) entry,
    ];
    final slots = <int, List<QueueEntry>>{};
    for (final entry in others.reversed) {
      (slots[entry.mediaId] ??= []).add(entry);
    }
    final arranged = [
      for (final id in reorder([for (final entry in others) entry.mediaId]))
        if (slots[id] case final free? when free.isNotEmpty) free.removeLast(),
    ];
    return _copy(entries: [playing, ...arranged], index: 0, shuffle: mode);
  }

  PlayQueue playNext(List<int> mediaIds) => _insert(mediaIds, afterCurrent: true);

  PlayQueue append(List<int> mediaIds) => _insert(mediaIds, afterCurrent: false);

  PlayQueue _insert(List<int> mediaIds, {required bool afterCurrent}) {
    final added = [for (final (i, id) in mediaIds.indexed) (uid: _nextUid + i, mediaId: id)];
    List<QueueEntry> insertInto(List<QueueEntry> list) {
      final at = afterCurrent && list.isNotEmpty
          ? list.indexWhere((entry) => entry.uid == current?.uid) + 1
          : list.length;
      return [...list.take(at), ...added, ...list.skip(at)];
    }

    return _copy(entries: insertInto(entries), original: insertInto(_original), nextUid: _nextUid + added.length);
  }

  /// Removes an upcoming or past entry; the current one cannot be removed.
  PlayQueue remove(int uid) {
    final at = entries.indexWhere((entry) => entry.uid == uid);
    if (at < 0 || at == index) return this;
    return _copy(
      entries: [...entries]..removeAt(at),
      original: [
        for (final entry in _original)
          if (entry.uid != uid) entry,
      ],
      index: at < index ? index - 1 : index,
    );
  }

  /// Removes everything after the current entry.
  PlayQueue clearUpcoming() {
    if (index + 1 >= entries.length) return this;
    final kept = entries.sublist(0, index + 1);
    final uids = {for (final entry in kept) entry.uid};
    return _copy(
      entries: kept,
      original: [
        for (final entry in _original)
          if (uids.contains(entry.uid)) entry,
      ],
    );
  }

  /// Takes back the change that made [after] of [before], wherever playback is by now. Does nothing if the queue has
  /// been changed again since.
  PlayQueue undo({required PlayQueue before, required PlayQueue after}) {
    if (!identical(entries, after.entries)) return this;
    final at = before.entries.indexWhere((entry) => entry.uid == current?.uid);
    return at < 0 ? this : before._copy(index: at);
  }

  /// Moves an entry so that it ends up at index [to].
  PlayQueue move(int from, int to) {
    if (from == to || from < 0 || to < 0 || from >= entries.length || to >= entries.length) return this;
    final playing = current!;
    final moved = [...entries];
    moved.insert(to, moved.removeAt(from));
    return _copy(
      entries: moved,
      original: shuffle == ShuffleMode.off ? moved : _original,
      index: moved.indexWhere((entry) => entry.uid == playing.uid),
    );
  }

  /// Entries are flattened to `[uid, mediaId, uid, mediaId, …]` to keep long queues small.
  Map<String, Object?> toJson() {
    List<int> flat(List<QueueEntry> list) => [
      for (final entry in list) ...[entry.uid, entry.mediaId],
    ];
    return {
      'entries': flat(entries),
      'original': flat(_original),
      'index': index,
      'shuffle': shuffle.name,
      'nextUid': _nextUid,
    };
  }
}

/// Queue plus position, stored so playback can continue after a restart.
final class PlaybackSession {
  const PlaybackSession({required this.queue, required this.positionMs, this.repeat = QueueRepeat.off});

  factory PlaybackSession.fromJson(Map<String, Object?> json) => PlaybackSession(
    queue: PlayQueue.fromJson(json['queue']! as Map<String, Object?>),
    positionMs: json['positionMs']! as int,
    repeat: QueueRepeat.values.byName(json['repeat']! as String),
  );

  final PlayQueue queue;
  final int positionMs;
  final QueueRepeat repeat;

  Map<String, Object?> toJson() => {'queue': queue.toJson(), 'positionMs': positionMs, 'repeat': repeat.name};
}

/// [ids] with everything put back that is in [before] but not in [after], as close to its old place as possible.
List<int> restoreRemoved(List<int> ids, {required List<int> before, required List<int> after}) {
  final result = [...ids];
  var kept = 0;
  for (final (position, id) in before.indexed) {
    if (kept < after.length && after[kept] == id) {
      kept++;
    } else {
      result.insert(min(position, result.length), id);
    }
  }
  return result;
}

/// [ids] after the entry shown at [from] has been dragged to [to], where only the entries at [shown] are visible. The
/// others stay in the list.
List<int> moveShown(List<int> ids, List<int> shown, int from, int to) {
  final result = [...ids];
  final moved = result.removeAt(shown[from]);
  final others = [
    for (final position in shown)
      if (position != shown[from]) position > shown[from] ? position - 1 : position,
  ];
  result.insert(to < others.length ? others[to] : (others.lastOrNull ?? -1) + 1, moved);
  return result;
}
