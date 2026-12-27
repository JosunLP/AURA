import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:aura/playback/system_integration.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('there is never more than the latest cover', () async {
    final dir = Directory.systemTemp.createTempSync('aura_cover');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cover = CoverFile(dir);
    List<File> files() => dir.listSync(recursive: true).whereType<File>().toList();

    final slow = Completer<Uint8List?>();
    final first = cover.replace(1, () => slow.future);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final second = cover.replace(2, () async => Uint8List.fromList([2]));
    slow.complete(Uint8List.fromList([1]));
    expect(await first, isNull, reason: 'overtaken');
    final uri = await second;
    expect(files().single.uri, uri);
    expect(files().single.readAsBytesSync(), [2]);

    expect(await cover.replace(3, () async => null), isNull);
    expect(files(), isEmpty);
    await cover.replace(4, () async => Uint8List(1));
    expect(await cover.replace(null, () => throw StateError('private mode must not load covers')), isNull);
    expect(files(), isEmpty);
  });
}
