import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../library/folder_scanner.dart';
import '../playback/playback_controller.dart';
import '../providers.dart';
import 'remote_folder.dart';
import 'servers.dart';

/// What a file says about itself, and its cover.
typedef RemoteDetails = ({ScannedFile file, Uint8List? cover});

final remoteDetailsProvider = Provider<RemoteDetailsLoader>(RemoteDetailsLoader.new);

/// Finds out what is in the tags of files on a server without fetching the files as a whole.
final class RemoteDetailsLoader {
  RemoteDetailsLoader(this._ref);

  static const _kept = 12;
  static const _atOnce = 2;

  final Ref _ref;
  final _known = <String, Future<RemoteDetails?>>{};
  final _waiting = <Completer<void>>[];
  int _running = 0;

  /// `null` if nothing can be found out.
  Future<RemoteDetails?> of(ScannedFile file) => load(file).then((details) => details, onError: (Object _) => null);

  /// Like [of], but throws if the server is the reason. Each file is only asked once while it is among the latest.
  Future<RemoteDetails?> load(ScannedFile file) {
    final key = '${file.path} ${file.sizeBytes} ${file.modifiedAtMs}';
    final known = _known.remove(key);
    if (known != null) return _known[key] = known;
    final details = _known[key] = _load(file);
    details.then<void>(
      (_) {},
      onError: (Object _) {
        _known.remove(key);
      },
    );
    if (_known.length > _kept) _known.remove(_known.keys.first);
    return details;
  }

  Future<RemoteDetails?> _load(ScannedFile file) async {
    if (file.kind == MediaKind.video) return null;
    if (_running == _atOnce) {
      // Whoever is done passes the place on.
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      final (server, path) = remotePlaceOf(file);
      return await readRemoteDetails(await _ref.read(remoteFolderProvider(server).future), path, file);
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        // Whoever scrolls on wants to see what was asked for last.
        _waiting.removeLast().complete();
      }
    }
  }
}

/// Puts what the tags say next to the song that plays, and the one after it. Begins with the first file from a server.
final remoteTagsProvider = Provider<void>((ref) {
  Future<void> tell(MediaItem? item) async {
    if (item == null || !item.isGuest || !item.file.isRemote) return;
    final details = await ref.read(remoteDetailsProvider).of(item.file);
    if (details != null && ref.mounted) ref.read(guestProvider.notifier).describe(item.id, details.file);
  }

  ref.listen(
    playbackProvider.select(
      (state) => (state.currentId, state.queue.entries.elementAtOrNull(state.queue.index + 1)?.mediaId),
    ),
    (_, ids) async {
      final library = ref.read(libraryProvider);
      final (current, next) = ids;
      await tell(current == null ? null : library[current]);
      if (ref.mounted) await tell(next == null ? null : library[next]);
    },
    fireImmediately: true,
  );
});

/// Reads the parts of the file at [path] that hold tags, and lets [describeRemoteFile] make sense of them. Without the
/// cover, that is much less.
Future<RemoteDetails?> readRemoteDetails(
  RemoteFolder folder,
  String path,
  ScannedFile file, {
  bool withCover = true,
}) async {
  final size = file.sizeBytes;
  if (size < 16) return null;
  final parts = _Parts(size, (start, end) => folder.read(path, start, end), least: withCover ? 64 * 1024 : 16 * 1024);
  final excerpt = await _excerpt(parts, withCover: withCover);
  if (excerpt == null) return null;
  Directory? temporary;
  try {
    final File copy;
    try {
      temporary = await (await getTemporaryDirectory()).createTemp('tags');
      copy = File(p.join(temporary.path, 'file${p.extension(path).toLowerCase()}'));
      await copy.writeAsBytes(excerpt.bytes);
    } on FileSystemException catch (error) {
      // This says nothing about the file on the server.
      throw RemoteException(RemoteProblem.storage, '$error');
    }
    return await _describe(copy, file, excerpt.left);
  } finally {
    try {
      await temporary?.delete(recursive: true);
    } on FileSystemException {
      // What is left there does not change what is known, or what went wrong.
    }
  }
}

/// On its own, as an isolate gets everything the function around it knows, and connections cannot be sent.
Future<RemoteDetails> _describe(File copy, ScannedFile file, int left) =>
    Isolate.run(() => (file: describeRemoteFile(copy, file, left: left), cover: readArtwork(copy)));

/// Parts of a file that make one of their own, and how many bytes of music were [left] out.
typedef _Excerpt = ({Uint8List bytes, int left});

/// A file of its own, with the tags of the original but next to no music. `null` if there are none, or if they are
/// longer than is reasonable, as half of them would be misleading.
Future<_Excerpt?> _excerpt(_Parts parts, {required bool withCover}) async {
  final begin = await parts.get(0, withCover ? 128 * 1024 : 16 * 1024);
  _Excerpt? whole(Uint8List? bytes) => bytes == null ? null : (bytes: bytes, left: 0);
  bool starts(String text, [int at = 0]) =>
      begin.length >= at + text.length && String.fromCharCodes(begin, at, at + text.length) == text;
  if (starts('ID3')) {
    final length = [for (var i = 6; i < 10; i++) begin[i] & 0x7F].fold(0, (sum, byte) => sum << 7 | byte);
    if (length > _most) return null;
    final end = (10 + length).clamp(10, parts.size);
    final music = (end + 16 * 1024).clamp(end, parts.size);
    final tag = withCover ? null : await _smallId3(parts, end);
    return (
      bytes: tag == null ? await parts.get(0, music) : _joined([tag, await parts.get(end, music)]),
      left: parts.size - music,
    );
  }
  if (starts('fLaC')) return whole(await _flac(parts, withCover: withCover));
  if (starts('ftyp', 4)) return whole(await _mp4(parts));
  if (starts('OggS')) return whole(await _ogg(parts));
  if (starts('RIFF') || starts('FORM')) return _riff(parts, starts('RIFF') ? Endian.little : Endian.big);
  if (begin[0] != 0xFF || begin[1] & 0xE0 != 0xE0) return null;
  // MP3 with old tags, which are at the end.
  final end = (parts.size - parts.least).clamp(0, parts.size);
  final head = end.clamp(0, 16 * 1024);
  return (bytes: _joined([await parts.get(0, head), await parts.get(end, parts.size)]), left: end - head);
}

/// The ID3 tag before [end] without what is large in there. `null` if it is not of the usual kind.
Future<Uint8List?> _smallId3(_Parts parts, int end) async {
  final header = await parts.get(0, 10);
  final version = header[3];
  if (version != 3 && version != 4 || header[5] != 0) return null;
  final frames = <Uint8List>[];
  for (var at = 10; at + 10 <= end;) {
    final frame = await parts.get(at, at + 10);
    if (frame[0] == 0) break; // Only padding is left.
    if (!RegExp(r'^[A-Z][A-Z0-9]{3}$').hasMatch(String.fromCharCodes(frame, 0, 4))) return null;
    final bits = version == 4 ? 7 : 8;
    final length = frame.sublist(4, 8).fold(0, (sum, byte) => sum << bits | byte);
    if (at + 10 + length > end) return null;
    if (length <= 4096) frames.add(await parts.get(at, at + 10 + length));
    at += 10 + length;
  }
  final body = _joined(frames);
  return _joined([
    Uint8List.fromList([
      ...header.sublist(0, 6),
      for (final shift in [21, 14, 7, 0]) body.length >> shift & 0x7F,
    ]),
    body,
  ]);
}

const _most = 8 * 1024 * 1024;

Uint8List _joined(List<Uint8List> pieces) {
  final builder = BytesBuilder();
  pieces.forEach(builder.add);
  return builder.takeBytes();
}

Future<Uint8List?> _flac(_Parts parts, {required bool withCover}) async {
  final pieces = [await parts.get(0, 4)];
  var at = 4;
  for (var last = false; !last;) {
    final header = await parts.get(at, at + 4);
    if (header.length < 4) return null;
    last = header[0] & 0x80 != 0;
    final length = 4 + (header[1] << 16 | header[2] << 8 | header[3]);
    final kind = header[0] & 0x7F;
    if (kind == 0 || kind == 4 || (kind == 6 && withCover)) {
      if (length > _most) return null;
      pieces.add(Uint8List.fromList(await parts.get(at, at + length))..[0] = kind);
    }
    at += length;
  }
  if (pieces.length == 1) return null;
  pieces.last[0] |= 0x80;
  return _joined(pieces);
}

Future<Uint8List?> _mp4(_Parts parts) async {
  // The table of contents is often at the end, after all of the music.
  Uint8List? type;
  for (var at = 0, boxes = 0; at + 8 <= parts.size && boxes < 64; boxes++) {
    final header = await parts.get(at, at + 16);
    final fields = ByteData.sublistView(header);
    var length = fields.getUint32(0);
    if (length == 1 && header.length == 16) length = fields.getUint32(8) * 0x100000000 + fields.getUint32(12);
    if (length < 8) return null;
    final name = String.fromCharCodes(header, 4, 8);
    if (name == 'ftyp' || name == 'moov') {
      if (length > _most) return null;
      final box = await parts.get(at, at + length);
      if (name == 'moov') return type == null ? null : _joined([type, box]);
      type = box;
    }
    at += length;
  }
  return null;
}

Future<Uint8List?> _ogg(_Parts parts) async {
  // The tags are the second packet. With a cover, it goes on over many pages.
  var at = 0;
  for (var packets = 0; packets < 2;) {
    final header = await parts.get(at, at + 27 + 255);
    if (header.length < 27 || String.fromCharCodes(header, 0, 4) != 'OggS') return null;
    final lengths = header.sublist(27, (27 + header[26]).clamp(27, header.length));
    packets += lengths.where((length) => length < 255).length;
    at += 27 + lengths.length + lengths.fold(0, (sum, length) => sum + length);
    if (at > _most) return null;
  }
  // The end would be searched for in vain without a page that says it is the last. This one is empty, and only tells
  // where the real one ends, from which follows how long all of it is.
  final last = Uint8List(27)..setAll(0, 'OggS'.codeUnits);
  last[5] = 4;
  // No page is longer than this.
  final end = await parts.get(parts.size - 64 * 1024, parts.size);
  for (var i = end.length - 27; i >= 0; i--) {
    if (end[i] == 0x4F && String.fromCharCodes(end, i, i + 4) == 'OggS') {
      last.setRange(6, 14, end, i + 6);
      break;
    }
  }
  return _joined([await parts.get(0, at), last]);
}

/// WAV and AIFF.
Future<_Excerpt?> _riff(_Parts parts, Endian endian) async {
  var left = 0;
  final pieces = [await parts.get(0, 12)];
  for (var at = 12, chunks = 0; at + 8 <= parts.size && chunks < 64; chunks++) {
    final header = await parts.get(at, at + 8);
    final length = ByteData.sublistView(header).getUint32(4, endian);
    final whole = 8 + length + length % 2;
    final name = String.fromCharCodes(header, 0, 4);
    if (name != 'data' && name != 'SSND') {
      if (length > _most) return null;
      pieces.add(await parts.get(at, at + whole));
    } else {
      // Has to be there, but may be empty.
      left = length.clamp(0, parts.size - at - 8);
      pieces.add(Uint8List(8)..setAll(0, name.codeUnits));
    }
    at += whole;
  }
  final result = _joined(pieces);
  ByteData.sublistView(result).setUint32(4, result.length - 8, endian);
  // AIFF says how long it is.
  return (bytes: result, left: endian == Endian.little ? left : 0);
}

/// The parts of a file that have been fetched so far.
final class _Parts {
  _Parts(this.size, this._read, {required this.least});

  /// No less is fetched at once.
  final int least;

  final int size;
  final Stream<List<int>> Function(int start, int end) _read;
  final _all = <(int start, Uint8List bytes)>[];

  /// Fewer bytes if the file ends before.
  Future<Uint8List> get(int from, int to) async {
    final start = from.clamp(0, size);
    final end = to.clamp(start, size);
    for (final (at, bytes) in _all) {
      if (at <= start && end <= at + bytes.length) return Uint8List.sublistView(bytes, start - at, end - at);
    }
    // What was fetched from the same place is not fetched again.
    final index = _all.indexWhere((part) => part.$1 <= start && start <= part.$1 + part.$2.length);
    final begin = index < 0 ? start : _all[index].$1;
    final builder = BytesBuilder(copy: false);
    if (index >= 0) builder.add(_all[index].$2);
    final wanted = (end - start < least ? start + least : end).clamp(0, size);
    await for (final bytes in _read(begin + builder.length, wanted)) {
      builder.add(bytes);
    }
    final part = (begin, builder.takeBytes());
    if (part.$1 + part.$2.length < end) throw const RemoteException(RemoteProblem.unexpected, 'incomplete');
    if (index < 0) {
      _all.add(part);
    } else {
      _all[index] = part;
    }
    return Uint8List.sublistView(part.$2, start - begin, end - begin);
  }
}
