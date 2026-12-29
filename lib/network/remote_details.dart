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

  /// `null` if nothing can be found out. Each file is only asked once while it is among the latest.
  Future<RemoteDetails?> of(ScannedFile file) {
    final known = _known.remove(file.path);
    if (known != null) return _known[file.path] = known;
    final details = _load(file).catchError((Object _) {
      _known.remove(file.path);
      return null;
    });
    _known[file.path] = details;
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
      final place = file.path.substring(ScannedFile.remotePrefix.length);
      final slash = place.indexOf('/');
      final folder = await _ref.read(remoteFolderProvider(place.substring(0, slash)).future);
      return await readRemoteDetails(folder, place.substring(slash + 1), file);
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeAt(0).complete();
      }
    }
  }
}

/// Puts what the tags say next to the song that plays, and the one after it. Begins with the first file from a server.
final remoteTagsProvider = Provider<void>((ref) {
  Future<void> tell(MediaItem? item) async {
    if (item == null || !item.file.isRemote) return;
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

/// Reads the parts of the file at [path] that hold tags, and lets [describeRemoteFile] make sense of them.
Future<RemoteDetails?> readRemoteDetails(RemoteFolder folder, String path, ScannedFile file) async {
  final size = file.sizeBytes;
  if (size < 16) return null;
  final excerpt = await _excerpt(_Parts(size, (start, end) => folder.read(path, start, end)));
  if (excerpt == null) return null;
  final temporary = await (await getTemporaryDirectory()).createTemp('tags');
  try {
    final copy = File(p.join(temporary.path, 'file${p.extension(path).toLowerCase()}'));
    await copy.writeAsBytes(excerpt);
    return await _describe(copy, file);
  } finally {
    await temporary.delete(recursive: true);
  }
}

/// On its own, as an isolate gets everything the function around it knows, and connections cannot be sent.
Future<RemoteDetails> _describe(File copy, ScannedFile file) =>
    Isolate.run(() => (file: describeRemoteFile(copy, file), cover: readArtwork(copy)));

/// A file of its own, with the tags of the original but next to no music. `null` if there are none, or if they are
/// longer than is reasonable, as half of them would be misleading.
Future<Uint8List?> _excerpt(_Parts parts) async {
  final begin = await parts.get(0, 128 * 1024);
  bool starts(String text, [int at = 0]) =>
      begin.length >= at + text.length && String.fromCharCodes(begin, at, at + text.length) == text;
  if (starts('ID3')) {
    final length = [for (var i = 6; i < 10; i++) begin[i] & 0x7F].fold(0, (sum, byte) => sum << 7 | byte);
    return length > _most ? null : await parts.get(0, 10 + length + 16 * 1024);
  }
  if (starts('fLaC')) return _flac(parts);
  if (starts('ftyp', 4)) return _mp4(parts);
  if (starts('OggS')) return _ogg(parts);
  if (starts('RIFF') || starts('FORM')) return _riff(parts, starts('RIFF') ? Endian.little : Endian.big);
  if (begin[0] != 0xFF || begin[1] & 0xE0 != 0xE0) return null;
  // MP3 with old tags, which are at the end.
  return _joined([await parts.get(0, 16 * 1024), await parts.get(parts.size - 64 * 1024, parts.size)]);
}

const _most = 8 * 1024 * 1024;

Uint8List _joined(List<Uint8List> pieces) {
  final builder = BytesBuilder();
  pieces.forEach(builder.add);
  return builder.takeBytes();
}

Future<Uint8List?> _flac(_Parts parts) async {
  var at = 4;
  for (var last = false; !last;) {
    final header = await parts.get(at, at + 4);
    if (header.length < 4) return null;
    last = header[0] & 0x80 != 0;
    at += 4 + (header[1] << 16 | header[2] << 8 | header[3]);
    if (at > _most) return null;
  }
  return parts.get(0, at);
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
  // Without a page that says it is the last, the end would be searched for in vain. This one is empty.
  final last = Uint8List(27)..setAll(0, 'OggS'.codeUnits);
  last[5] = 4;
  return _joined([await parts.get(0, at), last]);
}

/// WAV and AIFF.
Future<Uint8List?> _riff(_Parts parts, Endian endian) async {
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
      pieces.add(Uint8List(8)..setAll(0, name.codeUnits));
    }
    at += whole;
  }
  final result = _joined(pieces);
  ByteData.sublistView(result).setUint32(4, result.length - 8, endian);
  return result;
}

/// The parts of a file that have been fetched so far.
final class _Parts {
  _Parts(this.size, this._read);

  static const _least = 64 * 1024;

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
    final wanted = (end - start < _least ? start + _least : end).clamp(0, size);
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
