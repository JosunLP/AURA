import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A folder outside of the app. Without a [path] it cannot be reached at the moment.
typedef MusicFolder = ({String id, String name, String? path});

/// Folders somebody has added to the library, where the system asks for each one.
abstract interface class MusicFolders {
  /// As of the last time anything was called here.
  List<MusicFolder> get current;

  Future<void> refresh();

  /// Lets the user choose one.
  Future<void> add();

  /// Leaves the files alone.
  Future<void> remove(String id);
}

/// `null` where music is found without this.
final musicFoldersProvider = Provider<MusicFolders?>((ref) => null);

/// See MusicFolders.swift.
final class SystemMusicFolders implements MusicFolders {
  static const _channel = MethodChannel('app.aura/folders');

  @override
  List<MusicFolder> current = const [];

  @override
  Future<void> refresh() => _call('list');
  @override
  Future<void> add() => _call('add');
  @override
  Future<void> remove(String id) => _call('remove', id);

  Future<void> _call(String method, [String? id]) async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(method, id);
    if (rows == null) return; // Nothing was chosen.
    current = [
      for (final row in rows) (id: row['id']! as String, name: row['name']! as String, path: row['path'] as String?),
    ];
  }
}
