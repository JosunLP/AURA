/// Case- and accent-insensitive text comparison. Dart has no built-in Unicode normalizer.
library;

final Map<int, String> _folds = {
  for (final MapEntry(:key, :value) in const {
    'a': 'àáâãäåāăąǎ', 'c': 'çćĉċč', 'd': 'ďđð', 'e': 'èéêëēĕėęě', 'g': 'ĝğġģ', 'h': 'ĥħ', //
    'i': 'ìíîïĩīĭįıǐ', 'j': 'ĵ', 'k': 'ķ', 'l': 'ĺļľŀł', 'n': 'ñńņňŉ', 'o': 'òóôõöøōŏőǒ',
    'r': 'ŕŗř', 's': 'śŝşšș', 't': 'ţťŧț', 'u': 'ùúûüũūŭůűųǔ', 'w': 'ŵ', 'y': 'ýÿŷ', 'z': 'źżž',
    'ss': 'ß', 'ae': 'æ', 'oe': 'œ', 'th': 'þ',
  }.entries)
    for (final char in value.codeUnits) char: key,
};

final Map<int, String> _umlauts = {
  for (final MapEntry(:key, :value) in const {'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'ø': 'oe', 'å': 'aa'}.entries)
    key.codeUnitAt(0): value,
};

final _nonAscii = RegExp('[^\u0000-\u007F]');
final _ignorable = RegExp("[\u0300-\u036F'’`]");
final _separator = RegExp(r'[\s_]+');
final _punctuation = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

String fold(String text) => _fold(_lower(text), const {});

/// Folded words of [text], each with its spelling variants: "Müller" yields `{muller, mueller}`.
/// [withJoined] adds "acdc" to the words of "AC/DC".
List<Set<String>> foldedWords(String text, {bool withJoined = false}) {
  final result = <Set<String>>[];
  for (final chunk in _lower(text).split(_separator)) {
    final parts = chunk.split(_punctuation).where((part) => part.isNotEmpty).toList();
    result.addAll(parts.map(_variants));
    if (withJoined && parts.length > 1) result.add(_variants(parts.join()));
  }
  return result;
}

Set<String> _variants(String word) =>
    word.contains(_nonAscii) ? {_fold(word, const {}), _fold(word, _umlauts)} : {word};

/// Lowercase, with decomposed umlauts composed, other combining marks and apostrophes dropped.
String _lower(String text) => text
    .toLowerCase()
    .replaceAll('a\u0308', 'ä')
    .replaceAll('o\u0308', 'ö')
    .replaceAll('u\u0308', 'ü')
    .replaceAll(_ignorable, '');

String _fold(String lower, Map<int, String> overrides) {
  if (!lower.contains(_nonAscii)) return lower;
  final buffer = StringBuffer();
  for (final char in lower.codeUnits) {
    final replacement = overrides[char] ?? _folds[char];
    replacement == null ? buffer.writeCharCode(char) : buffer.write(replacement);
  }
  return buffer.toString();
}
