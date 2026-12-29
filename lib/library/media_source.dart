import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'cue_tracks.dart';
import 'folder_scanner.dart';
import 'lyrics_loader.dart';
import 'music_folders.dart';
import 'tag_edit.dart';

/// Where media comes from on this platform.
abstract interface class MediaSource {
  /// Whether [scan] can run now, without asking the user anything.
  Future<bool> hasAccess();

  /// Asks for access, only ever as a direct result of a user action.
  Future<bool> requestAccess();

  /// The same for videos, which [scan] only lists if they may be seen.
  Future<bool> hasVideoAccess();
  Future<bool> requestVideoAccess();

  /// Complete listing. [known] files, by path, may be reused where they did not change.
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known);

  String playableUri(ScannedFile file);

  /// Encoded cover image, if there is one.
  Future<Uint8List?> artwork(ScannedFile file);

  /// Lyrics that came with the file, if there are any.
  Future<Lyrics?> lyrics(ScannedFile file);

  /// Tracks listed in a cue sheet next to the file; empty if there is none.
  Future<List<Chapter>> cueSheet(ScannedFile file);

  /// Asks for permission to change [files], where the system demands that.
  Future<bool> requestEdit(List<ScannedFile> files);

  /// Changes tags and [cover] inside the file. If this fails, the file is as it was before.
  Future<void> editTags(ScannedFile file, Map<TagKey, String> changes, {CoverChange? cover});

  /// A readable copy of the file, named like it, in [folder].
  Future<File> copyTo(ScannedFile file, Directory folder);

  /// Deletes the files themselves. The system may ask the user as well; `false` if they are still there.
  Future<bool> delete(List<ScannedFile> files);

  /// Whether the library only has what was copied in, instead of finding what is on the device.
  bool get canImport;

  /// Copies files to where the library is.
  Future<void> import(List<ImportFile> files);
}

typedef ImportFile = ({String name, String path});

/// Lets files from elsewhere, which [LocalStreams] hands out, be played like those of [_source].
final class WithStreams implements MediaSource {
  const WithStreams(this._source);

  final MediaSource _source;

  static bool _isStream(ScannedFile file) => file.isRemote || file.uri.startsWith('http://127.0.0.1:');

  @override
  String playableUri(ScannedFile file) => _isStream(file) ? file.uri : _source.playableUri(file);
  @override
  Future<Uint8List?> artwork(ScannedFile file) async => _isStream(file) ? null : await _source.artwork(file);
  @override
  Future<Lyrics?> lyrics(ScannedFile file) async => _isStream(file) ? null : await _source.lyrics(file);
  @override
  Future<List<Chapter>> cueSheet(ScannedFile file) async => _isStream(file) ? const [] : await _source.cueSheet(file);

  @override
  bool get canImport => _source.canImport;
  @override
  Future<bool> hasAccess() => _source.hasAccess();
  @override
  Future<bool> requestAccess() => _source.requestAccess();
  @override
  Future<bool> hasVideoAccess() => _source.hasVideoAccess();
  @override
  Future<bool> requestVideoAccess() => _source.requestVideoAccess();
  @override
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known) => _source.scan(known);
  @override
  Future<bool> requestEdit(List<ScannedFile> files) => _source.requestEdit(files);
  @override
  Future<void> editTags(ScannedFile file, Map<TagKey, String> changes, {CoverChange? cover}) =>
      _source.editTags(file, changes, cover: cover);
  @override
  Future<File> copyTo(ScannedFile file, Directory folder) => _source.copyTo(file, folder);
  @override
  Future<bool> delete(List<ScannedFile> files) => _source.delete(files);
  @override
  Future<void> import(List<ImportFile> files) => _source.import(files);
}

/// The system-wide index Android maintains; needs only the audio permission.
final class MediaStoreSource implements MediaSource {
  const MediaStoreSource();

  static const _channel = MethodChannel('app.aura/media');

  /// Copying a whole audiobook just to look for lyrics would take too long.
  static const _maxCopyBytes = 200 * 1024 * 1024;

  @override
  bool get canImport => false;

  @override
  Future<bool> hasAccess() async => (await _channel.invokeMethod<bool>('hasAccess'))!;

  @override
  Future<bool> requestAccess() async => (await _channel.invokeMethod<bool>('requestAccess'))!;

  @override
  Future<bool> hasVideoAccess() async => (await _channel.invokeMethod<bool>('hasVideoAccess'))!;

  @override
  Future<bool> requestVideoAccess() async => (await _channel.invokeMethod<bool>('requestVideoAccess'))!;

  @override
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known) async {
    await _finishInterruptedEdit();
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('scan');
    final files = [for (final row in rows!) _toFile(row)];
    return Isolate.run(
      () => [for (final file in files) ...withCueTracks(File(file.path), withRiffTags(File(file.path), file))],
    );
  }

  @override
  String playableUri(ScannedFile file) => file.isPassage ? passageUri(file.audioPath, file) : file.uri;

  @override
  Future<Uint8List?> artwork(ScannedFile file) async {
    final path = file.audioPath;
    final cover = await _channel.invokeMethod<Uint8List>('artwork', file.uri);
    return cover ?? (isRiff(path) ? await Isolate.run(() => readArtwork(File(path))) : null);
  }

  /// Most Android versions let the app open the file itself. Where that is refused, the tags are read from a copy.
  @override
  Future<Lyrics?> lyrics(ScannedFile file) async {
    final path = file.audioPath;
    try {
      return await Isolate.run(() => loadLyrics(File(path)));
    } on FileSystemException {
      if (file.sizeBytes > _maxCopyBytes) return null;
    }
    final folder = await (await getTemporaryDirectory()).createTemp('lyrics');
    try {
      final copy = p.join(folder.path, 'copy${p.extension(path)}');
      await _channel.invokeMethod<void>('copyOut', {'uri': file.uri, 'target': copy});
      return await Isolate.run(() => loadLyrics(File(copy)));
    } finally {
      await folder.delete(recursive: true);
    }
  }

  /// Android 11 and later may hide files that are no media from the app; those inside of tags always work.
  @override
  Future<List<Chapter>> cueSheet(ScannedFile file) {
    final path = file.audioPath;
    return Isolate.run(() => loadCueSheet(File(path))?.chapters ?? const []);
  }

  @override
  Future<void> import(List<ImportFile> files) async {
    if (!(await _channel.invokeMethod<bool>('requestAdd'))!) throw const FileSystemException('Not allowed');
    for (final file in files) {
      await _channel.invokeMethod<void>('add', {
        'path': file.path,
        'name': p.basename(file.name),
        'mime': mediaTypeOf(file.name),
      });
    }
  }

  @override
  Future<bool> requestEdit(List<ScannedFile> files) async =>
      (await _channel.invokeMethod<bool>('requestEdit', [for (final file in files) file.uri]))!;

  @override
  Future<File> copyTo(ScannedFile file, Directory folder) async {
    final copy = File(p.join(folder.path, p.basename(file.audioPath)));
    await _channel.invokeMethod<void>('copyOut', {'uri': file.uri, 'target': copy.path});
    return copy;
  }

  @override
  Future<bool> delete(List<ScannedFile> files) async =>
      (await _channel.invokeMethod<bool>('delete', [for (final file in files) file.uri]))!;

  static Future<Directory> _workFolder() async =>
      Directory(p.join((await getApplicationSupportDirectory()).path, 'tag_edit'));

  /// Android only allows overwriting in place, so the original is kept until the new content is complete.
  @override
  Future<void> editTags(ScannedFile file, Map<TagKey, String> changes, {CoverChange? cover}) async {
    await _finishInterruptedEdit();
    final folder = await _workFolder();
    // Still there if the interrupted edit could not be undone; its original must not be lost.
    if (await folder.exists()) throw const FileSystemException('An earlier edit is unfinished');
    await folder.create(recursive: true);
    final extension = p.extension(file.path);
    final original = p.join(folder.path, 'original$extension');
    final edited = p.join(folder.path, 'edited$extension');
    var untouched = true;
    try {
      await _channel.invokeMethod<void>('copyOut', {'uri': file.uri, 'target': original});
      await copyWithTagsInBackground(original, edited, changes, cover);
      await _writeJournal(folder, file, original);
      untouched = false;
      await _replace(file.uri, file.path, edited);
      untouched = true;
    } finally {
      if (untouched) {
        await _discard(folder);
      } else {
        await _finishInterruptedEdit();
      }
    }
  }

  static Future<void> _replace(String uri, String path, String content) =>
      _channel.invokeMethod<void>('replace', {'uri': uri, 'path': path, 'content': content});

  static Future<void> _writeJournal(Directory folder, ScannedFile file, String original) async {
    final journal = File(p.join(folder.path, 'journal.part'));
    await journal.writeAsString(jsonEncode({'uri': file.uri, 'path': file.path, 'original': original}), flush: true);
    await journal.rename(p.join(folder.path, 'journal'));
  }

  /// Without the journal nothing is left to be restored, so it goes first.
  static Future<void> _discard(Directory folder) async {
    final journal = File(p.join(folder.path, 'journal'));
    if (await journal.exists()) await journal.delete();
    await folder.delete(recursive: true);
  }

  /// Puts the original back if the app or the storage failed while a file was being overwritten.
  static Future<void> _finishInterruptedEdit() async {
    final folder = await _workFolder();
    if (!await folder.exists()) return;
    final journal = File(p.join(folder.path, 'journal'));
    if (await journal.exists()) {
      final entry = jsonDecode(await journal.readAsString()) as Map<String, Object?>;
      try {
        await _replace(entry['uri']! as String, entry['path']! as String, entry['original']! as String);
      } on PlatformException {
        return; // The original stays here for the next attempt.
      }
    }
    await _discard(folder);
  }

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
  const FolderSource(this.root, {required this.canImport, this._folders});

  final Directory root;

  /// Further ones. A file in there has a path like `@id/Album/Song.mp3`.
  final MusicFolders? _folders;

  @override
  final bool canImport;

  @override
  Future<bool> hasAccess() => root.exists();

  @override
  Future<bool> requestAccess() => root.exists();

  @override
  Future<bool> hasVideoAccess() async => true;

  @override
  Future<bool> requestVideoAccess() async => true;

  @override
  Future<List<ScannedFile>> scan(Map<String, ScannedFile> known) async {
    await _folders?.refresh();
    final path = root.path;
    final others = [...?_folders?.current];
    return Isolate.run(
      () => [
        ...scanFolder(Directory(path), known),
        for (final (:id, name: _, path: other) in others)
          if (other != null) ...scanFolder(Directory(other), known, prefix: '@$id/'),
      ],
    );
  }

  @override
  String playableUri(ScannedFile file) => file.isPassage ? passageUri(_pathOf(file), file) : _pathOf(file);

  /// Files opened from other apps are not below [root] and have an absolute path.
  String _pathOf(ScannedFile file) {
    final path = file.audioPath;
    for (final folder in _folders?.current ?? const <MusicFolder>[]) {
      final prefix = '@${folder.id}/';
      // One that is gone leads nowhere, which the player notices.
      if (path.startsWith(prefix)) return p.join(folder.path ?? '/', path.substring(prefix.length));
    }
    return p.join(root.path, path);
  }

  @override
  Future<Uint8List?> artwork(ScannedFile file) {
    final path = _pathOf(file);
    return Isolate.run(() => readArtwork(File(path)));
  }

  @override
  Future<Lyrics?> lyrics(ScannedFile file) {
    final path = _pathOf(file);
    return Isolate.run(() => loadLyrics(File(path)));
  }

  @override
  Future<List<Chapter>> cueSheet(ScannedFile file) {
    final path = _pathOf(file);
    return Isolate.run(() => loadCueSheet(File(path))?.chapters ?? const []);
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

  @override
  Future<bool> requestEdit(List<ScannedFile> files) async => true;

  @override
  Future<void> editTags(ScannedFile file, Map<TagKey, String> changes, {CoverChange? cover}) async {
    final path = _pathOf(file);
    // Hidden, so that a scan leaves it out; in the same folder, so that renaming replaces the file in one step.
    final edited = File(p.join(p.dirname(path), '.aura-edit${p.extension(path)}'));
    try {
      await copyWithTagsInBackground(path, edited.path, changes, cover);
      await edited.rename(path);
    } finally {
      if (await edited.exists()) await edited.delete();
    }
  }

  @override
  Future<File> copyTo(ScannedFile file, Directory folder) =>
      File(_pathOf(file)).copy(p.join(folder.path, p.basename(file.audioPath)));

  @override
  Future<bool> delete(List<ScannedFile> files) async {
    try {
      for (final file in files) {
        await File(_pathOf(file)).delete();
      }
      return true;
    } on FileSystemException {
      return false;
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
