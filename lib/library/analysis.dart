import 'dart:async';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'sound_decoder.dart';

/// Listens to a whole file at once. Replaced in tests.
final listenProvider = Provider<Future<SoundAnalysis?> Function(String uri)>((ref) => listenTo);

/// What is known about the sound of the library, by id.
final soundFactsProvider = StreamProvider<Map<int, SoundFacts>>(
  (ref) => ref.watch(repositoryProvider).watchSoundFacts(),
);

/// Listening to a file on a server would mean loading all of it.
bool _canAnalyze(MediaItem item) =>
    !item.file.isRemote &&
    item.file.kind == MediaKind.music &&
    item.file.duration > Duration.zero &&
    item.file.duration <= longestAnalysis;

Future<SoundAnalysis?> _analyze(Ref ref, MediaItem item) async {
  final repository = ref.read(repositoryProvider);
  final uri = ref.read(mediaSourceProvider).playableUri(item.file);
  final SoundAnalysis? analysis;
  try {
    analysis = await ref.read(listenProvider)(uri);
  } on Exception {
    return null;
  }
  if (analysis != null && !item.isGuest) await repository.saveAnalysis(item, analysis);
  return analysis;
}

/// Everything about the sound of [MediaItem], heard anew. Kept only as long as it is shown.
final soundAnalysisProvider = FutureProvider.autoDispose.family<SoundAnalysis?, MediaItem>((ref, item) {
  if (!_canAnalyze(item)) return null;
  // Somebody skipping through a list does not want to hear any of it.
  final wait = Completer<void>();
  final timer = Timer(const Duration(milliseconds: 600), wait.complete);
  var wanted = true;
  ref.onDispose(() {
    wanted = false;
    timer.cancel();
    if (!wait.isCompleted) wait.complete();
  });
  return wait.future.then((_) => wanted ? _analyze(ref, item) : null);
});

/// The waveform alone, which is remembered.
final waveformProvider = FutureProvider.autoDispose.family<Uint8List?, MediaItem>((ref, item) async {
  final known = item.isGuest ? null : await ref.read(repositoryProvider).loadWaveform(item);
  if (known != null || !ref.mounted) return known;
  return (await ref.watch(soundAnalysisProvider(item).future))?.waveform;
});

/// Songs of the library that sound like [int].
final similarProvider = Provider.autoDispose.family<List<MediaItem>, int>((ref, id) {
  final facts = ref.watch(soundFactsProvider).value ?? const {};
  final library = ref.watch(libraryProvider);
  final features = {
    for (final MapEntry(:key, :value) in facts.entries)
      if (library[key] != null && (key == id || !library.statsOf(key).excluded)) key: value.features,
  };
  return [for (final other in similarTo(id, features)) library[other]!];
});

typedef AnalysisProgress = ({int done, int total});

/// Goes through the whole library, but only when asked to and only while the app is open.
final class LibraryAnalyzer extends Notifier<AnalysisProgress?> {
  bool _stopped = false;

  @override
  AnalysisProgress? build() {
    ref.onDispose(() => _stopped = true);
    return null;
  }

  Future<void> start() async {
    if (state != null) return;
    _stopped = false;
    final facts = await ref.read(repositoryProvider).watchSoundFacts().first;
    final items = [
      for (final item in ref.read(songsProvider))
        if (_canAnalyze(item) && facts[item.id]?.modifiedAtMs != item.file.modifiedAtMs) item,
    ];
    for (final (index, item) in items.indexed) {
      if (_stopped || !ref.mounted) break;
      state = (done: index, total: items.length);
      await _analyze(ref, item);
    }
    if (ref.mounted) state = null;
  }

  void stop() => _stopped = true;
}

final libraryAnalyzerProvider = NotifierProvider<LibraryAnalyzer, AnalysisProgress?>(LibraryAnalyzer.new);
