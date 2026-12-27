import 'package:aura_core/aura_core.dart';

/// What the decoder reads and what the system actually receives.
final class AudioPath {
  const AudioPath({
    this.codec,
    this.sourceRate,
    this.sourceFormat,
    this.sourceChannels,
    this.bitrate,
    this.outputRate,
    this.outputFormat,
    this.outputDriver,
  });

  final String? codec;
  final int? sourceRate;
  final String? sourceFormat;
  final int? sourceChannels;
  final int? bitrate;
  final int? outputRate;
  final String? outputFormat;
  final String? outputDriver;

  bool get isResampled => sourceRate != null && outputRate != null && sourceRate != outputRate;
}

/// A passage to repeat.
typedef LoopRange = ({Duration start, Duration end});

/// Plays one file and knows at most one successor, which it prepares for a gapless transition. Everything about
/// queues stays outside, so queue length never matters here.
abstract interface class PlayerEngine {
  Stream<bool> get playing;
  Stream<Duration> get position;
  Stream<Duration> get duration;

  /// The successor set by [load] or [setNext] has taken over, because the current file ended or was unplayable.
  Stream<void> get advanced;

  /// The current file ended or was unplayable, and there is no successor.
  Stream<void> get completed;

  /// Technical reason why a file could not be played.
  Stream<String> get failures;

  /// The successor begins [fade] before the end, if the engine can play two files at once, and else without a gap.
  Future<void> load(
    String uri, {
    Duration start = Duration.zero,
    bool play = true,
    String? next,
    Duration fade = Duration.zero,
  });
  Future<void> setNext(String? uri, {Duration fade = Duration.zero});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);

  /// Repeats [range] without a gap until it is `null`; loading a file does not end this.
  Future<void> setLoop(LoopRange? range);

  /// Chapters of the current file, once it has been opened; empty if it has none or cannot be opened.
  Future<List<Chapter>> chapters();

  /// Changes tempo while keeping the pitch.
  Future<void> setSpeed(double speed);

  /// Linear loudness from 0 to 1.
  Future<void> setVolume(double volume);

  /// Filters as mpv writes them; empty for untouched audio.
  Future<void> setFilters(String filters);
  Future<void> setReplayGain(ReplayGainMode mode);
  Future<AudioPath> describe();
  Future<void> dispose();
}
