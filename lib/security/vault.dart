import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:aura_core/aura_core.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'secrets.dart';

final vaultFolderProvider = Provider<Future<Directory>>(
  (ref) async => Directory(p.join((await getApplicationSupportDirectory()).path, 'vault')),
);

/// Opens the vault, and creates it when it is used for the first time.
final vaultProvider = FutureProvider.autoDispose<Vault>((ref) async {
  final folder = await ref.watch(vaultFolderProvider);
  final secrets = ref.watch(secretsProvider);
  var key = await secrets.read(_keyName);
  if (key == null) {
    // A new key would not open them, only hide that the old one is gone.
    if (await folder.exists() && !await folder.list().isEmpty) throw const VaultException('The key is missing');
    final random = Random.secure();
    key = base64Encode([for (var i = 0; i < 32; i++) random.nextInt(256)]);
    await secrets.write(_keyName, key);
  }
  return Vault(folder, base64Decode(key));
});

const _keyName = 'vault_key';

final class VaultException implements Exception {
  const VaultException(this.message);

  final String message;

  @override
  String toString() => 'VaultException: $message';
}

/// What the vault knows about a file. Stored encrypted, like the file itself.
final class VaultEntry {
  const VaultEntry({
    required this.id,
    required this.name,
    required this.title,
    required this.size,
    this.artist,
    this.durationMs = 0,
    this.mimeType = '',
  });

  VaultEntry._fromJson(this.id, Map<String, Object?> json)
    : name = json['name']! as String,
      title = json['title']! as String,
      size = json['size']! as int,
      artist = json['artist'] as String?,
      durationMs = json['durationMs']! as int,
      mimeType = json['mimeType']! as String;

  final String id;
  final String name;
  final String title;
  final String? artist;
  final int size;
  final int durationMs;
  final String mimeType;

  Map<String, Object?> _toJson() => {
    'name': name,
    'title': title,
    'size': size,
    'artist': artist,
    'durationMs': durationMs,
    'mimeType': mimeType,
  };
}

/// Encrypted copies of files, readable only with [_key].
///
/// A file consists of `AURAVLT1`, 16 random bytes, the length of its description, the description and the content in
/// blocks of 64 KiB. Description and blocks are sealed with ChaCha20-Poly1305. The key for that is derived from the
/// key of the vault and the random bytes (HKDF-SHA256), so that the number of the block can serve as nonce: No pair of
/// key and nonce is used twice, and blocks can neither be changed nor swapped. The description contains the size, so
/// that nothing can be cut off either.
final class Vault {
  Vault(this._folder, List<int> key) : _key = Uint8List.fromList(key);

  final Directory _folder;
  final Uint8List _key;

  File _file(String id) => File(p.join(_folder.path, '$id.aura'));

  /// Everything in the vault, by title. Files that cannot be read are left out.
  Future<List<VaultEntry>> entries() {
    final (folder, key) = (_folder.path, _key);
    return Isolate.run(() async {
      final directory = Directory(folder);
      if (!await directory.exists()) return const [];
      final entries = <VaultEntry>[];
      await for (final file in directory.list()) {
        if (file is! File || p.extension(file.path) != '.aura') continue;
        try {
          entries.add((await _Reader.open(file, key)).entry);
        } on Exception {
          continue;
        }
      }
      return entries..sort((a, b) => fold(a.title).compareTo(fold(b.title)));
    });
  }

  /// Copies the file at [source] into the vault. Only once the copy has been read back completely does it count.
  Future<void> add(String source, {required String title, String? artist, int durationMs = 0, String mimeType = ''}) {
    final (folder, key) = (_folder.path, _key);
    return Isolate.run(() async {
      await Directory(folder).create(recursive: true);
      final random = Random.secure();
      final salt = Uint8List.fromList([for (var i = 0; i < 16; i++) random.nextInt(256)]);
      final id = [for (final byte in salt) byte.toRadixString(16).padLeft(2, '0')].join();
      final target = File(p.join(folder, '$id.aura'));
      final partial = File('${target.path}.part');
      try {
        await _seal(
          File(source),
          partial,
          key,
          salt,
          VaultEntry(
            id: id,
            name: p.basename(source),
            title: title,
            artist: artist,
            size: await File(source).length(),
            durationMs: durationMs,
            mimeType: mimeType,
          ),
        );
        final reader = await _Reader.open(partial, key);
        await reader.read(0, reader.entry.size).drain<void>();
        await partial.rename(target.path);
      } finally {
        if (await partial.exists()) await partial.delete();
      }
    });
  }

  /// The content from [start] to [end].
  Stream<Uint8List> read(VaultEntry entry, int start, int end) async* {
    yield* (await _Reader.open(_file(entry.id), _key)).read(start, end);
  }

  /// Writes a readable copy to [target].
  Future<void> export(VaultEntry entry, File target) {
    final (path, key, output) = (_file(entry.id).path, _key, target.path);
    return Isolate.run(() async {
      final reader = await _Reader.open(File(path), key);
      final sink = File(output).openWrite();
      try {
        await sink.addStream(reader.read(0, reader.entry.size));
      } finally {
        await sink.close();
      }
    });
  }

  Future<void> delete(VaultEntry entry) => _file(entry.id).delete();
}

final _magic = ascii.encode('AURAVLT1');
const _block = 64 * 1024;
const _macLength = 16;
final _cipher = DartChacha20.poly1305Aead();

Future<SecretKey> _keyFor(Uint8List key, List<int> salt) => const DartHkdf(
  hmac: DartHmac(DartSha256()),
  outputLength: 32,
).deriveKey(secretKey: SecretKeyData(key), nonce: salt, info: ascii.encode('AURA vault'));

/// The description has a number no block can reach.
const _description = 0x7fffffff;

Uint8List _nonce(int number) => Uint8List(12)..buffer.asByteData().setUint32(8, number);

Future<Uint8List> _sealed(List<int> clear, SecretKey key, int number) async {
  final box = await _cipher.encrypt(clear, secretKey: key, nonce: _nonce(number));
  return box.concatenation(nonce: false);
}

Future<Uint8List> _opened(Uint8List sealed, SecretKey key, int number) async {
  if (sealed.length < _macLength) throw const VaultException('The file is incomplete');
  final end = sealed.length - _macLength;
  final box = SecretBox(
    Uint8List.sublistView(sealed, 0, end),
    nonce: _nonce(number),
    mac: Mac(Uint8List.sublistView(sealed, end)),
  );
  try {
    return Uint8List.fromList(await _cipher.decrypt(box, secretKey: key));
  } on SecretBoxAuthenticationError {
    throw const VaultException('The file has been changed');
  }
}

Future<void> _seal(File source, File target, Uint8List vaultKey, Uint8List salt, VaultEntry entry) async {
  final key = await _keyFor(vaultKey, salt);
  final input = await source.open();
  final output = await target.open(mode: FileMode.write);
  try {
    final description = await _sealed(utf8.encode(jsonEncode(entry._toJson())), key, _description);
    await output.writeFrom([..._magic, ...salt]);
    await output.writeFrom(Uint8List(4)..buffer.asByteData().setUint32(0, description.length));
    await output.writeFrom(description);
    for (var number = 0, at = 0; at < entry.size; number++, at += _block) {
      final clear = await input.read(min(_block, entry.size - at));
      if (clear.length != min(_block, entry.size - at)) throw const VaultException('The file changed meanwhile');
      await output.writeFrom(await _sealed(clear, key, number));
    }
    await output.flush();
  } finally {
    await input.close();
    await output.close();
  }
}

final class _Reader {
  _Reader._(this._file, this._key, this._start, this.entry);

  final File _file;
  final SecretKey _key;

  /// Where the first block begins.
  final int _start;
  final VaultEntry entry;

  static Future<_Reader> open(File file, Uint8List vaultKey) async {
    final input = await file.open();
    try {
      final head = await input.read(28);
      if (head.length != 28 || !_equal(Uint8List.sublistView(head, 0, 8), _magic)) {
        throw const VaultException('Not a file of the vault');
      }
      final length = ByteData.sublistView(head).getUint32(24);
      if (length > 1024 * 1024) throw const VaultException('The description is too long');
      final key = await _keyFor(vaultKey, Uint8List.sublistView(head, 8, 24));
      final description = await _opened(await input.read(length), key, _description);
      final json = jsonDecode(utf8.decode(description)) as Map<String, Object?>;
      return _Reader._(file, key, 28 + length, VaultEntry._fromJson(p.basename(file.path).split('.').first, json));
    } finally {
      await input.close();
    }
  }

  Stream<Uint8List> read(int start, int end) async* {
    final input = await _file.open();
    try {
      for (var number = start ~/ _block; number * _block < end; number++) {
        final offset = number * _block;
        final length = min(_block, entry.size - offset);
        await input.setPosition(_start + number * (_block + _macLength));
        final clear = await _opened(await input.read(length + _macLength), _key, number);
        yield Uint8List.sublistView(clear, max(0, start - offset), min(length, end - offset));
      }
    } finally {
      await input.close();
    }
  }
}

bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
