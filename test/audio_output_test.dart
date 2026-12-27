// ignore_for_file: experimental_member_use

import 'package:audio_session/audio_session.dart';
import 'package:aura/playback/audio_output.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AudioDevice device(AudioDeviceType type, [String name = 'Pixel 9']) =>
      AudioDevice(id: '1', name: name, isInput: false, isOutput: true, type: type);

  test('of all connected devices, the one that plays music counts', () {
    final speaker = device(AudioDeviceType.builtInSpeaker);
    final phone = [device(AudioDeviceType.builtInEarpiece), speaker, device(AudioDeviceType.telephony)];
    expect(currentOutput(phone), (id: 'speaker', name: null));
    final cable = [...phone, device(AudioDeviceType.wiredHeadset)];
    expect(currentOutput(cable), (id: 'wired', name: null));
    // Headphones for calls are listed twice.
    final wireless = [
      ...cable,
      device(AudioDeviceType.bluetoothSco, 'Buds'),
      device(AudioDeviceType.bluetoothA2dp, 'Buds'),
    ];
    expect(currentOutput(wireless), (id: 'name:Buds', name: 'Buds'));
    expect(currentOutput([...phone, device(AudioDeviceType.bluetoothSco, 'Buds')])?.id, 'speaker');
    expect(currentOutput([device(AudioDeviceType.usbAudio, '  ')]), isNull);
    expect(currentOutput([]), isNull);
  });
}
