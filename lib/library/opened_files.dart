import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../playback/playback_controller.dart';
import '../providers.dart';
import 'folder_scanner.dart';

/// A file another app asked to play. [file] describes it as far as the sender allows. [libraryUri] and
/// [libraryPath] are what the library would call it, if that is known; they serve to recognise it, never to open it.
typedef OpenedFile = ({ScannedFile file, String? libraryUri, String? libraryPath});

/// Replaced where the system can hand over files.
final openedFilesProvider = Provider<Stream<OpenedFile>>((ref) => const Stream.empty());

/// Plays [opened] from the library, where it has a history, or else as a guest that leaves no trace.
Future<void> playOpened(WidgetRef ref, OpenedFile opened) async {
  final guest = ref.read(guestProvider.notifier);
  final player = ref.read(playbackProvider.notifier);
  final items = await ref.read(itemsProvider.future);
  final known = [
    for (final item in items)
      if (item.file.uri == opened.libraryUri || item.file.audioPath == opened.libraryPath) item,
  ]..sort((a, b) => (a.file.startMs ?? 0).compareTo(b.file.startMs ?? 0));
  await player.playItems(known.isEmpty ? guest.welcome([opened.file]) : known);
}

/// Files passed to the Android activity, including the one the app was started with.
Stream<OpenedFile> androidOpenedFiles() {
  return _openedFiles((row) async {
    final name = row['name'] as String? ?? '';
    final dot = name.lastIndexOf('.');
    final mime = row['mime'] as String? ?? mediaTypeOf(name) ?? '';
    return (
      file: ScannedFile(
        path: name,
        uri: row['uri']! as String,
        title: row['title'] as String? ?? (dot > 0 ? name.substring(0, dot) : name),
        artist: row['artist'] as String?,
        album: row['album'] as String?,
        durationMs: row['duration'] as int? ?? 0,
        mimeType: mime,
        kind: mime.startsWith('video/') ? MediaKind.video : MediaKind.music,
      ),
      libraryUri: row['libraryUri'] as String?,
      libraryPath: row['libraryPath'] as String?,
    );
  });
}

/// Files passed to the iOS app, including the one it was started with. [library] is the folder of the music.
Stream<OpenedFile> iosOpenedFiles(Directory library) => _openedFiles((row) async {
  final path = row['path']! as String;
  final root = library.path;
  return Isolate.run(() {
    final file = File(path);
    String? libraryPath;
    try {
      // The system and Flutter may name the same folder differently.
      final real = file.resolveSymbolicLinksSync();
      final folder = Directory(root).resolveSymbolicLinksSync();
      if (p.isWithin(folder, real)) libraryPath = p.relative(real, from: folder);
    } on FileSystemException {
      // Playing it will fail as well, with a message.
    }
    return (file: describeFile(file), libraryUri: null, libraryPath: libraryPath);
  });
});

Stream<OpenedFile> _openedFiles(Future<OpenedFile> Function(Map<String, Object?>) describe) {
  const channel = MethodChannel('app.aura/opened');
  final files = StreamController<OpenedFile>();
  var latest = 0;
  Future<void> take() async {
    final Map<String, Object?>? row;
    try {
      row = await channel.invokeMapMethod<String, Object?>('take');
    } on MissingPluginException {
      return; // A car started the app. Whoever opens a file later calls the handler above.
    }
    if (row == null) return;
    final number = ++latest;
    final opened = await describe(row);
    // Describing a file takes a while, in which another one may have been opened.
    if (number == latest) files.add(opened);
  }

  channel.setMethodCallHandler((_) => take());
  take();
  return files.stream;
}
