/// Rules around resuming, counting and fading.
library;

import 'media.dart';

/// The longer the pause, the further spoken content jumps back so the listener finds the thread again.
Duration resumeRewind(Duration paused) => switch (paused) {
  < const Duration(minutes: 1) => Duration.zero,
  < const Duration(minutes: 10) => const Duration(seconds: 3),
  < const Duration(hours: 1) => const Duration(seconds: 5),
  < const Duration(hours: 24) => const Duration(seconds: 10),
  _ => const Duration(seconds: 20),
};

/// Real time left at [speed].
Duration remainingTime(Duration position, Duration duration, double speed) =>
    position >= duration ? Duration.zero : (duration - position) * (1 / speed);

/// Where to start an item: books and podcasts continue, music and finished items start over.
Duration startPosition(MediaKind kind, Duration saved, Duration duration) {
  final finished = duration > Duration.zero && saved >= duration - const Duration(seconds: 15);
  return kind == MediaKind.music || finished ? Duration.zero : saved;
}

/// Heard for half its length or four minutes.
bool countsAsPlayed(Duration listened, Duration duration) =>
    listened >= const Duration(minutes: 4) || duration > Duration.zero && listened * 2 >= duration;

/// Left within the first seconds, before it had a chance.
bool countsAsSkipped(Duration listened, Duration duration) =>
    listened < const Duration(seconds: 20) && !countsAsPlayed(listened, duration);

/// Volume (0–1) while a sleep timer runs out: full until the last [fade], then down to silence.
double sleepFade(Duration remaining, {Duration fade = const Duration(seconds: 20)}) =>
    (remaining.inMilliseconds / fade.inMilliseconds).clamp(0, 1);
