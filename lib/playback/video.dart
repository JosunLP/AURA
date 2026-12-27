import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart' show VideoController;

enum TrackType { audio, subtitles }

/// One of several soundtracks or subtitles of a video. [title] and [language] are as the file has them.
typedef MediaTrack = ({TrackType type, String id, String? title, String? language, bool selected});

/// What an engine can do beyond sound. Pictures are only decoded while somebody is looking.
abstract interface class VideoPlayback {
  /// Begins to decode the pictures of whatever is playing.
  VideoController showVideo();
  Future<void> hideVideo();

  Future<List<MediaTrack>> tracks();

  /// Without an [id] there are none of this [type].
  Future<void> selectTrack(TrackType type, String? id);

  /// Shows subtitles from a separate file.
  Future<void> addSubtitles(String content, {String? title});

  /// Forgets everything that was chosen, so that it does not apply to the next file.
  Future<void> resetTracks();

  /// Positive if the track is to come later.
  Future<void> setDelay(TrackType type, Duration delay);
}

/// The parts of the screen that Flutter does not control. Leads to MainActivity.kt and SceneDelegate.swift, and nowhere
/// on other systems.
abstract final class ScreenControl {
  static const _channel = MethodChannel('app.aura/screen');

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    }
  }

  /// Whether a video can go on in a small window above other apps.
  static Future<bool> canFloat() async => await _call<bool>('canFloat') ?? false;

  static Future<void> float(int width, int height) => _call<void>('float', [width, height]);

  /// Tells whether the app is only a small window at the moment.
  static void onFloating(void Function(bool floating)? listener) =>
      _channel.setMethodCallHandler(listener == null ? null : (call) async => listener(call.arguments as bool));

  /// From 0 to 1, for this app only.
  static Future<double?> brightness() => _call<double>('brightness');

  /// `null` leaves it to the system again.
  static Future<void> setBrightness(double? value) => _call<void>('setBrightness', value);
}
