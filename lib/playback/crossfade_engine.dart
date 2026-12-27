import 'dart:async';
import 'dart:math';

import 'package:aura_core/aura_core.dart' show Chapter, ReplayGainMode;
import 'package:media_kit_video/media_kit_video.dart' show VideoController;

import 'player_engine.dart';
import 'video.dart';

/// Lets the end of one file overlap with the beginning of the next, by means of a second engine that only exists
/// once it is needed. Transitions without a fade are left to a single engine, which joins them without a gap.
final class CrossfadeEngine implements PlayerEngine, VideoPlayback {
  CrossfadeEngine(this._create) {
    _active = _open();
  }

  static const _step = Duration(milliseconds: 50);

  /// Shorter overlaps are not worth it.
  static const _shortest = Duration(milliseconds: 300);

  final PlayerEngine Function() _create;
  final _subscriptions = <StreamSubscription<void>>[];

  /// The engine everyone outside sees. The other one is silent, or fading out.
  late PlayerEngine _active;
  PlayerEngine? _other;

  /// A successor that waits for its fade; one without a fade is known to [_active] instead.
  ({String uri, Duration fade})? _next;

  ({Duration length, Duration done})? _fading;
  Timer? _ticker;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _looping = false;

  double _volume = 1;
  double _speed = 1;
  String _filters = '';
  ReplayGainMode _replayGain = ReplayGainMode.off;

  final _playingEvents = StreamController<bool>.broadcast(sync: true);
  final _positionEvents = StreamController<Duration>.broadcast(sync: true);
  final _durationEvents = StreamController<Duration>.broadcast(sync: true);
  final _advancedEvents = StreamController<void>.broadcast(sync: true);
  final _completedEvents = StreamController<void>.broadcast(sync: true);
  final _failureEvents = StreamController<String>.broadcast(sync: true);

  @override
  Stream<bool> get playing => _playingEvents.stream;
  @override
  Stream<Duration> get position => _positionEvents.stream;
  @override
  Stream<Duration> get duration => _durationEvents.stream;
  @override
  Stream<void> get advanced => _advancedEvents.stream;
  @override
  Stream<void> get completed => _completedEvents.stream;
  @override
  Stream<String> get failures => _failureEvents.stream;

  PlayerEngine _open() {
    final engine = _create();
    void on<T>(Stream<T> events, void Function(T) handle) => _subscriptions.add(
      events.listen((event) {
        if (identical(engine, _active)) handle(event);
      }),
    );
    on(engine.playing, (playing) {
      _playing = playing;
      _playingEvents.add(playing);
    });
    on(engine.position, _onPosition);
    on(engine.duration, (duration) {
      _duration = duration;
      _durationEvents.add(duration);
    });
    on(engine.advanced, (_) {
      _duration = Duration.zero;
      _advancedEvents.add(null);
    });
    on(engine.completed, (_) => _onCompleted());
    on(engine.failures, _failureEvents.add);
    return engine;
  }

  /// Opened ahead of time, so that the fade does not have to wait for it.
  PlayerEngine _prepareOther() {
    final existing = _other;
    if (existing != null) return existing;
    final engine = _other = _open();
    engine
      ..setVolume(0)
      ..setSpeed(_speed)
      ..setFilters(_filters)
      ..setReplayGain(_replayGain);
    return engine;
  }

  void _onPosition(Duration position) {
    final next = _next;
    if (next != null && _playing && !_looping && _fading == null && _duration > Duration.zero) {
      final left = (_duration - position) * (1 / _speed);
      // A short file would otherwise begin to fade before it was ever heard properly.
      final longest = _duration * (0.5 / _speed);
      final fade = next.fade < longest ? next.fade : longest;
      if (left <= fade && left >= _shortest) return _startFade(next.uri, left);
    }
    _positionEvents.add(position);
  }

  void _startFade(String uri, Duration length) {
    final incoming = _prepareOther();
    _other = _active;
    _active = incoming;
    _next = null;
    _duration = Duration.zero;
    _fading = (length: length, done: Duration.zero);
    incoming.load(uri);
    _advancedEvents.add(null);
    _tick();
  }

  void _tick() {
    _ticker?.cancel();
    final from = _fading!.done;
    _ticker = Timer.periodic(_step, (timer) {
      final length = _fading!.length;
      final done = from + _step * timer.tick; // ticks that came too late are counted as well
      _fading = (length: length, done: done);
      done < length ? _applyVolume() : _endFade();
    });
  }

  /// Equal power: the sum sounds equally loud all the way.
  Future<void> _applyVolume() async {
    final fading = _fading;
    if (fading == null) return _active.setVolume(_volume);
    final angle = fading.done.inMicroseconds / fading.length.inMicroseconds * pi / 2;
    await Future.wait([_active.setVolume(_volume * sin(angle)), _other!.setVolume(_volume * cos(angle))]);
  }

  /// Leaves only the active engine, at full volume.
  Future<void> _endFade() async {
    if (_fading == null) return;
    _ticker?.cancel();
    _fading = null;
    final other = _other!;
    await Future.wait([_active.setVolume(_volume), other.setVolume(0), other.stop()]);
  }

  /// Without a known length, or too close to the end, there was no fade.
  void _onCompleted() {
    final next = _next;
    if (next == null) return _completedEvents.add(null);
    _next = null;
    _duration = Duration.zero;
    _active.load(next.uri);
    _advancedEvents.add(null);
  }

  @override
  Future<void> load(
    String uri, {
    Duration start = Duration.zero,
    bool play = true,
    String? next,
    Duration fade = Duration.zero,
  }) async {
    final fades = next != null && fade > Duration.zero;
    _next = fades ? (uri: next, fade: fade) : null;
    _duration = Duration.zero;
    unawaited(_endFade());
    await _active.load(uri, start: start, play: play, next: fades ? null : next);
    if (fades) _prepareOther();
  }

  @override
  Future<void> setNext(String? uri, {Duration fade = Duration.zero}) async {
    final fades = uri != null && fade > Duration.zero;
    _next = fades ? (uri: uri, fade: fade) : null;
    if (fades) _prepareOther();
    await _active.setNext(fades ? null : uri);
  }

  @override
  Future<void> play() async {
    if (_fading != null) {
      unawaited(_other!.play());
      _tick();
    }
    await _active.play();
  }

  @override
  Future<void> pause() async {
    _ticker?.cancel();
    if (_fading != null) unawaited(_other!.pause());
    await _active.pause();
  }

  @override
  Future<void> stop() async {
    _next = null;
    await _endFade();
    await _active.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    unawaited(_endFade());
    await _active.seek(position);
  }

  @override
  Future<void> setLoop(LoopRange? range) async {
    _looping = range != null;
    if (_looping) unawaited(_endFade());
    await _active.setLoop(range);
  }

  @override
  Future<List<Chapter>> chapters() => _active.chapters();

  Future<void> _both(Future<void> Function(PlayerEngine) change) =>
      Future.wait([change(_active), if (_other case final other?) change(other)]);

  @override
  Future<void> setSpeed(double speed) {
    _speed = speed;
    return _both((engine) => engine.setSpeed(speed));
  }

  @override
  Future<void> setVolume(double volume) {
    _volume = volume;
    return _applyVolume();
  }

  @override
  Future<void> setFilters(String filters) {
    _filters = filters;
    return _both((engine) => engine.setFilters(filters));
  }

  @override
  Future<void> setReplayGain(ReplayGainMode mode) {
    _replayGain = mode;
    return _both((engine) => engine.setReplayGain(mode));
  }

  @override
  Future<AudioPath> describe() => _active.describe();

  VideoPlayback get _video => _active as VideoPlayback;

  @override
  VideoController showVideo() => _video.showVideo();
  @override
  Future<void> hideVideo() => _video.hideVideo();
  @override
  Future<List<MediaTrack>> tracks() => _video.tracks();
  @override
  Future<void> selectTrack(TrackType type, String? id) => _video.selectTrack(type, id);
  @override
  Future<void> addSubtitles(String content, {String? title}) => _video.addSubtitles(content, title: title);
  @override
  Future<void> resetTracks() => _video.resetTracks();
  @override
  Future<void> setDelay(TrackType type, Duration delay) => _video.setDelay(type, delay);

  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _both((engine) => engine.dispose());
    for (final events in [
      _playingEvents,
      _positionEvents,
      _durationEvents,
      _advancedEvents,
      _completedEvents,
      _failureEvents,
    ]) {
      await events.close();
    }
  }
}
