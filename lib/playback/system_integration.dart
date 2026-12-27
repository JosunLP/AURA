import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' as system;
import 'package:audio_session/audio_session.dart';
import 'package:aura_core/aura_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../ui/artwork.dart';
import 'car_library.dart';
import 'playback_controller.dart';

/// Leads to CarLibrary.kt.
const _car = MethodChannel('app.aura/car');

/// Leads to PlayerWidget.kt.
const _widget = MethodChannel('app.aura/widget');

/// Connects playback to lock screen, notification, headset buttons and other apps' audio.
Future<void> connectToSystem(
  ProviderContainer container, {
  required String channelName,
  required Directory cache,
}) async {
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
    builder: () => _Handler(
      controller,
      // Without a car there is nobody to hear it.
      CarLibrary(container, onChanged: () => _car.invokeMethod<void>('changed').ignore()),
    ),
    config: system.AudioServiceConfig(
      androidNotificationChannelId: 'app.aura.player.playback',
      androidNotificationChannelName: channelName,
      androidStopForegroundOnPause: true,
      androidNotificationIcon: 'drawable/ic_notification',
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
    ),
  );
  if (Platform.isIOS) {
    _car.setMethodCallHandler((call) => handler.onCarPlay(call.method, call.arguments));
    _widget.setMethodCallHandler((call) => handler.onWidget(call.method));
    _car.invokeMethod<void>('ready').ignore();
  }
  // Tells the widget that somebody listens now.
  handler.follow(container, CoverFile(cache));
  // Lets those in who have been waiting for the library.
  if (Platform.isAndroid) _car.setMethodCallHandler((_) async => null);
}

/// The cover of the current item as a file, because the system cannot be handed an image directly. There is never
/// more than one.
final class CoverFile {
  CoverFile(Directory cache) : _directory = Directory('${cache.path}/lock_screen');

  final Directory _directory;
  Future<void> _last = Future.value();
  int _request = 0;

  /// Replaces the previous cover. Returns `null` if there is no image or a later call has overtaken this one.
  Future<Uri?> replace(int? mediaId, Future<Uint8List?> Function() load) {
    final request = ++_request;
    final result = _last.then((_) async {
      if (request != _request) return null;
      if (await _directory.exists()) await _directory.delete(recursive: true);
      final image = mediaId == null ? null : await load();
      if (image == null || request != _request) return null;
      await _directory.create(recursive: true);
      // The system caches by name, so every cover needs its own.
      final file = File('${_directory.path}/$mediaId-$request');
      await file.writeAsBytes(image);
      return file.uri;
    });
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

final class _Handler extends system.BaseAudioHandler with system.SeekHandler {
  _Handler(this._controller, this._library);

  final PlaybackController _controller;
  final CarLibrary _library;

  void follow(ProviderContainer container, CoverFile coverFile) {
    Uri? cover;
    Object? onWidget;
    void publishWidget() {
      final item = container.read(currentItemProvider);
      final private = container.read(currentSettingsProvider).privateMode || (item?.file.isSecret ?? false);
      final state = (
        title: private && item != null ? 'AURA' : item?.title,
        artist: private ? null : item?.artist,
        playing: container.read(playbackProvider).playing,
        spoken: (item?.file.kind ?? MediaKind.music) != MediaKind.music,
        cover: cover?.toFilePath(),
      );
      if (state == onWidget) return;
      onWidget = state;
      _widget.invokeMethod<void>('show', {
        'title': state.title,
        'artist': state.artist,
        'playing': state.playing,
        'spoken': state.spoken,
        'cover': state.cover,
      }).ignore();
    }

    void publishState() {
      publishWidget();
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
      publishWidget();
      final item = container.read(currentItemProvider);
      // Anyone can read a lock screen, so private mode shows that something plays, but not what.
      final private = container.read(currentSettingsProvider).privateMode || (item?.file.isSecret ?? false);
      mediaItem.add(
        item == null
            ? null
            : system.MediaItem(
                id: '${item.id}',
                title: private ? 'AURA' : item.title,
                artist: private ? null : item.artist,
                album: private ? null : item.album,
                duration: container.read(durationProvider),
                artUri: cover,
              ),
      );
    }

    // The text appears at once; the cover follows when it is ready.
    Future<void> changeItem() async {
      cover = null;
      publishItem();
      final item = container.read(currentItemProvider);
      final private = container.read(currentSettingsProvider).privateMode || (item?.file.isSecret ?? false);
      try {
        final uri = await coverFile.replace(
          private ? null : item?.id,
          () => container.read(artworkCacheProvider).of(item!.file),
        );
        if (uri == null) return;
        cover = uri;
        publishItem();
      } on FileSystemException {
        // Without space for the file there is simply no cover.
      }
    }

    container
      ..listen(currentItemProvider.select((item) => (item?.id, item?.file)), fireImmediately: true, (_, _) {
        changeItem();
      })
      ..listen(durationProvider, (_, _) => publishItem())
      ..listen(currentSettingsProvider.select((s) => s.privateMode), (_, _) => changeItem())
      ..listen(playbackProvider, fireImmediately: true, (_, _) => publishState())
      // The system extrapolates the position itself; it only has to hear about jumps.
      ..listen(positionProvider, (previous, position) {
        final step = position - (previous ?? Duration.zero);
        if (step < Duration.zero || step > const Duration(seconds: 2)) publishState();
      });
  }

  /// See CarLibrary.swift.
  Future<Object?> onCarPlay(String method, Object? id) async => switch (method) {
    'children' => [
      for (final item in await getChildren(id! as String))
        {'id': item.id, 'title': item.title, 'subtitle': item.artist, 'folder': !(item.playable ?? true)},
    ],
    'cover' => await _library.cover(id! as String),
    'play' => await playFromMediaId(id! as String).then((_) => null),
    _ => null,
  };

  /// What the buttons of the widget for iOS say; see PlayerState.swift.
  Future<void> onWidget(String command) => switch (command) {
    'play' => playFromSearch(''),
    'pause' => pause(),
    'previous' => skipToPrevious(),
    'next' => skipToNext(),
    'back' => rewind(),
    'forward' => fastForward(),
    _ => Future.value(),
  };

  // An error would not reach whoever asks, but end the app.
  @override
  Future<List<system.MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) =>
      _library.children(parentMediaId).catchError((Object _) => const <system.MediaItem>[]);
  @override
  Future<List<system.MediaItem>> search(String query, [Map<String, dynamic>? extras]) =>
      _library.search(query).catchError((Object _) => const <system.MediaItem>[]);
  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) => _library.play(mediaId);
  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) => _library.playSearch(query);
  @override
  Future<void> play() => _controller.resume();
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
  Future<void> skipToNext() async {
    await _controller.restored;
    await _controller.nextChapter();
  }

  @override
  Future<void> skipToPrevious() async {
    await _controller.restored;
    await _controller.previousChapter();
  }

  @override
  Future<void> rewind() async {
    await _controller.restored;
    await _controller.seekBy(const Duration(seconds: -15));
  }

  @override
  Future<void> fastForward() async {
    await _controller.restored;
    await _controller.seekBy(const Duration(seconds: 30));
  }
}
