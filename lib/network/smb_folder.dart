import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'ntlm.dart';
import 'remote_folder.dart';

/// A folder on a Windows share, as NAS devices and routers offer them.
///
/// Speaks SMB 2.0.2 and 2.1 (MS-SMB2) as far as listing, reading and replacing files takes. SMB 1 is left out on
/// purpose. Every message is signed, so that nobody on the way can change one, but nothing is encrypted.
final class SmbFolder implements RemoteFolder {
  /// [address] is like `smb://server/share/folder`.
  SmbFolder(Uri address, {this._user = '', this._password = ''})
    : _host = address.host,
      _port = address.hasPort ? address.port : 445,
      _share = address.pathSegments.where((part) => part.isNotEmpty).firstOrNull ?? '',
      _root = address.pathSegments.where((part) => part.isNotEmpty).skip(1).join('/');

  final String _host;
  final int _port;
  final String _share;
  final String _root;
  final String _user;
  final String _password;
  Future<_Connection>? _connection;

  String _path(String path) => [_root, path].where((part) => part.isNotEmpty).join('/').replaceAll('/', r'\');

  Future<_Connection> _connect() async {
    final current = _connection;
    if (current != null) {
      try {
        final connection = await current;
        if (!connection.isClosed) return connection;
      } on RemoteException {
        // Tried again below.
      }
      // Somebody else may have noticed as well.
      if (!identical(_connection, current)) return _connect();
    }
    return _connection = _Connection.open(_host, _port, _share, _user, _password);
  }

  /// A connection may have ended while nobody was looking; a new one may do better.
  Future<T> _run<T>(Future<T> Function(_Connection connection) action) async {
    final connection = await _connect();
    try {
      return await action(connection);
    } on RemoteException catch (error) {
      if (error.problem != RemoteProblem.unreachable) rethrow;
      return action(await _connect());
    }
  }

  @override
  Future<({List<RemoteEntry> files, List<String> unsure})?> find(String path) async => null;

  @override
  Future<List<RemoteEntry>> list(String path) => _run((connection) async {
    final folder = await connection.create(_path(path), folder: true);
    try {
      return [
        await for (final entry in connection.entries(folder.id))
          if (isPlainName(entry.name))
            (
              name: entry.name,
              path: path.isEmpty ? entry.name : '$path/${entry.name}',
              isFolder: entry.isFolder,
              size: entry.size,
              modified: entry.modified,
            ),
      ];
    } finally {
      await connection.closeFile(folder.id);
    }
  });

  @override
  Stream<List<int>> read(String path, int start, int end) async* {
    final (connection, file) = await _run((connection) async => (connection, await connection.create(_path(path))));
    try {
      yield* connection.read(file.id, start, min(end, file.size));
    } finally {
      await connection.closeFile(file.id);
    }
  }

  @override
  Future<({Uint8List content, String version})?> load(String path) async {
    try {
      return await _run((connection) async {
        final file = await connection.create(_path(path));
        try {
          if (file.size > maxSmallFile) throw const RemoteException(RemoteProblem.unexpected, 'too long');
          final bytes = BytesBuilder();
          await connection.read(file.id, 0, file.size).forEach(bytes.add);
          final content = bytes.takeBytes();
          return (content: content, version: sha256.convert(content).toString());
        } finally {
          await connection.closeFile(file.id);
        }
      });
    } on RemoteException catch (error) {
      if (error.problem == RemoteProblem.notFound) return null;
      rethrow;
    }
  }

  @override
  Future<void> store(String path, Uint8List content, {required String? version}) async {
    // Shares know no conditions, so the time in which somebody else could interfere is only kept short.
    if ((await load(path))?.version != version) throw const RemoteException(RemoteProblem.conflict);
    await _run((connection) async {
      final slash = path.lastIndexOf('/');
      if (slash > 0) {
        final folder = await connection.create(_path(path.substring(0, slash)), folder: true, write: true);
        await connection.closeFile(folder.id);
      }
      // Whatever happens on the way, there is always a complete file.
      final file = await connection.create(_path('$path.part'), write: true);
      try {
        await connection.write(file.id, content);
        await connection.rename(file.id, _path(path));
      } finally {
        await connection.closeFile(file.id);
      }
    });
  }

  @override
  Future<void> close() async {
    final connection = _connection;
    _connection = null;
    try {
      (await connection)?.close();
    } on RemoteException {
      // There never was one.
    }
  }
}

abstract final class _Command {
  static const negotiate = 0;
  static const sessionSetup = 1;
  static const treeConnect = 3;
  static const create = 5;
  static const close = 6;
  static const read = 8;
  static const write = 9;
  static const queryDirectory = 14;
  static const setInfo = 17;
}

abstract final class _Status {
  static const ok = 0;
  static const pending = 0x103;
  static const noMoreFiles = 0x80000006;
  static const endOfFile = 0xC0000011;
  static const moreProcessing = 0xC0000016;
}

typedef _File = ({Uint8List id, int size});

/// What a message consists of after its header. Offsets count from the header, like in the documentation.
final class _Body {
  final _bytes = BytesBuilder();

  int get end => _headerLength + _bytes.length;

  void u8(int value) => _bytes.addByte(value);
  void u16(int value) => _bytes.add(Uint8List(2)..buffer.asByteData().setUint16(0, value, Endian.little));
  void u32(int value) => _bytes.add(Uint8List(4)..buffer.asByteData().setUint32(0, value, Endian.little));
  void u64(int value) => _bytes.add(Uint8List(8)..buffer.asByteData().setUint64(0, value, Endian.little));
  void raw(List<int> value) => _bytes.add(value);
}

const _headerLength = 64;

Uint8List _name(String text) {
  final data = ByteData(text.length * 2);
  for (final (i, unit) in text.codeUnits.indexed) {
    data.setUint16(i * 2, unit, Endian.little);
  }
  return data.buffer.asUint8List();
}

final class _Connection {
  _Connection._(this._socket) {
    _socket.listen(_receive, onError: (Object _) => close(), onDone: close, cancelOnError: true);
    // Writing to a connection that has ended fails here rather than where it was tried.
    _socket.done.then((_) {}, onError: (Object _) => close());
  }

  static const _block = 64 * 1024;
  static const _answerTime = Duration(seconds: 20);

  final Socket _socket;
  final _waiting = <int, Completer<Uint8List>>{};
  final _buffer = BytesBuilder();
  int _nextMessage = 0;
  int _session = 0;
  int _tree = 0;
  Uint8List? _key;
  bool isClosed = false;

  static Future<_Connection> open(String host, int port, String share, String user, String password) async {
    if (share.isEmpty) throw const RemoteException(RemoteProblem.notFound, 'no share');
    final Socket socket;
    try {
      socket = await Socket.connect(host, port, timeout: const Duration(seconds: 10));
      socket.setOption(SocketOption.tcpNoDelay, true);
    } on SocketException catch (error) {
      throw RemoteException(RemoteProblem.unreachable, error.message);
    }
    final connection = _Connection._(socket);
    try {
      await connection._negotiate();
      await connection._logIn(user, password);
      await connection._openShare('\\\\$host\\$share');
      return connection;
    } on Object {
      connection.close();
      rethrow;
    }
  }

  void close() {
    if (isClosed) return;
    isClosed = true;
    _socket.destroy();
    final waiting = [..._waiting.values];
    _waiting.clear();
    for (final answer in waiting) {
      answer.completeError(const RemoteException(RemoteProblem.unreachable, 'connection lost'));
    }
  }

  // ---- Messages

  void _receive(Uint8List data) {
    _buffer.add(data);
    while (_buffer.length >= 4) {
      final bytes = _buffer.takeBytes();
      final length = ByteData.sublistView(bytes).getUint32(0) & 0xffffff;
      if (length > 2 * _block + 1024 || (length < _headerLength)) return close();
      if (bytes.length < 4 + length) {
        _buffer.add(bytes);
        return;
      }
      if (bytes.length > 4 + length) _buffer.add(Uint8List.sublistView(bytes, 4 + length));
      _handle(Uint8List.sublistView(bytes, 4, 4 + length));
      if (isClosed) return;
    }
  }

  void _handle(Uint8List message) {
    final data = ByteData.sublistView(message);
    if (data.getUint32(0) != 0xfe534d42) return close(); // SMB 1, or something else altogether
    if (data.getUint32(8, Endian.little) == _Status.pending) return; // The real answer is still to come.
    final key = _key;
    if (key != null && !_isSigned(message, key)) return close();
    _waiting.remove(data.getUint64(24, Endian.little))?.complete(message);
  }

  static Uint8List _sign(Uint8List message, Uint8List key) {
    final clean = Uint8List.fromList(message)..fillRange(48, 64, 0);
    return Uint8List.fromList(Hmac(sha256, key).convert(clean).bytes.sublist(0, 16));
  }

  static bool _isSigned(Uint8List message, Uint8List key) {
    final expected = _sign(message, key);
    var difference = 0;
    for (var i = 0; i < 16; i++) {
      difference |= expected[i] ^ message[48 + i];
    }
    return difference == 0;
  }

  Future<({int status, Uint8List message})> _ask(int command, _Body body, {Set<int> accept = const {}}) async {
    if (isClosed) throw const RemoteException(RemoteProblem.unreachable, 'connection lost');
    final id = _nextMessage++;
    final content = body._bytes.toBytes();
    final message = Uint8List(4 + _headerLength + content.length);
    ByteData.sublistView(message).setUint32(0, message.length - 4);
    final header = ByteData.sublistView(message, 4)
      ..setUint32(0, 0xfe534d42)
      ..setUint16(4, _headerLength, Endian.little)
      ..setUint16(6, command == _Command.negotiate ? 0 : 1, Endian.little)
      ..setUint16(12, command, Endian.little)
      ..setUint16(14, 64, Endian.little) // how many requests may be on their way at once
      ..setUint64(24, id, Endian.little)
      ..setUint32(36, _tree, Endian.little)
      ..setUint64(40, _session, Endian.little);
    message.setAll(4 + _headerLength, content);
    final key = _key;
    if (key != null) {
      header.setUint32(16, 8, Endian.little);
      message.setAll(4 + 48, _sign(Uint8List.sublistView(message, 4), key));
    }
    final answer = _waiting[id] = Completer<Uint8List>();
    _socket.add(message);
    final Uint8List received;
    try {
      received = await answer.future.timeout(_answerTime);
    } on TimeoutException {
      close();
      throw const RemoteException(RemoteProblem.unreachable, 'no answer');
    }
    final status = ByteData.sublistView(received).getUint32(8, Endian.little);
    if (status != _Status.ok && !accept.contains(status)) throw _problem(status);
    return (status: status, message: received);
  }

  static RemoteException _problem(int status) => RemoteException(switch (status) {
    // Wrong name or password, locked, expired, not allowed.
    0xC000006D ||
    0xC000006A ||
    0xC0000064 ||
    0xC0000022 ||
    0xC000006E ||
    0xC0000234 ||
    0xC0000071 ||
    0xC0000072 ||
    0xC000015B => RemoteProblem.refused,
    // No such file, path, share or device.
    0xC0000034 || 0xC000003A || 0xC00000CC || 0xC000000F || 0xC0000033 || 0xC0000103 => RemoteProblem.notFound,
    0xC0000043 => RemoteProblem.conflict, // somebody else has it open
    0xC0000203 || 0xC00000C9 => RemoteProblem.unreachable, // session or share gone
    _ => RemoteProblem.unexpected,
  }, '0x${status.toRadixString(16)}');

  /// Data an answer points at. The answer may be nonsense, so everything is checked.
  static Uint8List _part(Uint8List message, int start, int length) {
    if (start < _headerLength || start + length > message.length) {
      throw const RemoteException(RemoteProblem.unexpected, 'broken answer');
    }
    return Uint8List.sublistView(message, start, start + length);
  }

  // ---- Commands

  Future<void> _negotiate() async {
    final random = Random.secure();
    final body = _Body()
      ..u16(36)
      ..u16(2)
      ..u16(1)
      ..u16(0)
      ..u32(0)
      ..raw([for (var i = 0; i < 16; i++) random.nextInt(256)])
      ..u64(0)
      ..u16(0x0202)
      ..u16(0x0210);
    final (status: _, :message) = await _ask(_Command.negotiate, body);
    final data = ByteData.sublistView(_part(message, _headerLength, 64));
    if (data.getUint16(4, Endian.little) case 0x0202 || 0x0210) return;
    throw const RemoteException(RemoteProblem.unexpected, 'dialect');
  }

  Future<void> _logIn(String user, String password) async {
    final slash = user.indexOf(r'\');
    // Without a name the server is asked for what it lets anybody see.
    final login = NtlmLogin(
      user: user.isEmpty ? 'guest' : user.substring(slash + 1),
      domain: slash < 0 ? '' : user.substring(0, slash),
      password: password,
    );
    Future<({int status, Uint8List message})> send(Uint8List token) {
      final body = _Body()
        ..u16(25)
        ..u8(0)
        ..u8(1)
        ..u32(0)
        ..u32(0)
        ..u16(_headerLength + 24)
        ..u16(token.length)
        ..u64(0)
        ..raw(token);
      return _ask(_Command.sessionSetup, body, accept: {_Status.moreProcessing});
    }

    final (status: _, message: challenge) = await send(login.begin());
    _session = ByteData.sublistView(challenge).getUint64(40, Endian.little);
    final fields = ByteData.sublistView(_part(challenge, _headerLength, 8));
    final token = _part(challenge, fields.getUint16(4, Endian.little), fields.getUint16(6, Endian.little));
    final Uint8List answer;
    try {
      answer = login.answer(Uint8List.fromList(token));
    } on FormatException catch (error) {
      throw RemoteException(RemoteProblem.unexpected, error.message);
    }
    final (:status, :message) = await send(answer);
    if (status != _Status.ok) throw const RemoteException(RemoteProblem.refused);
    final flags = ByteData.sublistView(_part(message, _headerLength, 8)).getUint16(2, Endian.little);
    final isGuest = flags & 3 != 0;
    if (isGuest && user.isNotEmpty) throw const RemoteException(RemoteProblem.refused, 'guest');
    // Guests share no secret with the server that could sign anything.
    if (isGuest) return;
    if (!_isSigned(message, login.sessionKey)) throw const RemoteException(RemoteProblem.unexpected, 'signature');
    _key = login.sessionKey;
  }

  Future<void> _openShare(String share) async {
    final name = _name(share);
    final body = _Body()
      ..u16(9)
      ..u16(0)
      ..u16(_headerLength + 8)
      ..u16(name.length)
      ..raw(name);
    final (status: _, :message) = await _ask(_Command.treeConnect, body);
    _tree = ByteData.sublistView(message).getUint32(36, Endian.little);
  }

  /// Opens a file or folder. With [write] a file becomes empty, and either is created if it does not exist.
  Future<_File> create(String path, {bool folder = false, bool write = false}) async {
    final name = _name(path);
    final body = _Body()
      ..u16(57)
      ..u8(0)
      ..u8(0)
      ..u32(2)
      ..u64(0)
      ..u64(0)
      ..u32(write && !folder ? 0x00130116 : 0x00120089)
      ..u32(0)
      ..u32(write ? 0 : 7)
      ..u32(!write ? 1 : (folder ? 3 : 5))
      ..u32(folder ? 1 : 0x40)
      ..u16(_headerLength + 56)
      ..u16(name.length)
      ..u32(0)
      ..u32(0)
      ..raw(name.isEmpty ? const [0] : name);
    final (status: _, :message) = await _ask(_Command.create, body);
    final answer = _part(message, _headerLength, 80);
    return (id: Uint8List.fromList(answer.sublist(64)), size: ByteData.sublistView(answer).getInt64(48, Endian.little));
  }

  Future<void> closeFile(Uint8List id) async {
    try {
      await _ask(
        _Command.close,
        _Body()
          ..u16(24)
          ..u16(0)
          ..u32(0)
          ..raw(id),
      );
    } on RemoteException {
      // The server closes it by itself sooner or later.
    }
  }

  Future<Uint8List> _readBlock(Uint8List id, int offset, int length) async {
    final body = _Body()
      ..u16(49)
      ..u8(_headerLength + 16)
      ..u8(0)
      ..u32(length)
      ..u64(offset)
      ..raw(id)
      ..u32(1)
      ..u32(0)
      ..u32(0)
      ..u16(0)
      ..u16(0)
      ..u8(0);
    final (:status, :message) = await _ask(_Command.read, body, accept: {_Status.endOfFile});
    if (status == _Status.endOfFile) return Uint8List(0);
    final fields = ByteData.sublistView(_part(message, _headerLength, 16));
    return _part(message, fields.getUint8(2), fields.getUint32(4, Endian.little));
  }

  /// Asks for a few blocks ahead, as every answer takes its time.
  Stream<Uint8List> read(Uint8List id, int start, int end) async* {
    const ahead = 4;
    final blocks = <(int, Future<Uint8List>)>[];
    var asked = start;
    try {
      while (blocks.isNotEmpty || asked < end) {
        while (asked < end && blocks.length < ahead) {
          final length = min(_block, end - asked);
          final block = _readBlock(id, asked, length);
          block.ignore(); // Whoever waits for it hears of a failure all the same.
          blocks.add((length, block));
          asked += length;
        }
        final (length, block) = blocks.removeAt(0);
        final data = await block;
        if (data.length != length) throw const RemoteException(RemoteProblem.unexpected, 'file is shorter');
        yield data;
      }
    } finally {
      // The file may only be closed once nobody reads from it.
      for (final (_, block) in blocks) {
        await block.then((_) {}, onError: (Object _) {});
      }
    }
  }

  Future<void> write(Uint8List id, Uint8List content) async {
    for (var offset = 0; offset < content.length; offset += _block) {
      final part = Uint8List.sublistView(content, offset, min(content.length, offset + _block));
      final body = _Body()
        ..u16(49)
        ..u16(_headerLength + 48)
        ..u32(part.length)
        ..u64(offset)
        ..raw(id)
        ..u32(0)
        ..u32(0)
        ..u16(0)
        ..u16(0)
        ..u32(0)
        ..raw(part);
      final (status: _, :message) = await _ask(_Command.write, body);
      final written = ByteData.sublistView(_part(message, _headerLength, 16)).getUint32(4, Endian.little);
      if (written != part.length) throw const RemoteException(RemoteProblem.unexpected, 'not everything was written');
    }
  }

  /// Replaces a file that has this name already.
  Future<void> rename(Uint8List id, String path) async {
    final name = _name(path);
    final body = _Body()
      ..u16(33)
      ..u8(1)
      ..u8(10)
      ..u32(20 + name.length)
      ..u16(_headerLength + 32)
      ..u16(0)
      ..u32(0)
      ..raw(id)
      ..u64(1)
      ..u64(0)
      ..u32(name.length)
      ..raw(name);
    await _ask(_Command.setInfo, body);
  }

  Stream<({String name, bool isFolder, int size, int modified})> entries(Uint8List folder) async* {
    while (true) {
      final pattern = _name('*');
      final body = _Body()
        ..u16(33)
        ..u8(1)
        ..u8(0)
        ..u32(0)
        ..raw(folder)
        ..u16(_headerLength + 32)
        ..u16(pattern.length)
        ..u32(_block)
        ..raw(pattern);
      final (:status, :message) = await _ask(_Command.queryDirectory, body, accept: {_Status.noMoreFiles});
      if (status == _Status.noMoreFiles) return;
      final fields = ByteData.sublistView(_part(message, _headerLength, 8));
      final list = _part(message, fields.getUint16(2, Endian.little), fields.getUint32(4, Endian.little));
      for (var at = 0; ;) {
        if (at + 64 > list.length) throw const RemoteException(RemoteProblem.unexpected, 'broken list');
        final entry = ByteData.sublistView(list, at);
        final length = entry.getUint32(60, Endian.little);
        if (at + 64 + length > list.length) throw const RemoteException(RemoteProblem.unexpected, 'broken list');
        final attributes = entry.getUint32(56, Endian.little);
        // Hidden and system files are left out.
        if (attributes & 6 == 0) {
          yield (
            name: String.fromCharCodes([
              for (var i = 0; i < length ~/ 2; i++) entry.getUint16(64 + i * 2, Endian.little),
            ]),
            isFolder: attributes & 16 != 0,
            size: entry.getInt64(40, Endian.little),
            // In tenths of a microsecond since 1601.
            modified: entry.getInt64(24, Endian.little) ~/ 10000 - 11644473600000,
          );
        }
        final next = entry.getUint32(0, Endian.little);
        if (next == 0) break;
        at += next;
      }
    }
  }
}
