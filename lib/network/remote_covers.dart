import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'remote_details.dart';
import 'remote_folder.dart';

final remoteCoversProvider = Provider<RemoteCovers>(RemoteCovers.new);

/// Covers of songs in the library that lie on a server, kept on this device so that lists need not fetch them again.
/// The songs of an album in one folder share theirs.
final class RemoteCovers {
  RemoteCovers(this._ref);

  static const _mostBytes = 150 * 1024 * 1024;

  final Ref _ref;
  Future<Directory>? _folder;

  /// Throws if the server cannot be asked right now.
  Future<Uint8List?> of(ScannedFile file) async {
    final folder = await _opened();
    final (own, shared) = _names(folder, file);
    for (final kept in [?shared, own]) {
      try {
        final bytes = await kept.readAsBytes();
        return bytes.isEmpty ? null : bytes;
      } on FileSystemException {
        continue;
      }
    }
    final cover = (await _ref.read(remoteDetailsProvider).load(file))?.cover;
    // That there is none is only known of this one song.
    final target = cover == null ? own : shared ?? own;
    try {
      final partial = File('${target.path}.${identityHashCode(file)}');
      await partial.writeAsBytes(cover ?? const []);
      await partial.rename(target.path);
    } on FileSystemException {
      // It is fetched again next time.
    }
    return cover;
  }

  /// The [file] has changed, and its cover may have, too.
  Future<void> forget(ScannedFile file) async {
    final (own, shared) = _names(await _opened(), file);
    try {
      for (final kept in [own, ?shared]) {
        if (await kept.exists()) await kept.delete();
      }
    } on PathNotFoundException {
      // Another song of the album was faster.
    } on FileSystemException catch (error) {
      throw RemoteException(RemoteProblem.storage, '$error');
    }
  }

  static (File own, File? shared) _names(Directory folder, ScannedFile file) {
    File named(String key) => File(p.join(folder.path, '${sha1.convert(utf8.encode(key))}'));
    final album = file.album;
    return (named(file.path), album == null ? null : named('${file.folder}\u0000$album'));
  }

  Future<Directory> _opened() async {
    try {
      return await (_folder ??= _open());
    } on FileSystemException catch (error) {
      // There may be room again later.
      _folder = null;
      throw RemoteException(RemoteProblem.storage, '$error');
    }
  }

  static Future<Directory> _open() async {
    final folder = Directory(p.join((await getApplicationCacheDirectory()).path, 'covers'));
    await folder.create(recursive: true);
    final files = [
      await for (final entry in folder.list())
        if (entry is File) (file: entry, stat: await entry.stat()),
    ]..sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
    var bytes = 0;
    for (final (:file, :stat) in files) {
      bytes += stat.size;
      if (bytes > _mostBytes) await file.delete();
    }
    return folder;
  }
}
