import 'package:collection/collection.dart';

import 'media.dart';

final class ScanPlan {
  const ScanPlan({required this.added, required this.updated, required this.missing});

  final List<ScannedFile> added;

  /// Existing id to its new description: edited, reappeared or moved files.
  final Map<int, ScannedFile> updated;
  final List<int> missing;

  bool get isEmpty => added.isEmpty && updated.isEmpty && missing.isEmpty;
}

typedef _Fingerprint = (String fileName, int size, int durationMs);

/// How long a file on a server is only turns out later.
_Fingerprint _fingerprint(ScannedFile file) => (file.fileName, file.sizeBytes, file.isRemote ? 0 : file.durationMs);

/// Compares a *complete* listing with the index, so that only differences are written.
ScanPlan planScan(List<MediaItem> known, List<ScannedFile> found) {
  final knownByPath = {for (final item in known) item.file.path: item};
  final foundByPath = {for (final file in found) file.path: file};
  final updated = <int, ScannedFile>{};
  final unknown = <ScannedFile>[];

  for (final file in foundByPath.values) {
    final existing = knownByPath[file.path];
    if (existing == null) {
      unknown.add(file);
    } else if (existing.missing || existing.file != file) {
      updated[existing.id] = file;
    }
  }

  // A vanished and a new file that look identical are the same file in a new place. When several
  // candidates look alike the match is ambiguous, and guessing would attach user data to the wrong file.
  final vanished = known.where((item) => !foundByPath.containsKey(item.file.path)).toList();
  final vanishedByPrint = vanished.groupListsBy((item) => _fingerprint(item.file));
  final unknownByPrint = unknown.groupListsBy(_fingerprint);
  final added = <ScannedFile>[];
  for (final file in unknown) {
    final print = _fingerprint(file);
    final sources = vanishedByPrint[print];
    if (file.sizeBytes > 0 && sources?.length == 1 && unknownByPrint[print]!.length == 1) {
      updated[sources!.single.id] = file;
    } else {
      added.add(file);
    }
  }
  return ScanPlan(
    added: added,
    updated: updated,
    missing: [
      for (final item in vanished)
        if (!item.missing && !updated.containsKey(item.id)) item.id,
    ],
  );
}
