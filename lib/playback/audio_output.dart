// The version of the package is fixed by pubspec.lock.
// ignore_for_file: experimental_member_use

import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';

/// Where the sound comes out. [id] stays the same whenever a device is connected again; [name] is only known for
/// devices that have one of their own.
typedef AudioOutput = ({String id, String? name});

const _speaker = (id: 'speaker', name: null);
const _wired = (id: 'wired', name: null);

/// `null` where it is not known. Replaced where the system can tell.
final outputProvider = StreamProvider<AudioOutput?>((ref) => Stream.value(null));

String outputName(AudioOutput output, AppLocalizations l10n) =>
    output.name ?? (output.id == _speaker.id ? l10n.outputSpeaker : l10n.outputWired);

Stream<AudioOutput?> systemOutputs() async* {
  final session = await AudioSession.instance;
  Future<AudioOutput?> current() async => currentOutput(await session.getDevices(includeInputs: false));
  yield await current();
  // On iOS, the session does not mention when another one of the connected devices is chosen.
  final changes = Platform.isIOS ? AVAudioSession().routeChangeStream : session.devicesChangedEventStream;
  yield* changes.asyncMap((_) => current()).distinct();
}

/// Roughly the order in which Android prefers them for music. It only tells what is connected, not what is used, so
/// this is a guess if there are several. iOS names nothing but the device in use.
const _preference = [
  AudioDeviceType.airPlay,
  AudioDeviceType.carAudio,
  AudioDeviceType.hearingAid,
  AudioDeviceType.bluetoothA2dp,
  AudioDeviceType.bluetoothLe,
  AudioDeviceType.wiredHeadphones,
  AudioDeviceType.wiredHeadset,
  AudioDeviceType.lineAnalog,
  AudioDeviceType.usbAudio,
  AudioDeviceType.hdmi,
  AudioDeviceType.dock,
  AudioDeviceType.builtInSpeaker,
];

AudioOutput? currentOutput(Iterable<AudioDevice> devices) {
  for (final type in _preference) {
    for (final device in devices) {
      if (device.type != type) continue;
      return switch (type) {
        AudioDeviceType.builtInSpeaker => _speaker,
        // Nothing tells one pair of headphones on a cable from another.
        AudioDeviceType.wiredHeadphones || AudioDeviceType.wiredHeadset || AudioDeviceType.lineAnalog => _wired,
        _ => _named(device.name),
      };
    }
  }
  return null;
}

AudioOutput? _named(String name) {
  final clean = name.trim();
  if (clean.isEmpty) return null;
  final short = clean.length > 100 ? clean.substring(0, 100) : clean;
  return (id: 'name:$short', name: short);
}
