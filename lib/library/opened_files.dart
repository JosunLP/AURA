import 'dart:async';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../playback/playback_controller.dart';
import '../providers.dart';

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
  await player.playItems(known.isEmpty ? [guest.welcome(opened.file)] : known);
}

/// Files passed to the Android activity, including the one the app was started with.
Stream<OpenedFile> androidOpenedFiles() {
  const channel = MethodChannel('app.aura/opened');
  final files = StreamController<OpenedFile>();
  Future<void> take() async {
    final row = await channel.invokeMapMethod<String, Object?>('take');
    if (row == null) return;
    final name = row['name'] as String? ?? '';
    final dot = name.lastIndexOf('.');
    files.add((
      file: ScannedFile(
        path: name,
        uri: row['uri']! as String,
        title: row['title'] as String? ?? (dot > 0 ? name.substring(0, dot) : name),
        artist: row['artist'] as String?,
        album: row['album'] as String?,
        durationMs: row['duration'] as int? ?? 0,
        mimeType: row['mime'] as String? ?? '',
      ),
      libraryUri: row['libraryUri'] as String?,
      libraryPath: row['libraryPath'] as String?,
    ));
  }

  channel.setMethodCallHandler((_) => take());
  take();
  return files.stream;
}
