import 'dart:io';
import 'dart:isolate';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../playback/playback_controller.dart';
import '../providers.dart';

typedef TagEditResult = ({int changed, int failed});

typedef EditTags = Future<TagEditResult?> Function(List<MediaItem> items, Map<TagKey, String> changes);

/// Writes changes into the files themselves; the library then learns about them by scanning, as it does about any
/// other change. Returns `null` if the user did not allow it.
final tagEditProvider = Provider<EditTags>(
  (ref) => (items, changes) async {
    final source = ref.read(mediaSourceProvider);
    if (!await source.requestEdit([for (final item in items) item.file])) return null;
    var failed = 0;
    await ref.read(playbackProvider.notifier).withoutOpenFiles(() async {
      for (final item in items) {
        try {
          await source.editTags(item.file, changes);
        } on UneditableFileException {
          failed++;
        } on FileSystemException {
          failed++;
        } on PlatformException {
          failed++;
        }
      }
    });
    await ref.read(scanProvider.notifier).refresh();
    return (changed: items.length - failed, failed: failed);
  },
);

/// Runs [copyWithTags] in the background.
Future<void> copyWithTagsInBackground(String source, String target, Map<TagKey, String> changes) =>
    Isolate.run(() => copyWithTags(File(source), File(target), changes));
