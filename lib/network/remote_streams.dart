import 'package:aura_core/aura_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/local_streams.dart';
import 'servers.dart';

final remoteStreamsProvider = Provider<RemoteStreams>(RemoteStreams.new);

/// Lets the player read files on servers. The connection to one is only made once something is read from there.
final class RemoteStreams {
  RemoteStreams(this._ref);

  final Ref _ref;

  LocalStreams get _streams => _ref.read(localStreamsProvider);

  bool get isReady => _streams.isRunning;
  Future<void> prepare() => _streams.start();

  /// The same for as long as the file is the same. Only to be asked for once this [isReady].
  String addressOf(ScannedFile file) {
    final (server, path) = remotePlaceOf(file);
    return _streams.addressOf('${file.path} ${file.sizeBytes}', (
      size: file.sizeBytes,
      mimeType: file.mimeType,
      read: (start, end) async* {
        final folder = await _ref.read(remoteFolderProvider(server).future);
        yield* folder.read(path, start, end);
      },
    ), name: file.fileName);
  }
}
