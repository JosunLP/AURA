import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:aura_core/aura_core.dart' show Chapter, ReplayGainMode;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart' show VideoController;

import '../library/cue_tracks.dart';
import 'player_engine.dart';
import 'video.dart';

/// [PlayerEngine] on top of libmpv, which brings the same decoders to every platform.
final class MpvEngine implements PlayerEngine, VideoPlayback {
  MpvEngine({Map<String, String> options = const {}}) {
    _subscriptions = [
      _player.stream.playlist.listen(_onPlaylist),
      // A failure is always summed up in one such line; other messages may be mere warnings.
      _player.stream.error.where((message) => message.startsWith('Failed to')).listen(_failures.add),
    ];
    _ready = _configure({
      'gapless-audio': 'weak', // reopens the output only when the audio format changes
      'prefetch-playlist': 'yes',
      'cache-on-disk': 'no',
      'audio-display': 'no', // a cover is no video
      'ytdl': 'no',
      'load-scripts': 'no',
      ...options,
    });
  }

  final Player _player = Player(
    configuration: const PlayerConfiguration(
      title: 'AURA',
      protocolWhitelist: ['file', 'fd', 'content', 'crypto', 'data'],
    ),
  );
  late final List<StreamSubscription<void>> _subscriptions;
  late final Future<void> _ready;
  final _advanced = StreamController<void>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final _failures = StreamController<String>.broadcast();
  final _playing = StreamController<bool>.broadcast();

  /// While a playlist change of our own is under way its events must not be taken for progress.
  Future<void> _pending = Future.value();
  bool _editing = false;

  bool _loaded = false;
  bool _pauseRequested = false;

  LoopRange? _loop;
  bool _insideLoop = false;
  Duration _lastHeard = Duration.zero;

  NativePlayer get _native => _player.platform! as NativePlayer;

  @override
  Stream<bool> get playing => _playing.stream.distinct();
  @override
  Stream<Duration> get position => _player.stream.position.map(_heardPosition);
  @override
  Stream<Duration> get duration => _player.stream.duration;
  @override
  Stream<void> get advanced => _advanced.stream;
  @override
  Stream<void> get completed => _completed.stream;
  @override
  Stream<String> get failures => _failures.stream;

  /// mpv jumps back while the end of the passage is still in the output buffer, and then reports positions that
  /// lie before the passage by as much as is still to be heard. The jump itself is announced with its exact target.
  Duration _heardPosition(Duration reported) {
    final loop = _loop;
    if (loop == null) return reported;
    if (_insideLoop && reported == loop.start) return _lastHeard;
    return _lastHeard = _withinLoop(reported, loop);
  }

  Duration _withinLoop(Duration reported, LoopRange loop) {
    final early = loop.start - reported;
    if (_insideLoop && early > Duration.zero && early < const Duration(seconds: 1)) return loop.end - early;
    _insideLoop = reported >= loop.start && reported <= loop.end;
    return reported;
  }

  /// A file may be a playlist in disguise, and mpv would go wherever it points, even to the internet. Only our own
  /// passages may refer to something, unless that is such a list again.
  Future<void> _guard() async {
    // Set per file, as media_kit itself hands over what is to be played as a list.
    Future<void> allow(String value) => _native.setProperty('file-local-options/access-references', value);
    await allow('no');
    final path = passageSource(await _native.getProperty('path'));
    if (path != null && !await _isEditList(File(path))) await allow('yes');
  }

  static Future<bool> _isEditList(File file) async {
    try {
      final start = await file.openRead(0, 64).expand((bytes) => bytes).toList();
      return latin1.decode(start).contains('mpv EDL');
    } on FileSystemException {
      return true;
    }
  }

  Future<void> _configure(Map<String, String> options) async {
    _native.onLoadHooks.add(_guard);
    for (final MapEntry(:key, :value) in options.entries) {
      await _native.setProperty(key, value);
    }
    // media_kit reports the end as soon as decoding is done, while up to a second is still to be heard, and does
    // not report unplayable files at all. mpv itself pauses at the true end and idles when nothing is playable.
    await _native.observeProperty('pause', (value) async => _onPause(paused: value == 'yes'));
    await _native.observeProperty('idle-active', (value) async {
      // Not awaited: media_kit's event loop waits for listeners, and pending edits wait for that loop.
      if (value == 'yes') unawaited(_onIdle());
    });
  }

  /// Loading passes through idle as well, so only a state that lasts counts.
  Future<void> _onIdle() async {
    await _pending;
    if (_loaded && await _native.getProperty('idle-active') == 'yes') _finish();
  }

  void _onPause({required bool paused}) {
    if (paused && !_pauseRequested && !_editing && _loaded) {
      _finish();
    } else {
      _playing.add(!paused && _loaded);
    }
  }

  void _finish() {
    _loaded = false;
    _playing.add(false);
    _completed.add(null);
  }

  Future<void> _edit(Future<void> Function() change) => _pending = _pending.then((_) async {
    await _ready;
    _editing = true;
    try {
      await change();
    } finally {
      _editing = false;
    }
  });

  @override
  Future<void> load(
    String uri, {
    Duration start = Duration.zero,
    bool play = true,
    String? next,
    Duration fade = Duration.zero,
  }) => _edit(() async {
    _pauseRequested = !play;
    await _player.open(
      Playlist([Media(uri, start: start > Duration.zero ? start : null), if (next != null) Media(next)]),
      play: play,
    );
    _loaded = true;
    _playing.add(play);
  });

  @override
  Future<void> setNext(String? uri, {Duration fade = Duration.zero}) => _edit(() async {
    final Playlist(:medias, :index) = _player.state.playlist;
    if (medias.elementAtOrNull(index + 1)?.uri == uri) return;
    for (var i = medias.length - 1; i > index; i--) {
      await _player.remove(i);
    }
    if (uri != null) await _player.add(Media(uri));
  });

  void _onPlaylist(Playlist playlist) {
    if (playlist.index <= 0 || _editing) return;
    _advanced.add(null);
    unawaited(
      _edit(() async {
        if (_player.state.playlist.index > 0) await _player.remove(0);
      }),
    );
  }

  @override
  Future<void> play() => _setPaused(false);
  @override
  Future<void> pause() => _setPaused(true);

  Future<void> _setPaused(bool paused) async {
    await _pending;
    _pauseRequested = paused;
    await _native.setProperty('pause', paused ? 'yes' : 'no');
  }

  @override
  Future<void> stop() => _edit(() async {
    _loaded = false;
    await _player.stop();
    _playing.add(false);
  });
  @override
  Future<void> seek(Duration position) {
    _insideLoop = false;
    return _player.seek(position);
  }

  @override
  Future<void> setLoop(LoopRange? range) async {
    await _ready;
    _loop = range;
    _insideLoop = false;
    String seconds(Duration? time) => time == null ? 'no' : '${time.inMilliseconds / 1000}';
    await _native.setProperty('ab-loop-a', seconds(range?.start));
    await _native.setProperty('ab-loop-b', seconds(range?.end));
  }

  /// Waits until mpv plays the file it was last told to; before that, its properties describe the previous one.
  Future<bool> _opened() async {
    for (var i = 0; i < 100; i++) {
      await _pending;
      if (!_loaded) return false;
      final playing = await _native.getProperty('playlist-playing-pos');
      if (playing == await _native.getProperty('playlist-pos') &&
          int.tryParse(playing) != -1 &&
          (await _native.getProperty('time-pos')).isNotEmpty) {
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return false;
  }

  @override
  Future<List<Chapter>> chapters() async {
    if (!await _opened()) return const [];
    final json = await _native.getProperty('chapter-list');
    return [
      for (final chapter in json.isEmpty ? const <Object?>[] : jsonDecode(json) as List)
        if (chapter case {'time': final num time})
          Chapter(
            title: chapter['title'] as String? ?? '',
            start: Duration(milliseconds: (time * 1000).round()),
          ),
    ];
  }

  @override
  Future<void> setSpeed(double speed) => _player.setRate(speed);

  /// mpv's scale is cubic; the root makes 0.5 mean half the amplitude.
  @override
  Future<void> setVolume(double volume) => _player.setVolume(100 * pow(volume.clamp(0, 1), 1 / 3).toDouble());

  @override
  Future<void> setFilters(String filters) async {
    await _ready;
    await _native.setProperty('af', filters);
  }

  @override
  Future<void> setReplayGain(ReplayGainMode mode) async {
    await _ready;
    await _native.setProperty('replaygain', mode == ReplayGainMode.off ? 'no' : mode.name);
  }

  @override
  Future<AudioPath> describe() async {
    Future<String?> read(String property) async {
      final value = await _native.getProperty(property);
      return value.isEmpty ? null : value;
    }

    Future<int?> number(String property) async => num.tryParse(await read(property) ?? '')?.round();
    return AudioPath(
      codec: await read('audio-codec-name'),
      sourceRate: await number('audio-params/samplerate'),
      sourceFormat: await read('audio-params/format'),
      sourceChannels: await number('audio-params/channel-count'),
      bitrate: await number('audio-bitrate'),
      outputRate: await number('audio-out-params/samplerate'),
      outputFormat: await read('audio-out-params/format'),
      outputDriver: await read('current-ao'),
    );
  }

  VideoController? _video;

  @override
  VideoController showVideo() {
    final video = _video ??= VideoController(_player);
    unawaited(_player.setVideoTrack(VideoTrack.auto()));
    return video;
  }

  @override
  Future<void> hideVideo() async {
    if (_video != null) await _player.setVideoTrack(VideoTrack.no());
  }

  @override
  Future<List<MediaTrack>> tracks() async {
    if (!await _opened()) return const [];
    final json = await _native.getProperty('track-list');
    return [
      for (final track in json.isEmpty ? const <Object?>[] : jsonDecode(json) as List)
        if (track case {'id': final int id, 'type': final String type} when type == 'audio' || type == 'sub')
          (
            type: type == 'audio' ? TrackType.audio : TrackType.subtitles,
            id: '$id',
            title: track['title'] as String?,
            language: track['lang'] as String?,
            selected: track['selected'] == true,
          ),
    ];
  }

  @override
  Future<void> selectTrack(TrackType type, String? id) => switch (type) {
    TrackType.audio => _player.setAudioTrack(id == null ? AudioTrack.no() : AudioTrack(id, null, null)),
    TrackType.subtitles => _player.setSubtitleTrack(id == null ? SubtitleTrack.no() : SubtitleTrack(id, null, null)),
  };

  @override
  Future<void> addSubtitles(String content, {String? title}) =>
      _player.setSubtitleTrack(SubtitleTrack.data(content, title: title));

  @override
  Future<void> resetTracks() async {
    for (final type in TrackType.values) {
      await setDelay(type, Duration.zero);
    }
    await _player.setAudioTrack(AudioTrack.auto());
    await _player.setSubtitleTrack(SubtitleTrack.auto());
  }

  @override
  Future<void> setDelay(TrackType type, Duration delay) async {
    await _ready;
    final property = type == TrackType.audio ? 'audio-delay' : 'sub-delay';
    await _native.setProperty(property, '${delay.inMilliseconds / 1000}');
  }

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _player.dispose();
    await _advanced.close();
    await _completed.close();
    await _failures.close();
    await _playing.close();
  }
}
