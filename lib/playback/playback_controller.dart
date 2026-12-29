import 'dart:async';
import 'dart:math';

import 'package:aura_core/aura_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/remote_streams.dart';
import '../providers.dart';
import 'player_engine.dart';

/// Asks the system for the right to make sound; replaced where such a concept exists.
final audioFocusProvider = Provider<Future<bool> Function()>(
  (ref) =>
      () async => true,
);

@immutable
final class PlaybackState {
  const PlaybackState({
    this.queue = PlayQueue.empty,
    this.repeat = QueueRepeat.off,
    this.playing = false,
    this.speed = 1,
    this.sleepAt,
    this.sleepAfterTrack = false,
    this.sleepAfterChapter = false,
    this.failures = 0,
    this.measuredDuration = Duration.zero,
    this.chapters = const [],
    this.loop,
  });

  final PlayQueue queue;
  final QueueRepeat repeat;
  final bool playing;
  final double speed;
  final DateTime? sleepAt;
  final bool sleepAfterTrack;

  /// Also stops at the end of the file, as that ends its last chapter.
  final bool sleepAfterChapter;

  /// Counts unplayable files, so that the UI can report each new one.
  final int failures;

  /// Zero until the engine has opened the current file.
  final Duration measuredDuration;

  /// Chapters of the current file; empty until the engine has opened it.
  final List<Chapter> chapters;

  /// The passage being repeated. Without an end, only its beginning has been marked so far.
  final ({Duration start, Duration? end})? loop;

  int? get currentId => queue.current?.mediaId;
  bool get hasSleepTimer => sleepAt != null || stopsAfterTrack;
  bool get stopsAfterTrack => sleepAfterTrack || sleepAfterChapter;

  PlaybackState copyWith({
    PlayQueue? queue,
    QueueRepeat? repeat,
    bool? playing,
    double? speed,
    int? failures,
    Duration? measuredDuration,
    ({DateTime? at, bool afterTrack, bool afterChapter})? sleep,
    List<Chapter>? chapters,
    ({Duration start, Duration? end})? Function()? loop,
  }) => PlaybackState(
    queue: queue ?? this.queue,
    repeat: repeat ?? this.repeat,
    playing: playing ?? this.playing,
    speed: speed ?? this.speed,
    failures: failures ?? this.failures,
    measuredDuration: measuredDuration ?? this.measuredDuration,
    chapters: chapters ?? this.chapters,
    loop: loop == null ? this.loop : loop(),
    sleepAt: sleep == null ? sleepAt : sleep.at,
    sleepAfterTrack: sleep == null ? sleepAfterTrack : sleep.afterTrack,
    sleepAfterChapter: sleep == null ? sleepAfterChapter : sleep.afterChapter,
  );
}

final playbackProvider = NotifierProvider<PlaybackController, PlaybackState>(PlaybackController.new);

final currentItemProvider = Provider<MediaItem?>((ref) {
  final id = ref.watch(playbackProvider.select((state) => state.currentId));
  return id == null ? null : ref.watch(libraryProvider)[id];
});

/// Changes several times a second; watch it only where it is shown.
final positionProvider = NotifierProvider<PositionNotifier, Duration>(PositionNotifier.new);

final class PositionNotifier extends Notifier<Duration> {
  @override
  Duration build() => Duration.zero;

  void set(Duration position) => state = position;
}

/// Length of the current item. What the decoder measured wins over tags, which can be wrong.
final durationProvider = Provider<Duration>((ref) {
  final measured = ref.watch(playbackProvider.select((state) => state.measuredDuration));
  if (measured > Duration.zero) return measured;
  return ref.watch(currentItemProvider.select((item) => item?.file.duration)) ?? Duration.zero;
});

/// Owns the queue and tells the engine what to play. The engine only ever knows the current and the next file.
final class PlaybackController extends Notifier<PlaybackState> {
  static const _progressInterval = Duration(seconds: 10);
  static const _shortestLoop = Duration(seconds: 1);

  /// Whether the engine holds the current item. Not the case after a restart or once the queue has ended.
  bool _loaded = false;

  /// Where to begin when the current item is loaded next.
  Duration _resumeAt = Duration.zero;
  Duration _listened = Duration.zero;
  Duration _lastProgressSave = Duration.zero;
  DateTime? _pausedAt;
  bool _resumeAfterInterruption = false;

  /// Speeds of music and videos, where they are not normal.
  final _speeds = <MediaKind, double>{};
  double _spokenSpeed = 1;

  /// Files left without having made a sound since the last one that did.
  int _silentInARow = 0;
  Timer? _sleepTimer;
  Future<void>? _restored;

  /// Completes when what was played before the app was closed is back.
  Future<void> get restored async => _restored;

  PlayerEngine get _engine => ref.read(engineProvider);
  LibraryRepository get _repository => ref.read(repositoryProvider);
  LibrarySnapshot get _library => ref.read(libraryProvider);
  AppSettings get _settings => ref.read(currentSettingsProvider);
  DateTime get _now => ref.read(clockProvider)();
  Duration get _position => ref.read(positionProvider);
  MediaItem? get _current => state.currentId == null ? null : _library[state.currentId!];

  Duration get _duration =>
      state.measuredDuration > Duration.zero ? state.measuredDuration : _current?.file.duration ?? Duration.zero;

  @override
  PlaybackState build() {
    final engine = ref.watch(engineProvider);
    final subscriptions = [
      engine.playing.listen((playing) {
        if (playing != state.playing) state = state.copyWith(playing: playing);
      }),
      engine.position.listen(_onPosition),
      engine.duration.listen((duration) => state = state.copyWith(measuredDuration: duration)),
      engine.advanced.listen((_) => _onAdvanced()),
      engine.completed.listen((_) => _onCompleted()),
      engine.failures.listen((_) => state = state.copyWith(failures: state.failures + 1)),
    ];
    ref.onDispose(() {
      _sleepTimer?.cancel();
      for (final subscription in subscriptions) {
        subscription.cancel();
      }
    });
    ref
      ..listen(soundProvider.select((s) => s.filters), fireImmediately: true, (_, filters) {
        engine.setFilters(filters);
      })
      ..listen(currentSettingsProvider.select((s) => s.replayGain), fireImmediately: true, (_, mode) {
        engine.setReplayGain(mode);
      })
      ..listen(currentSettingsProvider.select((s) => s.crossfadeSeconds), (_, _) => _prepareNext())
      // Also changed by a backup or another device.
      ..listen(currentSettingsProvider.select((s) => s.spokenSpeed), (_, speed) {
        _spokenSpeed = speed;
        _applySpeed();
      })
      // The library is needed to look up the restored queue.
      ..listen(itemsProvider, (_, _) => _prepareNext());
    _spokenSpeed = _settings.spokenSpeed;
    _restored = Future.microtask(_restore);
    return const PlaybackState();
  }

  Future<void> _restore() async {
    final session = await _repository.loadSession();
    await ref.read(itemsProvider.future);
    if (session == null || !ref.mounted || !state.queue.isEmpty) return;
    state = state.copyWith(queue: session.queue, repeat: session.repeat);
    _resumeAt = Duration(milliseconds: session.positionMs);
    _applySpeed();
    ref.read(positionProvider.notifier).set(_resumeAt);
  }

  // ---- Commands

  Future<void> playItems(List<MediaItem> items, {int startIndex = 0, ShuffleMode shuffle = ShuffleMode.off}) async {
    if (items.isEmpty) return;
    _leaveCurrent(skipped: true);
    final ids = [for (final item in items) item.id];
    var queue = PlayQueue.of(ids, startIndex: startIndex);
    if (shuffle != ShuffleMode.off) {
      // Shuffling keeps the current entry in front, so that one has to be drawn as well.
      final first = _shuffleOrder(shuffle, ids).firstOrNull;
      queue = PlayQueue.of(
        ids,
        startIndex: first == null ? 0 : ids.indexOf(first),
      ).shuffled(shuffle, (others) => _shuffleOrder(shuffle, others));
    }
    state = state.copyWith(queue: queue);
    await _startCurrent();
  }

  Future<void> toggle() => state.playing ? pause() : play();

  Future<void> play() async {
    if (_current == null || !await ref.read(audioFocusProvider)()) return;
    if (!_loaded) return _startCurrent(at: _resumeAt);
    final pausedAt = _pausedAt;
    if (pausedAt != null && _current!.file.kind != MediaKind.music && _settings.rewindAfterPause) {
      final target = _position - resumeRewind(_now.difference(pausedAt));
      if (target != _position) await seek(target);
    }
    _pausedAt = null;
    await _engine.play();
  }

  /// Goes on where playback was left, even right after the start of the app. `false` if there is nothing to go on with.
  Future<bool> resume() async {
    await _restored;
    if (_current == null) return false;
    if (!state.playing) await play();
    return true;
  }

  Future<void> pause() async {
    _resumeAfterInterruption = false;
    _pausedAt = _now;
    await _engine.pause();
    await saveProgress();
  }

  Future<void> next() async {
    final next = state.queue.nextIndex(state.repeat);
    if (next != null) await skipTo(next);
  }

  Future<void> previous() async {
    if (_position > const Duration(seconds: 3) || state.queue.index == 0) return seek(Duration.zero);
    await skipTo(state.queue.index - 1);
  }

  Future<void> skipTo(int index) async {
    _leaveCurrent(skipped: true);
    state = state.copyWith(queue: state.queue.withIndex(index));
    await _startCurrent();
  }

  Future<void> seek(Duration position) async {
    final duration = _duration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (duration > Duration.zero && target > duration) target = duration;
    ref.read(positionProvider.notifier).set(target);
    _loaded ? await _engine.seek(target) : _resumeAt = target;
  }

  Future<void> seekBy(Duration offset) => seek(_position + offset);

  /// Goes to the next chapter, or to the next item after the last one.
  Future<void> nextChapter() async {
    final next = chapterIndexAt(state.chapters, _position) + 1;
    next < state.chapters.length ? await seek(state.chapters[next].start) : await this.next();
  }

  /// Like [previous], for chapters: first to the beginning of this one, then to the one before.
  Future<void> previousChapter() async {
    final current = chapterIndexAt(state.chapters, _position);
    if (current < 0) return previous();
    final atStart = _position - state.chapters[current].start <= const Duration(seconds: 3);
    if (!atStart) return seek(state.chapters[current].start);
    current == 0 ? await previous() : await seek(state.chapters[current - 1].start);
  }

  /// Marks the beginning of a passage, then its end, from where on it repeats, and finally ends the repetition.
  Future<void> cycleLoop() async {
    final loop = state.loop;
    if (loop == null || (loop.end == null && _position < loop.start + _shortestLoop)) {
      state = state.copyWith(loop: () => (start: _position, end: null));
    } else if (loop.end == null) {
      final end = _position;
      state = state.copyWith(loop: () => (start: loop.start, end: end));
      await _engine.setLoop((start: loop.start, end: end));
      await seek(loop.start);
    } else {
      await _endLoop();
    }
  }

  Future<void> _endLoop() async {
    final repeating = state.loop?.end != null;
    if (state.loop != null) state = state.copyWith(loop: () => null);
    if (repeating) await _engine.setLoop(null);
  }

  Future<void> _loadChapters() async {
    final entry = state.queue.current?.uid;
    final item = _current;
    if (item != null && item.file.isPassage) return; // it is one of the tracks itself
    var chapters = await _engine.chapters();
    if (chapters.isEmpty && ref.mounted && item != null && !item.isGuest) {
      chapters = await ref.read(mediaSourceProvider).cueSheet(item.file);
    }
    if (ref.mounted && chapters.isNotEmpty && state.queue.current?.uid == entry) {
      state = state.copyWith(chapters: chapters);
    }
  }

  /// Changes the speed of everything like [kind], which is what is playing unless stated otherwise. Speech keeps its
  /// speed for good, music and videos until the app ends.
  Future<void> setSpeed(double speed, {MediaKind? kind}) async {
    final target = kind ?? _current?.file.kind ?? MediaKind.music;
    if (_isSpeech(target)) {
      _spokenSpeed = speed;
      _applySpeed();
      await _repository.updateSettings((s) => s.copyWith(spokenSpeed: speed));
    } else {
      _speeds[target] = speed;
      _applySpeed();
    }
  }

  static bool _isSpeech(MediaKind kind) => kind == MediaKind.audiobook || kind == MediaKind.podcast;

  void _applySpeed() {
    final kind = _current?.file.kind;
    if (kind == null) return;
    final speed = _isSpeech(kind) ? _spokenSpeed : _speeds[kind] ?? 1;
    if (speed == state.speed) return;
    state = state.copyWith(speed: speed);
    _engine.setSpeed(speed);
  }

  void setRepeat(QueueRepeat repeat) {
    state = state.copyWith(repeat: repeat);
    _prepareNext();
  }

  void setShuffle(ShuffleMode mode) => _changeQueue(state.queue.shuffled(mode, (ids) => _shuffleOrder(mode, ids)));

  void playNext(List<MediaItem> items) => _addToQueue(items, (queue, ids) => queue.playNext(ids));
  void addToQueue(List<MediaItem> items) => _addToQueue(items, (queue, ids) => queue.append(ids));

  /// Returns what takes it back, unless the queue has been changed again until then.
  void Function() removeFromQueue(int uid) => _changeWithUndo((queue) => queue.remove(uid));

  /// Leaves nothing after the current item. Returns what takes it back, like [removeFromQueue].
  void Function() clearUpcoming() => _changeWithUndo((queue) => queue.clearUpcoming());
  void moveInQueue(int from, int to) => _changeQueue(state.queue.move(from, to));

  void Function() _changeWithUndo(PlayQueue Function(PlayQueue) change) {
    final before = state.queue;
    final after = change(before);
    _changeQueue(after);
    return () => _changeQueue(state.queue.undo(before: before, after: after));
  }

  void _addToQueue(List<MediaItem> items, PlayQueue Function(PlayQueue, List<int>) add) {
    if (state.queue.isEmpty) {
      playItems(items);
    } else {
      _changeQueue(add(state.queue, [for (final item in items) item.id]));
    }
  }

  void _changeQueue(PlayQueue queue) {
    state = state.copyWith(queue: queue);
    _prepareNext();
  }

  void sleepAfter(Duration duration) => _setSleep(at: _now.add(duration));
  void sleepAfterTrack() => _setSleep(afterTrack: true);
  void sleepAfterChapter() => _setSleep(afterChapter: true);
  void cancelSleep() => _setSleep();

  void _setSleep({DateTime? at, bool afterTrack = false, bool afterChapter = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = at == null ? null : Timer.periodic(const Duration(seconds: 1), (_) => _onSleepTick(at));
    state = state.copyWith(sleep: (at: at, afterTrack: afterTrack, afterChapter: afterChapter));
    _engine.setVolume(1);
    _prepareNext();
  }

  Future<void> _onSleepTick(DateTime at) async {
    final remaining = at.difference(_now);
    if (remaining > Duration.zero) {
      if (sleepFade(remaining) < 1) await _engine.setVolume(sleepFade(remaining));
      return;
    }
    _sleepTimer?.cancel();
    if (state.playing) await pause();
    if (state.sleepAt == at) cancelSleep();
  }

  /// Runs [action] while no file is open for playback, then goes on where it was.
  Future<void> withoutOpenFiles(Future<void> Function() action) async {
    if (!_loaded) return action();
    final wasPlaying = state.playing;
    final entry = state.queue.current?.uid;
    _resumeAt = _position;
    await saveProgress();
    _loaded = false;
    await _endLoop();
    await _engine.stop();
    try {
      await action();
    } finally {
      // The listener may have chosen something else meanwhile.
      if (wasPlaying && !_loaded && state.queue.current?.uid == entry) await play();
    }
  }

  /// Another app needs the audio output, or gives it back.
  Future<void> onInterruption({required bool begin, bool mayResume = true}) async {
    if (begin) {
      final wasPlaying = state.playing;
      if (wasPlaying) await pause();
      _resumeAfterInterruption = wasPlaying;
    } else if (_resumeAfterInterruption) {
      _resumeAfterInterruption = false;
      if (mayResume) await play();
    }
  }

  Future<void> onDuck({required bool begin}) => _engine.setVolume(begin ? 0.3 : 1);

  /// Stores where the listener is, for the next start of the app.
  Future<void> saveProgress() async {
    // A guest is gone after a restart; the session before it is still worth returning to.
    final hasGuest = state.queue.entries.any((entry) => entry.mediaId < 0);
    if (state.queue.isEmpty || hasGuest) return;
    // Taken before anything is awaited: afterwards the next track may already be playing.
    final repository = _repository;
    final session = PlaybackSession(
      queue: state.queue,
      positionMs: (_loaded ? _position : _resumeAt).inMilliseconds,
      repeat: state.repeat,
    );
    if (_loaded) await _saveItemProgress(_position);
    await repository.saveSession(session);
  }

  Future<void> _saveItemProgress(Duration position) async {
    final item = _current;
    if (item == null || item.isGuest || item.file.kind == MediaKind.music) return;
    await _repository.saveProgress(item.id, position);
  }

  /// The tags of files on a server may not tell how long they are, or be wrong about it.
  void _saveDuration() {
    final item = _current;
    final measured = state.measuredDuration;
    if (item == null || item.isGuest || !item.file.isRemote || measured == Duration.zero) return;
    if ((measured - item.file.duration).abs() < const Duration(seconds: 1)) return;
    unawaited(_repository.saveDuration(item.id, measured));
  }

  // ---- Playback

  Future<void> _startCurrent({Duration? at}) async {
    // Files can have disappeared since they were queued.
    while (_current == null) {
      if (state.queue.index + 1 >= state.queue.entries.length) return _engine.stop();
      state = state.copyWith(queue: state.queue.withIndex(state.queue.index + 1));
    }
    if (_current!.file.isRemote) await ref.read(remoteStreamsProvider).prepare();
    if (!await ref.read(audioFocusProvider)()) return;
    final item = _current;
    final uri = item == null ? null : _uri(item);
    // Something else was chosen in the meantime, and starts on its own.
    if (item == null || uri == null) return;
    final start = at ?? _savedStart(item);
    _begin(at: start);
    final next = _successor();
    await _engine.load(uri, start: start, next: next.uri, fade: next.fade);
    _prepareStreams();
    unawaited(_loadChapters());
    unawaited(saveProgress());
  }

  void _begin({Duration at = Duration.zero}) {
    _loaded = true;
    _pausedAt = null;
    _listened = Duration.zero;
    _lastProgressSave = at;
    _resumeAt = Duration.zero;
    unawaited(_endLoop());
    state = state.copyWith(measuredDuration: Duration.zero, chapters: const []);
    ref.read(positionProvider.notifier).set(at);
    _applySpeed();
  }

  void _onPosition(Duration position) {
    if (!_loaded) return;
    // The engine's clock is what was really heard; larger steps are seeks.
    final before = _position;
    final step = position - before;
    final heard = step > Duration.zero && step < const Duration(seconds: 2);
    if (heard) {
      _listened += step;
      _silentInARow = 0;
    }
    ref.read(positionProvider.notifier).set(position);
    if (heard &&
        state.sleepAfterChapter &&
        chapterIndexAt(state.chapters, before) >= 0 &&
        chapterIndexAt(state.chapters, position) > chapterIndexAt(state.chapters, before)) {
      cancelSleep();
      unawaited(pause());
    }
    if ((position - _lastProgressSave).abs() >= _progressInterval) {
      _lastProgressSave = position;
      _saveItemProgress(position);
      _saveDuration();
    }
  }

  /// Repeating a queue in which nothing is playable would otherwise go on forever.
  bool _givesUp() => _listened == Duration.zero && ++_silentInARow >= state.queue.entries.length;

  void _onAdvanced() {
    if (_givesUp()) {
      _loaded = false;
      _engine.stop();
      return;
    }
    _leaveCurrent(skipped: false);
    if (state.repeat != QueueRepeat.one) {
      final next = state.queue.nextIndex(state.repeat);
      if (next != null) state = state.copyWith(queue: state.queue.withIndex(next));
    }
    _begin();
    _prepareNext();
    unawaited(_loadChapters());
    unawaited(saveProgress());
  }

  Future<void> _onCompleted() async {
    if (!_loaded) return;
    final stop = _givesUp() || state.stopsAfterTrack;
    _leaveCurrent(skipped: false);
    _loaded = false;
    ref.read(positionProvider.notifier).set(Duration.zero);
    final next = state.queue.nextIndex(state.repeat);
    if (state.repeat != QueueRepeat.one && next != null) {
      state = state.copyWith(queue: state.queue.withIndex(next));
    }
    if (state.stopsAfterTrack) cancelSleep();
    if (!stop && (state.repeat == QueueRepeat.one || next != null)) return _startCurrent();
    await saveProgress();
  }

  /// Books the current item as played or skipped.
  void _leaveCurrent({required bool skipped}) {
    final item = _current;
    if (item == null || item.isGuest || !_loaded) return;
    final duration = _duration;
    if (countsAsPlayed(_listened, duration)) {
      _repository.recordPlay(item.id);
    } else if (skipped && countsAsSkipped(_listened, duration)) {
      _repository.recordSkip(item.id);
    }
    _saveItemProgress(skipped ? _position : finishedPosition(item));
  }

  void _prepareNext() {
    if (!_loaded) return;
    final next = _successor();
    _engine.setNext(next.uri, fade: next.fade);
    _prepareStreams();
  }

  /// If the next song is the first from a server, it can only be named once streams are possible.
  void _prepareStreams() {
    final streams = ref.read(remoteStreamsProvider);
    final index = state.queue.nextIndex(state.repeat);
    if (streams.isReady || index == null) return;
    if (!(_library[state.queue.entries[index].mediaId]?.file.isRemote ?? false)) return;
    unawaited(
      streams.prepare().then((_) {
        if (ref.mounted) _prepareNext();
      }),
    );
  }

  /// What follows without anyone doing anything, or no file if that needs a decision at the end of this one.
  ({String? uri, Duration fade}) _successor() {
    const none = (uri: null, fade: Duration.zero);
    final current = _current;
    if (state.stopsAfterTrack || current == null) return none;
    if (state.repeat == QueueRepeat.one) return (uri: _uri(current), fade: Duration.zero);
    final index = state.queue.nextIndex(state.repeat);
    final item = index == null ? null : _library[state.queue.entries[index].mediaId];
    if (item == null || _savedStart(item) > Duration.zero) return none;
    final fades =
        _settings.crossfadeSeconds > 0 &&
        current.file.kind == MediaKind.music &&
        item.file.kind == MediaKind.music &&
        !followsOnAlbum(current, item, library: _library.items);
    return (uri: _uri(item), fade: fades ? Duration(seconds: _settings.crossfadeSeconds) : Duration.zero);
  }

  /// `null` for a file on a server as long as nothing from there can be played.
  String? _uri(MediaItem item) {
    if (!item.file.isRemote) return ref.read(mediaSourceProvider).playableUri(item.file);
    final streams = ref.read(remoteStreamsProvider);
    return streams.isReady ? streams.addressOf(item.file) : null;
  }

  Duration _savedStart(MediaItem item) => savedStart(item, _library);

  List<int> _shuffleOrder(ShuffleMode mode, List<int> ids) {
    if (mode != ShuffleMode.smart) return [...ids]..shuffle(Random());
    final items = [for (final id in ids) ?_library[id]];
    final ordered = smartShuffle(
      items,
      _library,
      nowMs: _now.millisecondsSinceEpoch,
      weights: _settings.shuffleWeights,
    );
    return [for (final item in ordered) item.id];
  }
}
