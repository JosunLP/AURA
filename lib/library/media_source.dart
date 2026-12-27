import 'dart:io';
import 'dart:isolate';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';

import 'folder_scanner.dart';

/// Where media comes from on this platform.
abstract interface class MediaSource {
  /// Whether [scan] can run now, without asking the user anything.
  Future<bool> hasAccess();

  /// Asks for access, only ever as a direct result of a user action.
  Future<bool> requestAccess();

  /// Complete listing. [known] files, by path, may be reused where they did not change.
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known);

  String playableUri(ScannedFile file);

  /// Encoded cover image, if there is one.
  Future<Uint8List?> artwork(ScannedFile file);

  /// Whether files are copied in through [import] instead of being found on the device.
  bool get canImport;
  Future<void> import(List<ImportFile> files);
}

typedef ImportFile = ({String name, String path});

/// The system-wide index Android maintains; needs only the audio permission.
final class MediaStoreSource implements MediaSource {
  const MediaStoreSource();

  static const _channel = MethodChannel('app.aura/media');

  @override
  bool get canImport => false;

  @override
  Future<bool> hasAccess() async => (await _channel.invokeMethod<bool>('hasAccess'))!;

  @override
  Future<bool> requestAccess() async => (await _channel.invokeMethod<bool>('requestAccess'))!;

  @override
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known) async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('scan');
    return [for (final row in rows!) _toFile(row)];
  }

  @override
  String playableUri(ScannedFile file) => file.uri;

  @override
  Future<Uint8List?> artwork(ScannedFile file) => _channel.invokeMethod<Uint8List>('artwork', file.uri);

  @override
  Future<void> import(List<ImportFile> files) => throw UnsupportedError('Android media is found automatically');

  static ScannedFile _toFile(Map<Object?, Object?> row) => ScannedFile(
    path: row['path']! as String,
    uri: row['uri']! as String,
    title: row['title']! as String,
    artist: row['artist'] as String?,
    album: row['album'] as String?,
    albumArtist: row['albumArtist'] as String?,
    genre: row['genre'] as String?,
    composer: row['composer'] as String?,
    year: row['year'] as int?,
    trackNumber: row['track'] as int?,
    discNumber: row['disc'] as int?,
    durationMs: row['duration']! as int,
    sizeBytes: row['size']! as int,
    modifiedAtMs: row['modified']! as int,
    mimeType: row['mime']! as String,
    kind: MediaKind.values.byName(row['kind']! as String),
  );
}

/// A folder the app may read freely: on iOS its own documents, which are visible in the Files app.
///
/// Files are identified relative to [root] because iOS moves the app's container on every update.
final class FolderSource implements MediaSource {
  const FolderSource(this.root, {required this.canImport});

  final Directory root;

  @override
  final bool canImport;

  @override
  Future<bool> hasAccess() => root.exists();

  @override
  Future<bool> requestAccess() => root.exists();

  @override
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known) {
    final path = root.path;
    return Isolate.run(() => scanFolder(Directory(path), known));
  }

  @override
  String playableUri(ScannedFile file) => '${root.path}/${file.path}';

  @override
  Future<Uint8List?> artwork(ScannedFile file) {
    final path = playableUri(file);
    return Isolate.run(() => readArtwork(File(path)));
  }

  @override
  Future<void> import(List<ImportFile> files) async {
    for (final file in files) {
      final target = await _freeName(file.name);
      // Copying under a temporary name first keeps an interrupted import out of the library.
      final partial = await File(file.path).copy('${target.path}.part');
      await partial.rename(target.path);
    }
  }

  Future<File> _freeName(String name) async {
    final safe = name.replaceAll(RegExp(r'[/\\\x00]'), '_').replaceFirst(RegExp(r'^\.+'), '');
    final dot = safe.lastIndexOf('.');
    final (stem, extension) = dot <= 0 ? (safe, '') : (safe.substring(0, dot), safe.substring(dot));
    for (var i = 1; ; i++) {
      final candidate = File('${root.path}/$stem${i == 1 ? '' : ' ($i)'}$extension');
      if (!await candidate.exists()) return candidate;
    }
  }
}
