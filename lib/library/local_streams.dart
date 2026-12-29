import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Something that is not a plain file on this device, but can be read like one.
typedef Streamable = ({int size, String mimeType, Stream<List<int>> Function(int start, int end) read});

final localStreamsProvider = Provider<LocalStreams>((ref) {
  final streams = LocalStreams();
  ref.onDispose(streams.close);
  return streams;
});

/// Hands the player what it cannot open itself, such as files from the vault or from a server.
///
/// It listens on this device only and answers nobody who does not know the random address of a stream.
final class LocalStreams {
  final _streams = <String, Streamable>{};
  final _addresses = <String, String>{};
  final _random = Random.secure();
  HttpServer? _server;
  int _port = 0;

  /// Where [stream] can be played until the app ends. The [name] ends in what tells the format.
  Future<String> publish(Streamable stream, {String name = ''}) async {
    await revive();
    return _publish(stream, name);
  }

  bool get isRunning => _server != null;

  Future<void>? _starting;
  Future<void> start() async {
    if (!isRunning) await (_starting ??= revive().whenComplete(() => _starting = null));
  }

  /// Like [publish], once this [isRunning]. What has the same [key] stays at the same address.
  String addressOf(String key, Streamable stream, {String name = ''}) => _addresses[key] ??= _publish(stream, name);

  String _publish(Streamable stream, String name) {
    final token = [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    _streams[token] = stream;
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot).replaceAll(RegExp('[^.A-Za-z0-9]'), '');
    return 'http://127.0.0.1:$_port/$token$extension';
  }

  /// iOS may take the connection away from an app it has put to sleep. The addresses stay valid.
  Future<void> revive() async {
    final server = _server;
    if (server != null) {
      try {
        (await Socket.connect(InternetAddress.loopbackIPv4, _port, timeout: const Duration(seconds: 1))).destroy();
        return;
      } on SocketException {
        await server.close(force: true);
      }
    }
    final started = _server = await HttpServer.bind(InternetAddress.loopbackIPv4, _port);
    _port = started.port;
    started.listen(_answer, onError: (Object _) {});
  }

  /// Nothing to do as long as nothing was ever published.
  Future<void> reviveIfNeeded() async {
    if (_server != null) await revive();
  }

  Future<void> close() async => _server?.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final response = request.response;
    try {
      final stream = _streams[request.uri.path.substring(1).split('.').first];
      if (stream == null) {
        response.statusCode = HttpStatus.notFound;
        return await response.close();
      }
      final range = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
      final start = int.parse(range?[1] ?? '0');
      final last = range == null || range[2]!.isEmpty ? stream.size : min(int.parse(range[2]!) + 1, stream.size);
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      if (start >= stream.size || last <= start) {
        response
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */${stream.size}');
        return await response.close();
      }
      if (stream.mimeType.isNotEmpty) response.headers.set(HttpHeaders.contentTypeHeader, stream.mimeType);
      response.contentLength = last - start;
      if (range != null) {
        response
          ..statusCode = HttpStatus.partialContent
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-${last - 1}/${stream.size}');
      }
      if (request.method != 'HEAD') await response.addStream(stream.read(start, last));
      await response.close();
    } on Object {
      // Too late to say anything but "that is all"; the player notices that it is less than announced.
      try {
        (await response.detachSocket(writeHeaders: false)).destroy();
      } on Object {
        // The player has already hung up.
      }
    }
  }
}
