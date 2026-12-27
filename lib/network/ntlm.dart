import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Proves the knowledge of a password to a Windows or Samba server (NTLMv2, MS-NLMP), wrapped as such servers expect it
/// (SPNEGO, RFC 4178). The password itself is never sent.
final class NtlmLogin {
  NtlmLogin({required this._user, required this._password, this._domain = ''});

  final String _user;
  final String _password;
  final String _domain;

  static const _flags =
      0x00000001 | // Unicode
      0x00000004 | // ask for the target
      0x00000010 | // sign
      0x00000200 | // NTLM
      0x00008000 | // always sign
      0x00080000 | // extended session security
      0x00800000 | // target info
      0x20000000; // 128 bit
  static final _signature = ascii.encode('NTLMSSP\u0000');

  /// Signs everything that follows. Known after [answer].
  late final Uint8List sessionKey;

  Uint8List begin() {
    final message = ByteData(32)
      ..setUint32(8, 1, Endian.little)
      ..setUint32(12, _flags, Endian.little);
    final bytes = message.buffer.asUint8List()..setAll(0, _signature);
    const ntlm = [0x06, 0x0a, 0x2b, 0x06, 0x01, 0x04, 0x01, 0x82, 0x37, 0x02, 0x02, 0x0a];
    const spnego = [0x06, 0x06, 0x2b, 0x06, 0x01, 0x05, 0x05, 0x02];
    final token = [..._der(0xa0, _der(0x30, ntlm)), ..._der(0xa2, _der(0x04, bytes))];
    return Uint8List.fromList(_der(0x60, [...spnego, ..._der(0xa0, _der(0x30, token))]));
  }

  /// The answer to the [challenge] of the server. Throws a [FormatException] if that makes no sense.
  Uint8List answer(Uint8List challenge) {
    final start = _find(challenge, _signature);
    if (start < 0 || challenge.length < start + 48) throw const FormatException('No NTLM challenge');
    final message = Uint8List.sublistView(challenge, start);
    final data = ByteData.sublistView(message);
    final infoLength = data.getUint16(40, Endian.little);
    final infoStart = data.getUint32(44, Endian.little);
    if (infoStart + infoLength > message.length) throw const FormatException('Broken NTLM challenge');
    final info = message.sublist(infoStart, infoStart + infoLength);

    final random = Random.secure();
    final temp = BytesBuilder()
      ..add(const [1, 1, 0, 0, 0, 0, 0, 0])
      ..add(_timestamp(info) ?? _now())
      ..add([for (var i = 0; i < 8; i++) random.nextInt(256)])
      ..add(Uint8List(4))
      ..add(info)
      ..add(Uint8List(4));
    final key = _hmacMd5(md4(_utf16(_password)), _utf16(_user.toUpperCase() + _domain));
    final proof = _hmacMd5(key, [...message.sublist(24, 32), ...temp.toBytes()]);
    sessionKey = _hmacMd5(key, proof);

    final parts = [
      Uint8List(24), // the old way to answer, which nobody should accept any more
      [...proof, ...temp.toBytes()],
      _utf16(_domain),
      _utf16(_user),
      const <int>[], // the name of this device is nobody's business
      const <int>[],
    ];
    const headerLength = 64;
    final header = ByteData(headerLength)
      ..setUint32(8, 3, Endian.little)
      ..setUint32(60, _flags, Endian.little);
    var offset = headerLength;
    for (final (i, part) in parts.indexed) {
      header
        ..setUint16(12 + i * 8, part.length, Endian.little)
        ..setUint16(14 + i * 8, part.length, Endian.little)
        ..setUint32(16 + i * 8, offset, Endian.little);
      offset += part.length;
    }
    final bytes = [...header.buffer.asUint8List()..setAll(0, _signature), for (final part in parts) ...part];
    return Uint8List.fromList(_der(0xa1, _der(0x30, _der(0xa2, _der(0x04, bytes)))));
  }

  static List<int> _der(int tag, List<int> content) {
    final length = content.length;
    return [
      tag,
      if (length < 0x80) length else if (length < 0x100) ...[0x81, length] else ...[0x82, length >> 8, length & 0xff],
      ...content,
    ];
  }

  static int _find(Uint8List bytes, List<int> wanted) {
    for (var i = 0; i + wanted.length <= bytes.length; i++) {
      var j = 0;
      while (j < wanted.length && bytes[i + j] == wanted[j]) {
        j++;
      }
      if (j == wanted.length) return i;
    }
    return -1;
  }

  /// The clock of the server, if it tells.
  static Uint8List? _timestamp(Uint8List info) {
    final data = ByteData.sublistView(info);
    for (var i = 0; i + 4 <= info.length;) {
      final (id, length) = (data.getUint16(i, Endian.little), data.getUint16(i + 2, Endian.little));
      if (id == 0 || i + 4 + length > info.length) return null;
      if (id == 7 && length == 8) return info.sublist(i + 4, i + 12);
      i += 4 + length;
    }
    return null;
  }

  static Uint8List _now() {
    // Tenths of a microsecond since 1601.
    final ticks = DateTime.now().microsecondsSinceEpoch * 10 + 116444736000000000;
    return Uint8List(8)..buffer.asByteData().setUint64(0, ticks, Endian.little);
  }
}

Uint8List _utf16(String text) {
  final data = ByteData(text.length * 2);
  for (final (i, unit) in text.codeUnits.indexed) {
    data.setUint16(i * 2, unit, Endian.little);
  }
  return data.buffer.asUint8List();
}

Uint8List _hmacMd5(List<int> key, List<int> data) => Uint8List.fromList(Hmac(md5, key).convert(data).bytes);

/// RFC 1320. Long broken, but NTLM is built on it.
Uint8List md4(List<int> input) {
  final length = ((input.length + 8) ~/ 64 + 1) * 64;
  final data = ByteData(length);
  data.buffer.asUint8List()
    ..setAll(0, input)
    ..[input.length] = 0x80;
  data.setUint64(length - 8, input.length * 8, Endian.little);
  int rotate(int x, int by) => ((x << by) | ((x & 0xffffffff) >> (32 - by))) & 0xffffffff;
  var (a, b, c, d) = (0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476);
  const orders = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
    [0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15],
    [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15],
  ];
  const shifts = [
    [3, 7, 11, 19],
    [3, 5, 9, 13],
    [3, 9, 11, 15],
  ];
  const constants = [0, 0x5a827999, 0x6ed9eba1];
  for (var block = 0; block < length; block += 64) {
    final (aa, bb, cc, dd) = (a, b, c, d);
    for (var round = 0; round < 3; round++) {
      for (var i = 0; i < 16; i++) {
        final mixed = switch (round) {
          0 => (b & c) | (~b & d),
          1 => (b & c) | (b & d) | (c & d),
          _ => b ^ c ^ d,
        };
        final word = data.getUint32(block + orders[round][i] * 4, Endian.little);
        final next = rotate((a + (mixed & 0xffffffff) + word + constants[round]) & 0xffffffff, shifts[round][i % 4]);
        (a, b, c, d) = (d, next, b, c);
      }
    }
    a = (a + aa) & 0xffffffff;
    b = (b + bb) & 0xffffffff;
    c = (c + cc) & 0xffffffff;
    d = (d + dd) & 0xffffffff;
  }
  final result = ByteData(16)
    ..setUint32(0, a, Endian.little)
    ..setUint32(4, b, Endian.little)
    ..setUint32(8, c, Endian.little)
    ..setUint32(12, d, Endian.little);
  return result.buffer.asUint8List();
}
