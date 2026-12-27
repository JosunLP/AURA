import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

import 'media.dart';
import 'text_folding.dart';

/// Immutable in-memory inverted index. All query words must match (in any field); typos are only
/// considered for words that match nothing literally, so exact results are never diluted.
///
/// Building takes a moment for large libraries; do it in a background isolate.
final class SearchIndex {
  SearchIndex(this._items) : _titles = [for (final item in _items) fold(item.title)] {
    final building = <String, List<int>>{};
    void add(int index, String? text, int weight) {
      if (text == null || text.isEmpty) return;
      for (final variants in foldedWords(text, withJoined: true)) {
        for (final word in variants) {
          (building[word] ??= []).add(index * _weightRange + weight);
        }
      }
    }

    for (final (index, item) in _items.indexed) {
      final file = item.file;
      add(index, file.title, 10);
      add(index, file.artist, 8);
      if (file.albumArtist != file.artist) add(index, file.albumArtist, 7);
      add(index, file.album, 6);
      add(index, file.composer, 4);
      add(index, file.genre, 3);
      add(index, file.year?.toString(), 3);
      add(index, file.path, 1);
    }
    _vocabulary = building.keys.toList()..sort();
    _postings = [for (final word in _vocabulary) Uint32List.fromList(building[word]!)];
  }

  static const _weightRange = 16;

  final List<MediaItem> _items;
  final List<String> _titles;
  late final List<String> _vocabulary;

  /// Per word: item index and field weight packed as `index * _weightRange + weight`.
  late final List<Uint32List> _postings;

  /// Ids of matching items, best first.
  List<int> search(String query, {int limit = 200}) {
    final words = foldedWords(query);
    if (words.isEmpty || _items.isEmpty) return const [];

    Uint16List? total;
    for (final variants in words) {
      final scores = _scoreWord(variants);
      if (total != null) {
        for (var i = 0; i < scores.length; i++) {
          scores[i] = scores[i] == 0 || total[i] == 0 ? 0 : scores[i] + total[i];
        }
      }
      total = scores;
    }

    final foldedQuery = fold(query.trim());
    final scores = total!;
    final hits = <int>[];
    for (var i = 0; i < scores.length; i++) {
      if (scores[i] == 0) continue;
      if (_titles[i] == foldedQuery) {
        scores[i] += 200;
      } else if (_titles[i].startsWith(foldedQuery)) {
        scores[i] += 50;
      }
      hits.add(i);
    }
    hits.sort((a, b) {
      final score = scores[b].compareTo(scores[a]);
      if (score != 0) return score;
      final title = _titles[a].compareTo(_titles[b]);
      return title != 0 ? title : a.compareTo(b);
    });
    return [for (final i in hits.take(limit)) _items[i].id];
  }

  Uint16List _scoreWord(Set<String> variants) {
    final scores = Uint16List(_items.length);
    var matched = false;
    for (final word in variants) {
      for (var i = lowerBound(_vocabulary, word); i < _vocabulary.length && _vocabulary[i].startsWith(word); i++) {
        _collect(i, _vocabulary[i].length == word.length ? 6 : 3, scores);
        matched = true;
      }
    }
    if (matched) return scores;
    for (final word in variants) {
      if (word.length < 4) continue;
      final allowed = word.length < 8 ? 1 : 2;
      for (var i = 0; i < _vocabulary.length; i++) {
        if (isSimilar(word, _vocabulary[i], allowed)) _collect(i, 1, scores);
      }
    }
    return scores;
  }

  void _collect(int wordIndex, int quality, Uint16List scores) {
    for (final posting in _postings[wordIndex]) {
      final item = posting ~/ _weightRange;
      scores[item] = max(scores[item], posting % _weightRange * quality);
    }
  }
}

/// Whether [typed] is within [allowed] edits (including swapped neighbours) of [word].
@visibleForTesting
bool isSimilar(String typed, String word, int allowed) {
  if ((typed.length - word.length).abs() > allowed) return false;
  var beforePrevious = Uint8List(word.length + 1);
  var previous = Uint8List(word.length + 1);
  var current = Uint8List(word.length + 1);
  for (var j = 0; j <= word.length; j++) {
    previous[j] = j;
  }
  for (var i = 1; i <= typed.length; i++) {
    current[0] = i;
    var best = i;
    final char = typed.codeUnitAt(i - 1);
    for (var j = 1; j <= word.length; j++) {
      final other = word.codeUnitAt(j - 1);
      var value = min(min(previous[j], current[j - 1]) + 1, previous[j - 1] + (char == other ? 0 : 1));
      if (i > 1 && j > 1 && char == word.codeUnitAt(j - 2) && typed.codeUnitAt(i - 2) == other) {
        value = min(value, beforePrevious[j - 2] + 1);
      }
      current[j] = value;
      best = min(best, value);
    }
    if (best > allowed) return false;
    (beforePrevious, previous, current) = (previous, current, beforePrevious);
  }
  return previous[word.length] <= allowed;
}
