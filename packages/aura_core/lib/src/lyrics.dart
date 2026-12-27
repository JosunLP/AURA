import 'dart:convert';
import 'dart:typed_data';

/// [start] is `null` in lyrics without timing. An empty [text] is a pause.
typedef LyricLine = ({Duration? start, String text});

final class Lyrics {
  const Lyrics(this.lines, {required this.synced});

  final List<LyricLine> lines;

  /// Whether every line has a start; the lines are then in order.
  final bool synced;

  /// The line sung at [position], or -1 before the first one and in lyrics without timing.
  int lineAt(Duration position) => synced ? lines.lastIndexWhere((line) => line.start! <= position) : -1;
}

/// More than any song has; longer texts are cut off to keep the page responsive.
const _maxLines = 2000;
const _maxLineLength = 1000;

final _timedLine = RegExp(r'^\s*((?:\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]\s*)+)(.*)$');
final _timestamp = RegExp(r'\[(\d+):(\d+)(?:[.:](\d+))?\]');
final _wordTimestamp = RegExp(r'<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>');
final _infoLine = RegExp(r'^\s*\[[a-zA-Z#]+:.*\]\s*$');
final _offset = RegExp(r'^\s*\[offset:\s*([+-]?\d{1,7})\s*\]', caseSensitive: false, multiLine: true);

/// Reads plain text or the LRC format, whichever it is. `null` if there is no text in it.
Lyrics? parseLyrics(String source) {
  final rows = const LineSplitter().convert(source);
  final timed = <LyricLine>[];
  final offset = Duration(milliseconds: int.parse(_offset.firstMatch(source)?.group(1) ?? '0'));
  for (final row in rows) {
    final match = _timedLine.firstMatch(row);
    if (match == null) continue;
    final text = match.group(2)!.replaceAll(_wordTimestamp, '');
    // A repeated line lists all of its times.
    for (final time in _timestamp.allMatches(match.group(1)!)) {
      final fraction = (time.group(3) ?? '').padRight(3, '0');
      final start = Duration(
        minutes: int.parse(time.group(1)!),
        seconds: int.parse(time.group(2)!),
        milliseconds: int.parse(fraction),
      );
      timed.add((start: start - offset, text: text)); // a positive offset shows lyrics sooner
    }
  }
  return timed.isNotEmpty
      ? syncedLyrics(timed)
      : _toLyrics([
          for (final row in rows)
            if (!_infoLine.hasMatch(row)) (start: null, text: row),
        ], synced: false);
}

Lyrics? syncedLyrics(List<LyricLine> lines) {
  final order = [for (final (index, line) in lines.indexed) (index, line)]
    ..sort((a, b) {
      final time = a.$2.start!.compareTo(b.$2.start!);
      return time != 0 ? time : a.$1 - b.$1; // translations share the time of their line
    });
  return _toLyrics([for (final (_, line) in order) line], synced: true);
}

Lyrics? _toLyrics(List<LyricLine> lines, {required bool synced}) {
  final clean = [for (final line in lines.take(_maxLines)) (start: line.start, text: _clean(line.text))];
  if (!synced) {
    while (clean.isNotEmpty && clean.first.text.isEmpty) {
      clean.removeAt(0);
    }
    while (clean.isNotEmpty && clean.last.text.isEmpty) {
      clean.removeLast();
    }
  }
  return clean.any((line) => line.text.isNotEmpty) ? Lyrics(clean, synced: synced) : null;
}

String _clean(String text) {
  final clean = text.replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ').trim();
  return clean.length > _maxLineLength ? clean.substring(0, _maxLineLength) : clean;
}

/// Text files rarely say how they are encoded.
String decodeText(Uint8List bytes) {
  if (bytes.length >= 2 && (bytes[0] == 0xFF && bytes[1] == 0xFE || bytes[0] == 0xFE && bytes[1] == 0xFF)) {
    return decodeUtf16(bytes);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

/// Little endian, unless a byte order mark or [bigEndian] says otherwise.
String decodeUtf16(Uint8List bytes, {bool bigEndian = false}) {
  var start = 0;
  if (bytes.length >= 2) {
    final mark = bytes[0] << 8 | bytes[1];
    if (mark == 0xFFFE || mark == 0xFEFF) {
      bigEndian = mark == 0xFEFF;
      start = 2;
    }
  }
  return String.fromCharCodes([
    for (var i = start; i + 1 < bytes.length; i += 2)
      bigEndian ? bytes[i] << 8 | bytes[i + 1] : bytes[i + 1] << 8 | bytes[i],
  ]);
}
