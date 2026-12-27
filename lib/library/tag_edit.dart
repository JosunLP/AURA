import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../playback/playback_controller.dart';
import '../providers.dart';

/// Lets the user choose an image; `null` if they do not.
final imagePickerProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => () async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'JPEG, PNG',
          extensions: ['jpg', 'jpeg', 'png'],
          mimeTypes: ['image/jpeg', 'image/png'],
          uniformTypeIdentifiers: ['public.jpeg', 'public.png'],
        ),
      ],
    );
    if (file == null) return null;
    // What is too large is not even read completely; it will be refused anyway.
    final bytes = BytesBuilder(copy: false);
    await file.openRead(0, Cover.maxBytes + 1).forEach(bytes.add);
    return bytes.takeBytes();
  },
);

typedef TagEditResult = ({int changed, int failed});

typedef EditTags = Future<TagEditResult?> Function(
  List<MediaItem> items,
  Map<TagKey, String> changes,
  CoverChange? cover,
);

/// Writes changes into the files themselves; the library then learns about them by scanning, as it does about any
/// other change. Returns `null` if the user did not allow it.
final tagEditProvider = Provider<EditTags>(
  (ref) => (items, changes, cover) async {
    final source = ref.read(mediaSourceProvider);
    if (!await source.requestEdit([for (final item in items) item.file])) return null;
    var failed = 0;
    await ref.read(playbackProvider.notifier).withoutOpenFiles(() async {
      for (final item in items) {
        try {
          await source.editTags(item.file, changes, cover: cover);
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
Future<void> copyWithTagsInBackground(String source, String target, Map<TagKey, String> changes, CoverChange? cover) =>
    Isolate.run(() => copyWithTags(File(source), File(target), changes, cover: cover));
