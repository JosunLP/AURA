import 'dart:async';

import 'package:audio_service/audio_service.dart' as system;
import 'package:audio_session/audio_session.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import 'playback_controller.dart';

/// Connects playback to lock screen, notification, headset buttons and other apps' audio.
Future<void> connectToSystem(ProviderContainer container, {required String channelName}) async {
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());
  final controller = container.read(playbackProvider.notifier);

  session.interruptionEventStream.listen((event) {
    if (event.type == AudioInterruptionType.duck) {
      controller.onDuck(begin: event.begin);
    } else {
      // "unknown" on ending means the system advises against resuming.
      controller.onInterruption(begin: event.begin, mayResume: event.type == AudioInterruptionType.pause);
    }
  });
  session.becomingNoisyEventStream.listen((_) => controller.pause());

  final handler = await system.AudioService.init(
    builder: () => _Handler(controller),
    config: system.AudioServiceConfig(
      androidNotificationChannelId: 'app.aura.player.playback',
      androidNotificationChannelName: channelName,
      androidStopForegroundOnPause: true,
      androidNotificationIcon: 'drawable/ic_notification',
    ),
  );
  handler.follow(container);
}

final class _Handler extends system.BaseAudioHandler with system.SeekHandler {
  _Handler(this._controller);

  final PlaybackController _controller;

  void follow(ProviderContainer container) {
    void publishState() {
      final state = container.read(playbackProvider);
      final spoken = (container.read(currentItemProvider)?.file.kind ?? MediaKind.music) != MediaKind.music;
      playbackState.add(
        system.PlaybackState(
          controls: [
            spoken ? system.MediaControl.rewind : system.MediaControl.skipToPrevious,
            state.playing ? system.MediaControl.pause : system.MediaControl.play,
            spoken ? system.MediaControl.fastForward : system.MediaControl.skipToNext,
          ],
          androidCompactActionIndices: const [0, 1, 2],
          systemActions: const {system.MediaAction.seek},
          processingState: state.currentId == null
              ? system.AudioProcessingState.idle
              : system.AudioProcessingState.ready,
          playing: state.playing,
          updatePosition: container.read(positionProvider),
          speed: state.speed,
        ),
      );
    }

    void publishItem() {
      final item = container.read(currentItemProvider);
      // Anyone can read a lock screen, so private mode shows that something plays, but not what.
      final private = container.read(currentSettingsProvider).privateMode;
      mediaItem.add(
        item == null
            ? null
            : system.MediaItem(
                id: '${item.id}',
                title: private ? 'AURA' : item.title,
                artist: private ? null : item.artist,
                album: private ? null : item.album,
                duration: container.read(durationProvider),
              ),
      );
    }

    container
      ..listen(currentItemProvider, fireImmediately: true, (_, _) => publishItem())
      ..listen(durationProvider, (_, _) => publishItem())
      ..listen(currentSettingsProvider.select((s) => s.privateMode), (_, _) => publishItem())
      ..listen(playbackProvider, fireImmediately: true, (_, _) => publishState())
      // The system extrapolates the position itself; it only has to hear about jumps.
      ..listen(positionProvider, (previous, position) {
        final step = position - (previous ?? Duration.zero);
        if (step < Duration.zero || step > const Duration(seconds: 2)) publishState();
      });
  }

  @override
  Future<void> play() => _controller.play();
  @override
  Future<void> pause() => _controller.pause();
  @override
  Future<void> stop() async {
    await _controller.pause();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _controller.seek(position);
  @override
  Future<void> skipToNext() => _controller.next();
  @override
  Future<void> skipToPrevious() => _controller.previous();
  @override
  Future<void> rewind() => _controller.seekBy(const Duration(seconds: -15));
  @override
  Future<void> fastForward() => _controller.seekBy(const Duration(seconds: 30));
}
